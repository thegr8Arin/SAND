import AppKit

@MainActor final class TaskBadge: NSPanel {
  private let label = NSTextField(labelWithString: "")
  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    isOpaque = false
    backgroundColor = .clear
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    level = .statusBar
    label.font = .systemFont(ofSize: 12, weight: .semibold)
    label.textColor = .white
    label.alignment = .center
    contentView?.wantsLayer = true
    contentView?.layer?.backgroundColor = NSColor(white: 0.10, alpha: 0.9).cgColor
    contentView?.layer?.cornerRadius = 13
    contentView?.addSubview(label)
  }

  func show(_ message: String, above pet: PetPanel) {
    guard !message.isEmpty, pet.isVisible else {
      orderOut(nil)
      return
    }
    if label.stringValue != message {
      label.stringValue = message
      label.sizeToFit()
      let width = label.frame.width + 22
      setContentSize(NSSize(width: width, height: 26))
      label.frame.origin = CGPoint(x: 11, y: (26 - label.frame.height) / 2)
    }
    follow(pet)
    if !isVisible { orderFrontRegardless() }
  }

  func follow(_ pet: PetPanel) {
    guard let area = pet.screen?.visibleFrame else { return }
    let box = pet.frame
    let x = max(area.minX, min(area.maxX - frame.width, box.midX - frame.width / 2))
    let y = box.maxY + 29 > area.maxY ? box.minY - 31 : box.maxY + 3
    if frame.minX != x || frame.minY != y { setFrameOrigin(CGPoint(x: x, y: y)) }
  }
}
