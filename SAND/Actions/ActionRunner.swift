import AppKit

@MainActor final class ActionRunner {
  let pet: PetPanel
  let workspace = NSWorkspace.shared
  var automaticallyOpen = false
  var continuingInPage = false
  var status: (String) -> Void = { _ in }
  private(set) var openedWindow: AXUIElement?
  init(_ pet: PetPanel) { self.pet = pet }

  enum Result {
    case done(String)
    case offerDirect(String)
  }

  func appURL(_ intent: Intent) -> URL? {
    if case .app(_, let id) = intent {
      return workspace.urlForApplication(withBundleIdentifier: id)
    }
    if let id = UserDefaults.standard.string(forKey: "browser"), !id.isEmpty {
      return workspace.urlForApplication(withBundleIdentifier: id)
    }
    return intent.url.flatMap { workspace.urlForApplication(toOpen: $0) }
  }
  func direct(_ intent: Intent) async throws -> Result {
    try Task.checkCancellation()
    guard let app = appURL(intent) else { throw SandError("I couldn’t find that app on your Mac.") }
    if let url = intent.url {
      let browser = try await workspace.open([url], withApplicationAt: app, configuration: .init())
      if AXIsProcessTrusted(), let host = url.host,
        DocumentTarget.browsers.contains(browser.bundleIdentifier ?? "")
      {
        return try await waitForPage(browser, host: host)
      }
      return .done("Sent the link to your browser.")
    }
    let opened = try await workspace.openApplication(at: app, configuration: .init())
    if continuingInPage { try await waitForApp(opened) }
    return .done("Opened \(app.deletingPathExtension().lastPathComponent).")
  }
  func location(_ rect: CGRect) -> CGPoint {
    Motion.macPoint(
      CGPoint(x: rect.midX, y: rect.midY), height: NSScreen.screens.first?.frame.height ?? 0)
  }
  func run(_ intent: Intent, animated: Bool) async throws -> Result {
    if case .shortcut(let name) = intent {
      pet.react(.running, loop: true)
      try await ShortcutRun().run(name)
      return .done("Finished " + name + ".")
    }
    if case .sequence(let steps) = intent {
      var results = [String]()
      for step in steps {
        try Task.checkCancellation()
        switch try await run(step, animated: animated) {
        case .done(let message): results.append(message)
        case .offerDirect:
          throw SandError(
            "Paused at “" + step.title
              + "”. I couldn’t verify the browser field. Remaining actions were cancelled.")
        }
      }
      return .done(results.joined(separator: " "))
    }
    openedWindow = nil
    guard let url = appURL(intent), let id = Bundle(url: url)?.bundleIdentifier else {
      throw SandError("I couldn’t find that app. Check your browser settings.")
    }
    guard animated, AXIsProcessTrusted() else {
      pet.trace.record("Direct opening")
      return try await direct(intent)
    }
    if let target = intent.url {
      guard ["com.apple.Safari", "com.google.Chrome"].contains(id),
        target.query == nil, target.fragment == nil, target.absoluteString.utf8.count <= 96,
        SuggestedAction.safeURL(target.absoluteString) != nil
      else {
        return try await direct(intent)
      }
      guard target.scheme == "https" else { throw SandError("That link isn’t supported.") }
    }
    let home = pet.feet
    let scan = await Task.detached { TargetLocator.dockItem(for: url) }.value
    pet.trace.record(scan.note)
    try Task.checkCancellation()
    if let target = scan.target,
      let screen = NSScreen.screens.first(where: { $0.frame.contains(location(target.box)) })
    {
      var aim = target
      var pressed = false
      for attempt in 0..<3 {
        try Task.checkCancellation()
        let dock = aim.box
        let center = location(dock)
        guard screen.frame.contains(center) else { break }
        let bounds = CGRect(
          x: center.x - dock.width / 2, y: center.y - dock.height / 2, width: dock.width,
          height: dock.height)
        let path = DockPath(home: home, icon: bounds, screen: screen.frame, width: pet.frame.width)
        if attempt == 0 {
          pet.trace.record("Found Dock icon")
          try await approach(path)
        } else {
          pet.trace.record("Adjusted for moving Dock")
          try await pet.go(path.landing, jump: true)
        }
        try Task.checkCancellation()
        guard AXIsProcessTrusted(), let fresh = TargetLocator.dockItem(for: url).target else {
          break
        }
        if !fresh.reached(from: aim, feet: pet.feet, landing: path.landing) {
          aim = fresh
          continue
        }
        try Task.checkCancellation()
        guard AXUIElementPerformAction(fresh.element, kAXPressAction as CFString) == .success else {
          throw SandError("macOS couldn’t press the Dock item. Try direct opening.")
        }
        pet.trace.record("Pressed Dock icon on landing")
        pressed = true
        break
      }
      if !pressed {
        try Task.checkCancellation()
        guard automaticallyOpen && AXIsProcessTrusted() else {
          throw SandError("The Dock moved. I stopped before pressing it.")
        }
        pet.trace.record("Dock unstable · launched requested app")
        _ = try await workspace.openApplication(at: url, configuration: .init())
      }
    } else {
      try Task.checkCancellation()
      pet.trace.record("Dock item unavailable · launched app")
      _ = try await workspace.openApplication(at: url, configuration: .init())
    }
    pet.react(.waiting, loop: true)
    for _ in 0..<65 {
      try await Task.sleep(for: .milliseconds(100))
      if workspace.frontmostApplication?.bundleIdentifier == id { break }
    }
    guard let browser = workspace.frontmostApplication, browser.bundleIdentifier == id else {
      throw SandError("I couldn’t confirm which app opened. I stopped.")
    }
    guard let website = intent.url, let domain = website.host else {
      return .done("Opened \(browser.localizedName ?? "the app").")
    }
    let pid = browser.processIdentifier
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(ax, 0.22)
    if id == "com.google.Chrome" {
      AXUIElementSetAttributeValue(ax, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }
    func fallback() async throws -> Result {
      // No characters have been sent at this point. Never retry a submission.
      try Task.checkCancellation()
      guard browser.isActive else { throw SandError("Browser focus changed. I stopped.") }
      if automaticallyOpen {
        pet.trace.record("No verified address field · used requested URL directly")
        return try await direct(intent)
      }
      return .offerDirect("I couldn’t verify the address bar. Open the link directly?")
    }
    for _ in 0..<30 {
      try Task.checkCancellation()
      if TargetLocator.child(ax, kAXFocusedWindowAttribute) != nil { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    guard let original = TargetLocator.child(ax, kAXFocusedWindowAttribute) else {
      return try await fallback()
    }
    pet.trace.record("Browser ready")
    // Keep the person's existing tab intact.
    try BrowserInput.press(17, pid: pid, command: true)
    try await Task.sleep(for: .milliseconds(420))
    guard let window = TargetLocator.child(ax, kAXFocusedWindowAttribute), CFEqual(original, window)
    else { return try await fallback() }
    try BrowserInput.press(37, pid: pid, command: true)
    var field: (element: AXUIElement, window: AXUIElement, box: CGRect)?
    for _ in 0..<12 {
      try await Task.sleep(for: .milliseconds(75))
      field = TargetLocator.address(ax)
      if field != nil { break }
    }
    guard let field, CFEqual(field.window, window) else { return try await fallback() }
    pet.trace.record("Address bar verified")
    let center = location(field.box)
    try await approachField(center: center, width: field.box.width)
    let address = website.absoluteString
    func stillFocused() -> Bool {
      guard let current = TargetLocator.address(ax) else { return false }
      return CFEqual(current.window, window) && CFEqual(current.element, field.element)
        && abs(current.box.midX - field.box.midX) < 6 && abs(current.box.midY - field.box.midY) < 6
    }
    try await enter(
      address, center: center, width: field.box.width,
      focused: stillFocused,
      read: { TargetLocator.get(field.element, kAXValueAttribute) as? String },
      type: { try BrowserInput.press(0, pid: pid, text: $0) },
      submit: { try BrowserInput.press(36, pid: pid) })
    pet.trace.record("Checked text and pressed Return")
    openedWindow = window
    return try await waitForPage(browser, host: domain)
  }

  private func waitForApp(_ app: NSRunningApplication) async throws {
    for _ in 0..<45 {
      try Task.checkCancellation()
      if app.isActive { return }
      try await Task.sleep(for: .milliseconds(100))
    }
    throw SandError("I couldn’t confirm which app opened. I stopped.")
  }

  private func waitForPage(_ browser: NSRunningApplication, host: String) async throws -> Result {
    status("Waiting for page")
    pet.react(.waiting, loop: true)
    try await waitForApp(browser)
    let root = AXUIElementCreateApplication(browser.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.16)
    let deadline = CACurrentMediaTime() + (continuingInPage ? 4 : 16)
    var previous: DocumentTarget?
    while CACurrentMediaTime() < deadline {
      try await Task.sleep(for: .milliseconds(240))
      guard browser.isActive && AXIsProcessTrusted() else {
        throw SandError("I lost access to the browser and stopped.")
      }
      guard let window = TargetLocator.child(root, kAXFocusedWindowAttribute) else { continue }
      if let openedWindow, !CFEqual(window, openedWindow) {
        throw SandError("The browser window changed. I stopped.")
      }
      // Only inspect the document boundary. Never send a page to the AI here.
      let document = await Task.detached { () -> DocumentTarget? in
        guard let doc = try? DocumentTarget.find(in: window, host: host), !doc.loading else {
          return nil
        }
        return doc
      }.value
      try Task.checkCancellation()
      guard let document else {
        previous = nil
        continue
      }
      if let previous, previous.url == document.url, CFEqual(previous.element, document.element),
        browser.isActive, let current = TargetLocator.child(root, kAXFocusedWindowAttribute),
        CFEqual(window, current)
      {
        openedWindow = window
        pet.trace.record("Verified host and stable document")
        return .done("Reached \(host).")
      }
      previous = document
    }
    pet.trace.record("Page readiness unconfirmed")
    return .done("Sent \(host) to the browser. I couldn’t verify the page yet.")
  }

  func approach(_ path: DockPath) async throws {
    pet.look(at: path.landing)
    try await Task.sleep(for: .milliseconds(200))
    if let origin = path.origin { try await pet.go(origin, jump: true) }
    try await pet.go(path.approach, jump: false)
    try await pet.go(path.landing, jump: true)
  }
  func approachField(center: CGPoint, width: CGFloat) async throws {
    let perch = pet.clamp(
      .init(
        x: center.x - width / 2 - pet.frame.width / 2,
        y: center.y - pet.frame.height * 0.7))
    try await pet.go(perch, jump: true)
  }
  func enter(
    _ address: String, center: CGPoint, width: CGFloat, focused: () -> Bool, read: () -> String?,
    type: (String) throws -> Void, submit: () throws -> Void
  ) async throws {
    try await AddressEntry.run(
      address, focused: focused, read: read,
      type: { index, char in
        pet.look(at: CGPoint(x: center.x - width / 2 + 20 + CGFloat(index) * 7, y: center.y))
        try type(char)
        pet.trace.character()
      },
      submit: {
        pet.trace.submit()
        try submit()
      })
  }
}

enum AddressEntry {
  @MainActor static func run(
    _ address: String, focused: () -> Bool, read: () -> String?,
    type: (Int, String) throws -> Void, submit: () throws -> Void
  ) async throws {
    guard !address.isEmpty else { throw SandError("No address to enter.") }
    for (index, char) in address.enumerated() {
      try Task.checkCancellation()
      guard focused() else { throw SandError("The address bar changed. I stopped typing.") }
      try type(index, String(char))
      try await Task.sleep(for: .milliseconds(66))
    }
    try await Task.sleep(for: .milliseconds(120))
    guard focused(), let text = read(), text == address || text + "/" == address else {
      throw SandError("I couldn’t confirm the typed URL. I left it for you to check.")
    }
    try Task.checkCancellation()
    try submit()
  }
}
