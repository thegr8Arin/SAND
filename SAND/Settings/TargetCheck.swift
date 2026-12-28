import AppKit
import SwiftUI

/// A short, read-only inspection. No browser launch, mouse clicks or synthetic keystrokes.
@MainActor final class TargetCheck: ObservableObject {
  @Published private(set) var running = false
  @Published private(set) var result = ""
  private var job: Task<Void, Never>?
  private let dockRing = Outline()
  private let barRing = Outline()
  private final class Outline: NSPanel {
    init() {
      super.init(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      isOpaque = false
      backgroundColor = .clear
      hidesOnDeactivate = false
      ignoresMouseEvents = true
      isReleasedWhenClosed = false
      hasShadow = false
      level = .statusBar
      collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
      contentView?.wantsLayer = true
      contentView?.layer?.borderColor = NSColor.systemYellow.cgColor
      contentView?.layer?.borderWidth = 3
      contentView?.layer?.cornerRadius = 11
    }
    func mark(_ box: CGRect?) -> Bool {
      guard let box, let height = NSScreen.screens.first?.frame.height else {
        orderOut(nil)
        return false
      }
      let rect = CGRect(x: box.minX, y: height - box.maxY, width: box.width, height: box.height)
      guard
        NSScreen.screens.contains(where: { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) })
      else {
        orderOut(nil)
        return false
      }
      setFrame(rect.insetBy(dx: -3, dy: -3), display: true)
      if !isVisible { orderFrontRegardless() }
      return true
    }
  }
  func cancel() {
    job?.cancel()
    job = nil
    dockRing.orderOut(nil)
    barRing.orderOut(nil)
    running = false
  }
  func start(_ browser: URL?) {
    cancel()
    guard let browser, let id = Bundle(url: browser)?.bundleIdentifier else {
      result = "Choose an installed browser."
      return
    }
    running = true
    result = "Checking your Dock…"
    job = Task { [weak self] in
      guard let self else { return }
      let deadline = CACurrentMediaTime() + 12
      var sawBar = false
      while !Task.isCancelled && CACurrentMediaTime() < deadline && AXIsProcessTrusted() {
        let active = NSWorkspace.shared.frontmostApplication
        let pid = active?.bundleIdentifier == id ? active?.processIdentifier : nil
        let (scan, bar) = await Task.detached { () -> (DockScan, CGRect?) in
          let scan = TargetLocator.dockItem(for: browser)
          let bar = pid.flatMap { TargetLocator.address(AXUIElementCreateApplication($0))?.box }
          return (scan, bar)
        }.value
        guard !Task.isCancelled else { return }
        let shown = dockRing.mark(scan.target?.box)
        let field = barRing.mark(bar)
        sawBar = sawBar || field
        result =
          (shown ? scan.note : scan.target == nil ? scan.note : "Dock icon is off screen")
          + (sawBar ? " · Address bar found" : " · Address bar not seen")
        do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
      }
      if !Task.isCancelled { cancel() }
    }
  }
}

struct TargetCheckRow: View {
  let pet: PetPanel
  let browser: String
  @StateObject private var probe = TargetCheck()
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Button(probe.running ? "Stop checking" : "Highlight browser targets") {
        if probe.running {
          probe.cancel()
        } else {
          let browser = ActionRunner(pet).appURL(.site("Example", "example.org"))
          probe.start(browser)
        }
      }
      Text(
        "For 12 seconds, highlight the Dock icon and any verified address bar. Switch to your browser and press ⌘L. SAND won’t click or type."
      ).font(.caption).foregroundStyle(.secondary)
      if !probe.result.isEmpty { Text(probe.result).font(.callout).textSelection(.enabled) }
    }.onChange(of: browser) { _, _ in probe.cancel() }.onDisappear { probe.cancel() }
  }
}
