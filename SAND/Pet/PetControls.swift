import AppKit

/// A non-activating strip attached to the pet. The desktop remains focused.
@MainActor final class PetControls: NSPanel {
  var compose: () -> Void = {}
  var audio: () -> Void = {}
  var menuBuilder: () -> NSMenu = { NSMenu() }
  var voice: NSButton!
  override var canBecomeKey: Bool { false }
  init() {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 122, height: 40),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .statusBar
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    let glass = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 122, height: 40))
    glass.material = .hudWindow
    glass.state = .active
    glass.blendingMode = .behindWindow
    glass.appearance = NSAppearance(named: .darkAqua)
    glass.wantsLayer = true
    glass.layer?.cornerRadius = 20
    glass.layer?.masksToBounds = true
    glass.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
    glass.layer?.borderWidth = 0.6
    contentView = glass
    let specs: [(String, String, Selector)] = [
      ("square.and.pencil", "Ask SAND", #selector(ask)),
      ("waveform", "Read replies aloud", #selector(speak)),
      ("chevron.down", "SAND menu", #selector(menuClick(_:))),
    ]
    for (i, item) in specs.enumerated() {
      let icon = NSImage(systemSymbolName: item.0, accessibilityDescription: item.1)!
      let button = NSButton(image: icon, target: self, action: item.2)
      button.symbolConfiguration = .init(pointSize: 14, weight: .medium)
      button.frame = NSRect(x: CGFloat(i) * 40 + 1, y: 0, width: 40, height: 40)
      button.isBordered = false
      button.contentTintColor = .white
      button.toolTip = item.1
      glass.addSubview(button)
      if i == 1 { voice = button }
      if i != 0 {
        let line = NSBox(frame: NSRect(x: CGFloat(i) * 40 + 1, y: 10, width: 1, height: 20))
        line.boxType = .separator
        glass.addSubview(line)
      }
    }
    updateVoice()
  }
  func updateVoice() {
    let on = UserDefaults.standard.bool(forKey: "readAloud")
    voice.contentTintColor = on ? .systemYellow : .white
    voice.toolTip = on ? "Stop reading replies aloud" : "Read replies aloud"
    voice.setAccessibilityLabel(voice.toolTip)
  }
  @objc func ask() { compose() }
  @objc func speak() {
    audio()
    updateVoice()
  }
  @objc func menuClick(_ sender: NSButton) {
    menuBuilder().popUp(positioning: nil, at: NSPoint(x: 0, y: -5), in: sender)
  }
}
