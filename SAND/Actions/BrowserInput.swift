import AppKit

// Adapted from OsmoDive Sources/Dive/Input.swift at 2a13713 (MIT).
// Retain the source tag, require a target PID, and emit one character at a time.
enum BrowserInput {
  static let tag = Int64.random(in: 1...Int64.max)
  static func ours(_ e: NSEvent) -> Bool {
    e.cgEvent?.getIntegerValueField(.eventSourceUserData) == tag
  }
  /// A single move delivered only to this browser. No click or global pointer warp.
  static func hover(_ box: CGRect, pid: pid_t) throws {
    try Task.checkCancellation()
    guard AXIsProcessTrusted(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let event = CGEvent(
        mouseEventSource: nil, mouseType: .mouseMoved,
        mouseCursorPosition: CGPoint(x: box.midX, y: box.midY), mouseButton: .left)
    else { throw NavigationPause("Browser focus changed. I stopped before hovering.") }
    event.flags = []
    event.setIntegerValueField(.eventSourceUserData, value: tag)
    event.postToPid(pid)
  }
  static func press(_ code: CGKeyCode, pid: pid_t, command: Bool = false, text: String? = nil)
    throws
  {
    try Task.checkCancellation()
    guard AXIsProcessTrusted(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
    else {
      throw SandError("Browser focus changed. I stopped typing.")
    }
    for event in [down, up] {
      event.flags = command ? .maskCommand : []
      event.setIntegerValueField(.eventSourceUserData, value: tag)
      if let text {
        let units = Array(text.utf16)
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
      }
      event.postToPid(pid)
    }
  }
}
