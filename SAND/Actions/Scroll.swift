import AppKit

enum ScrollDirection: String {
  case up, down
  var action: String { self == .up ? "AXScrollUpByPage" : "AXScrollDownByPage" }
  static func parse(_ input: String) -> Self? {
    let text = Intent.clean(input).lowercased()
    if ["scroll up", "page up", "scroll up a page", "scroll up one page"].contains(text) {
      return .up
    }
    if ["scroll down", "page down", "scroll down a page", "scroll down one page"].contains(text) {
      return .down
    }
    return nil
  }
}

/// Restrict scrolling to a scroll area under the centre of the intended window.
/// Use the target's AX action or its actual vertical scrollbar. Never inject a global wheel event.
@MainActor private struct ScrollTarget {
  typealias AX = TargetLocator
  let window: AXUIElement
  let area: AXUIElement
  let box: CGRect
  let bar: AXUIElement?
  static func locate(_ app: NSRunningApplication) throws -> Self {
    guard AXIsProcessTrusted(), app.isActive, !app.isTerminated else {
      throw SandError("Scrolling needs Accessibility and the original app in front.")
    }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.15)
    let error = SandError("I couldn’t find a scrollable area in the centre of that window.")
    guard let window = AX.child(root, kAXFocusedWindowAttribute), let frame = AX.rect(window) else {
      throw error
    }
    var hit: AXUIElement?
    guard
      AXUIElementCopyElementAtPosition(root, Float(frame.midX), Float(frame.midY), &hit) == .success
    else { throw error }
    var target: Self?
    for _ in 0..<32 {
      guard let node = hit else { break }
      if CFEqual(node, window) {
        if let target { return target }
        break
      }
      if AX.get(node, kAXRoleAttribute) as? String == kAXScrollAreaRole, let rect = AX.rect(node),
        rect.height > 60, target == nil
      {
        target = Self(
          window: window, area: node, box: rect, bar: AX.child(node, kAXVerticalScrollBarAttribute))
      }
      hit = AX.child(node, kAXParentAttribute)
    }
    throw error
  }

  func apply(_ direction: ScrollDirection) throws {
    try Task.checkCancellation()
    var names: CFArray?
    if AXUIElementCopyActionNames(area, &names) == .success,
      let actions = names as? [String], actions.contains(direction.action)
    {
      guard AXUIElementPerformAction(area, direction.action as CFString) == .success else {
        throw SandError("This app couldn’t scroll there.")
      }
      return
    }
    guard let bar, AX.get(bar, kAXRoleAttribute) as? String == kAXScrollBarRole,
      let before = AX.get(bar, kAXValueAttribute) as? Double, (0...1).contains(before)
    else {
      throw SandError("This app doesn’t expose a usable vertical scrollbar.")
    }
    if direction == .up ? before <= 0 : before >= 1 {
      throw SandError("Already at the edge of the page.")
    }
    let step = direction == .up ? kAXDecrementAction : kAXIncrementAction
    guard AXUIElementPerformAction(bar, step as CFString) == .success else {
      throw SandError("This scrollbar doesn’t accept the requested action.")
    }
  }
}

extension DesktopTask {
  func scroll(_ direction: ScrollDirection, pet: PetPanel, animated: Bool) async throws {
    try await activate()
    guard let app else { throw SandError("The original app closed.") }
    try snapshot?.validate()
    let target = try ScrollTarget.locate(app)
    if let snapshot, !CFEqual(target.window, snapshot.window) {
      throw SandError("The requested window changed. I stopped.")
    }
    if animated {
      let point = ActionRunner(pet).location(target.box)
      try await pet.go(
        pet.clamp(
          CGPoint(
            x: point.x + target.box.width / 2 - pet.frame.width * 0.65,
            y: point.y - pet.frame.height / 2)), jump: true)
      pet.look(
        at: CGPoint(
          x: pet.feet.x + 28, y: pet.feet.y + (direction == .down ? -32 : pet.frame.height + 32)))
    }
    let latest = try ScrollTarget.locate(app)
    guard CFEqual(target.window, latest.window), CFEqual(target.area, latest.area),
      target.box == latest.box
    else {
      throw SandError("That scroll area moved. Nothing was scrolled.")
    }
    try snapshot?.validate()
    try latest.apply(direction)
  }
}
