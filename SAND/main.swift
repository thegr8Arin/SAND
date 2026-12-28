import AVFoundation
import AppKit
import Combine
import SwiftUI

final class BubblePanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

@MainActor final class Desktop: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
  private let speaker = AVSpeechSynthesizer()
  private var status: NSStatusItem!
  private var chat: BubblePanel?
  private var preferences: NSWindow?
  private var guide: NSPanel?
  private var resumeRequest = false
  private var resumePreferences = false
  private var subscriptions = Set<AnyCancellable>()
  private lazy var state = Assistant()
  private var pet: PetPanel { state.pet }

  func applicationDidFinishLaunching(_ notification: Notification) {
    UserDefaults.standard.register(defaults: [
      "size": 130.0, "speed": 1.0, "roam": true, "gaze": true,
      "reactWindows": true, "reactMedia": true, "rest": true, "playful": true, "animated": true,
      "mode": "auto", "browser": "",
    ])
    NSApp.setActivationPolicy(.accessory)
    makeEditMenu()
    state.hotKeys.ask = { [weak self] in self?.toggleChat() }
    state.hotKeys.stop = { [weak self] in
      self?.speaker.stopSpeaking(at: .immediate)
      self?.stop()
    }
    state.hotKeys.start()
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let icon = NSImage(cgImage: Atlas.shared.image(.wave, 1), size: NSSize(width: 20, height: 21))
    status.button?.image = icon
    status.button?.toolTip = "SAND"
    status.menu = NSMenu()
    status.menu?.delegate = self
    state.$performing.sink { [weak self] active in
      self?.status.button?.title = active ? " Stop" : ""
    }.store(in: &subscriptions)
    state.$progress.dropFirst().sink { [weak self] stage in
      guard let self, self.state.performing else { return }
      self.status.button?.title = stage.isEmpty ? " Stop" : " " + stage + " · Stop"
    }.store(in: &subscriptions)
    pet.surface.click = { [weak self] in self?.toggleChat() }
    pet.surface.menuBuilder = { [weak self] in
      let menu = NSMenu()
      self?.menuNeedsUpdate(menu)
      return menu
    }
    pet.controls.menuBuilder = pet.surface.menuBuilder
    pet.controls.compose = { [weak self] in self?.toggleChat() }
    pet.relocated = { [weak self] in self?.positionChat() }
    pet.controls.audio = { [weak self] in
      let on = !UserDefaults.standard.bool(forKey: "readAloud")
      UserDefaults.standard.set(on, forKey: "readAloud")
      if on { self?.readReply() } else { self?.speaker.stopSpeaking(at: .immediate) }
    }
    Publishers.CombineLatest3(state.$working, state.$performing, state.$progress)
      .sink { [weak self] working, performing, progress in
        guard let self else { return }
        let detail = progress.components(separatedBy: " · ").last ?? ""
        let message = !performing || detail.isEmpty || detail == "Planning" || detail == "Starting"
          ? "Thinking…" : detail + "…"
        self.pet.badge.show(working ? message : "", above: self.pet)
      }.store(in: &subscriptions)
    state.$working.dropFirst().sink { [weak self] active in
      if active {
        self?.speaker.stopSpeaking(at: .immediate)
      } else if UserDefaults.standard.bool(forKey: "readAloud") {
        self?.readReply()
      }
    }.store(in: &subscriptions)
    state.$performing.dropFirst().sink { [weak self] active in
      guard let self else { return }
      if active {
        self.pet.controls.orderOut(nil)
      } else if self.pet.isVisible {
        self.pet.controls.orderFrontRegardless()
      }
    }.store(in: &subscriptions)
    state.openGmail = { [weak self] in
      self?.showSettings(ai: false)
      DispatchQueue.main.async {
        NotificationCenter.default.post(name: Notification.Name("SandShowGmail"), object: nil)
      }
    }
    state.showGuide = { [weak self] in self?.showGuide() }
    state.openSettings = { [weak self] in self?.showSettings(ai: true) }
    state.showChat = { [weak self] in self?.openChat() }
    state.dismissChat = { [weak self] in self?.closeChat() }
    NotificationCenter.default.addObserver(
      self, selector: #selector(screensChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    for name in [
      NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
      NSWorkspace.screensDidSleepNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(stop), name: name, object: nil)
    }
    pet.reveal()
    AppUpdates.shared.start(state: state)
    if CommandLine.arguments.contains("--permissions") { showGuide() }
  }
  func applicationWillTerminate(_ notification: Notification) {
    state.hotKeys.shutdown()
  }
  private func readReply() {
    guard let line = state.lines.last, line.context, line.role == "assistant", !line.text.isEmpty
    else { return }
    speaker.stopSpeaking(at: .immediate)
    speaker.speak(AVSpeechUtterance(string: line.text))
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if guide != nil {
      showGuide()
      return true
    }
    if !pet.isVisible { pet.reveal() }
    pet.react(.wave)
    return true
  }
  private func makeEditMenu() {
    let root = NSMenu()
    let app = NSMenu()
    let edit = NSMenu(title: "Edit")
    root.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
    root.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
    app.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target =
      self
    app.addItem(
      withTitle: "Quit SAND", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    for (title, action, key) in [
      ("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
      ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
    }
    NSApp.mainMenu = root
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ name: String, _ action: Selector) {
      menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
    }
    if state.working {
      add("Stop", #selector(stop))
      menu.addItem(.separator())
    }
    if !state.performing {
      add("Ask SAND", #selector(openChat))
      add(pet.isVisible ? "Hide SAND" : "Show SAND", #selector(togglePet))
      add("Bring here", #selector(center))
      if !state.working {
        let reactions = NSMenu(title: "Preview reaction")
        for (i, r) in Reaction.allCases.enumerated() {
          let button = reactions.addItem(
            withTitle: r.rawValue, action: #selector(showReaction(_:)), keyEquivalent: "")
          button.tag = i
          button.target = self
        }
        menu.addItem(withTitle: "Preview reaction", action: nil, keyEquivalent: "").submenu =
          reactions
        let poses = NSMenu(title: "Play animation")
        for pose in Pose.allCases {
          let entry = poses.addItem(
            withTitle: pose.title, action: #selector(showPose(_:)), keyEquivalent: "")
          entry.target = self
          entry.tag = pose.rawValue
        }
        menu.addItem(withTitle: "Play animation", action: nil, keyEquivalent: "").submenu = poses
      }
      menu.addItem(.separator())
      if !state.working { add("Permission guide…", #selector(showGuide)) }
      add("Settings…", #selector(settings))
      if AppUpdates.shared.available { add("Check for Updates…", #selector(checkForUpdates)) }
    }
    add("Quit SAND", #selector(quit))
  }
  @objc func showReaction(_ item: NSMenuItem) { pet.preview(Reaction.allCases[item.tag]) }
  @objc func showPose(_ sender: NSMenuItem) {
    if !pet.isVisible { pet.reveal() }
    if let pose = Pose(rawValue: sender.tag) { pet.react(pose) }
  }
  @objc func screensChanged() {
    stop()
    pet.resize()
    positionChat()
    if let guide { positionGuide(guide) }
  }
  @objc func stop() { state.cancel() }
  @objc func checkForUpdates() { AppUpdates.shared.check() }
  @objc func quit() {
    stop()
    NSApp.terminate(nil)
  }
  @objc func togglePet() {
    if pet.isVisible {
      closeChat()
      pet.conceal()
    } else {
      pet.reveal()
    }
  }
  @objc func center() {
    guard let area = NSScreen.main?.visibleFrame else { return }
    pet.resize(at: CGPoint(x: area.midX, y: area.midY))
    pet.reveal()
    positionChat()
  }
  func toggleChat() { if chat?.isVisible == true { closeChat() } else { openChat() } }
  @objc func openChat() {
    if guide != nil {
      showGuide()
      return
    }
    guard !state.performing else { return }
    if !pet.isVisible { pet.reveal() }
    if !state.working { pet.react(.wave) }
    if let front = NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != ProcessInfo.processInfo.processIdentifier
    {
      state.origin = front
    }
    pet.interacted()
    pet.anchored = true
    if chat == nil {
      let host = NSHostingController(rootView: ChatView(state: state))
      host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
      let panel = BubblePanel(
        contentRect: NSRect(x: 0, y: 0, width: 355, height: 246), styleMask: [.borderless],
        backing: .buffered, defer: false)
      panel.title = "Ask SAND"
      panel.isFloatingPanel = true
      panel.level = .floating
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.hidesOnDeactivate = false
      panel.hasShadow = true
      panel.isReleasedWhenClosed = false
      panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
      panel.contentViewController = host
      panel.delegate = self
      chat = panel
    }
    NSApp.activate()
    chat?.makeKeyAndOrderFront(nil)
    positionChat()
  }
  func closeChat() {
    guard !state.sendingMail else { return }
    chat?.orderOut(nil)
    chat?.delegate = nil
    chat = nil
    pet.anchored = false
  }
  func windowDidResize(_ notification: Notification) {
    if notification.object as? NSPanel === chat { positionChat() }
    if let guide, notification.object as? NSPanel === guide,
      let area = guide.screen?.visibleFrame, !area.contains(guide.frame)
    {
      positionGuide(guide)
    }
  }
  private func positionChat() {
    guard let chat, let a = pet.screen?.visibleFrame else { return }
    let size = chat.frame.size
    let left = min(pet.frame.minX, pet.controls.frame.minX) - size.width - 8
    let x = left > a.minX + 8 ? left : max(pet.frame.maxX, pet.controls.frame.maxX) + 8
    let y = pet.frame.minY - 47
    chat.setFrameOrigin(
      CGPoint(
        x: max(a.minX + 8, min(x, a.maxX - size.width - 8)),
        y: max(a.minY + 8, min(y, a.maxY - size.height - 8))))
  }
  @objc func showGuide() {
    guard !state.working, !state.sendingMail else { return }
    if let guide {
      presentGuide(guide)
      return
    }
    resumeRequest = chat?.isVisible == true
    resumePreferences = preferences?.isVisible == true
    if resumeRequest { chat?.orderOut(nil) }
    preferences?.orderOut(nil)
    let host = NSHostingController(
      rootView: AccessGuide(
        app: Bundle.main.bundleURL, resume: resumeRequest,
        close: { [weak self] in self?.guide?.close() }))
    host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
    let panel = NSPanel(contentViewController: host)
    panel.title = "SAND permissions"
    panel.styleMask = [.titled, .closable]
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.isFloatingPanel = true
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    panel.delegate = self
    guide = panel
    presentGuide(panel)
  }
  private func presentGuide(_ panel: NSPanel) {
    // NSHostingController can report a one-point frame until its first layout.
    if let view = panel.contentView {
      view.layoutSubtreeIfNeeded()
      let size = view.fittingSize
      if size.width > 1 && size.height > 1 { panel.setContentSize(size) }
    }
    positionGuide(panel)
    NSApp.activate()
    panel.makeKeyAndOrderFront(nil)
    panel.orderFrontRegardless()
    DispatchQueue.main.async { [weak self, weak panel] in
      guard let self, let panel, self.guide === panel else { return }
      self.positionGuide(panel)
    }
  }
  private func positionGuide(_ panel: NSPanel) {
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        ?? pet.screen ?? NSScreen.main
    else { return }
    let area = screen.visibleFrame.insetBy(dx: 12, dy: 8)
    let x = pet.feet.x < area.midX ? area.maxX - panel.frame.width : area.minX
    let y = area.midY + panel.frame.height / 2
    panel.setFrameTopLeftPoint(CGPoint(x: max(area.minX, x), y: min(area.maxY, y)))
  }
  func windowWillClose(_ notification: Notification) {
    guard let guide, notification.object as? NSPanel === guide else { return }
    self.guide = nil
    let request = resumeRequest
    let settings = resumePreferences
    resumeRequest = false
    resumePreferences = false
    if request {
      NSApp.activate()
      chat?.makeKeyAndOrderFront(nil)
      positionChat()
    } else if settings {
      showSettings(ai: false)
    }
  }
  @objc func settings() { showSettings(ai: false) }
  func showSettings(ai: Bool) {
    if guide != nil {
      showGuide()
      return
    }
    closeChat()
    if preferences == nil {
      let host = NSHostingController(rootView: SettingsView(state: state))
      let window = NSWindow(contentViewController: host)
      window.title = "SAND Settings"
      window.styleMask = [.titled, .closable, .miniaturizable]
      window.isReleasedWhenClosed = false
      window.level = .floating
      window.center()
      preferences = window
    }
    NSApp.activate()
    preferences?.makeKeyAndOrderFront(nil)
    if ai {
      DispatchQueue.main.async {
        NotificationCenter.default.post(name: Notification.Name("SandShowAI"), object: nil)
      }
    }
  }
}

MainActor.assumeIsolated {
  let application = NSApplication.shared
  let desktop = Desktop()
  application.delegate = desktop
  withExtendedLifetime(desktop) { application.run() }
}
