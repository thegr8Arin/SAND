import AppKit
import ApplicationServices

// Only read Dock items and browser chrome. Do not traverse website content.
enum TargetLocator {
  static func get(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else {
      return nil
    }
    return value
  }
  static func child(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
    guard let v = get(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
  }
  static func rect(_ el: AXUIElement) -> CGRect? {
    var position = CGPoint.zero
    var size = CGSize.zero
    guard let p = get(el, kAXPositionAttribute), let s = get(el, kAXSizeAttribute),
      CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
      AXValueGetValue((p as! AXValue), .cgPoint, &position),
      AXValueGetValue((s as! AXValue), .cgSize, &size), size.width > 1, size.height > 1
    else { return nil }
    return CGRect(origin: position, size: size)
  }
  static func address(_ app: AXUIElement) -> (
    element: AXUIElement, window: AXUIElement, box: CGRect
  )? {
    guard let focused = child(app, kAXFocusedUIElementAttribute),
      let window = child(app, kAXFocusedWindowAttribute),
      let role = get(focused, kAXRoleAttribute) as? String,
      ["AXTextField", "AXComboBox"].contains(role),
      get(focused, kAXSubroleAttribute) as? String != "AXSecureTextField",
      let box = rect(focused), let bounds = rect(window),
      bounds.contains(CGPoint(x: box.midX, y: box.midY)),
      box.midY - bounds.minY < 190
    else { return nil }
    var node = focused
    var toolbar = false
    for _ in 0..<16 {
      let kind = get(node, kAXRoleAttribute) as? String
      if kind == "AXWebArea" || kind == "AXSheet" { return nil }
      if kind == "AXToolbar" { toolbar = true }
      if CFEqual(node, window) {
        let label = [kAXIdentifierAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute]
          .compactMap { get(focused, $0) as? String }.joined(separator: " ").lowercased()
        let known = [
          "address", "urlfield", "webaddress", "omnibox", "smartsearch", "search or enter",
        ].contains { label.contains($0) }
        return known && (toolbar || label.contains("address") || label.contains("omnibox"))
          ? (focused, window, box) : nil
      }
      guard let parent = child(node, kAXParentAttribute) else { return nil }
      node = parent
    }
    return nil
  }
}
