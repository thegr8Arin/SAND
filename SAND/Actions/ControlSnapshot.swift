import AppKit

struct VisibleControl: @unchecked Sendable {
  let element: AXUIElement
  let label: String
  let role: String
  let box: CGRect
  var search = false
  var focused = false
  var empty: Bool?
  // Only for local revalidation. Never include link URLs in the model payload.
  var destination: URL?
  var writable: Bool {
    ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role)
  }
}

struct NavigationPause: LocalizedError {
  enum Reason { case blocked, loading, stale }
  let reason: Reason
  let explanation: String
  var errorDescription: String? { explanation }
  init(_ text: String, _ reason: Reason = .blocked) {
    self.reason = reason
    explanation = text
  }
}

/// Keep only the active document. Address bars, tab names and other sites must
/// never be considered candidates for a page-level operation.
struct DocumentTarget: @unchecked Sendable {
  let element: AXUIElement
  let url: URL
  var host: String { url.host?.lowercased() ?? "" }
  static let browsers: Set<String> = [
    "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac",
    "com.brave.Browser", "company.thebrowser.Browser",
  ]
  var loading: Bool {
    TargetLocator.get(element, "AXLoaded") as? Bool == false
      || TargetLocator.get(element, "AXElementBusy") as? Bool == true
  }
  static func find(in window: AXUIElement, host: String?) throws -> Self {
    var queue = [window]
    var cursor = 0
    let deadline = CACurrentMediaTime() + 1.3
    while cursor < queue.count && cursor < 160 && CACurrentMediaTime() < deadline {
      try Task.checkCancellation()
      let item = queue[cursor]
      cursor += 1
      let role = TargetLocator.get(item, kAXRoleAttribute) as? String
      if role == "AXWebArea" {
        let raw =
          TargetLocator.get(item, kAXURLAttribute)
          ?? TargetLocator.get(window, kAXDocumentAttribute)
        guard let value = (raw as? URL)?.absoluteString ?? raw as? String,
          let url = URL(string: value), let actual = url.host?.lowercased(),
          Intent.matches(value, domain: host ?? actual), !actual.isEmpty
        else {
          throw NavigationPause(
            "I couldn’t confirm the requested site. Return to it to resume.", .loading)
        }
        return .init(element: item, url: url)
      }
      if ["AXToolbar", "AXButton", "AXTextField", "AXMenuBar", "AXSheet", "AXTab", "AXRadioButton"]
        .contains(role ?? "")
      {
        continue
      }
      if let children = TargetLocator.get(item, kAXChildrenAttribute) as? [AXUIElement] {
        queue.append(contentsOf: children.prefix(40))
      }
    }
    throw NavigationPause(
      "I couldn’t find the active page. Bring it to the front and resume.", .loading)
  }
}

struct ControlSnapshot: @unchecked Sendable {
  typealias AX = TargetLocator
  let pid: pid_t
  let window: AXUIElement
  let controls: [VisibleControl]
  var document: DocumentTarget?
  var seekPosition: Double?
  var labels: [NavigationLabel] {
    controls.enumerated().map {
      .init(
        id: $0.offset, label: $0.element.label, role: $0.element.role, search: $0.element.search)
    }
  }
  static let roles: Set<String> = [
    "AXButton", "AXLink", "AXRadioButton", "AXTextField", "AXSearchField", "AXCheckBox",
    "AXTextArea", "AXComboBox", "AXPopUpButton", "AXDisclosureTriangle", "AXMenuButton", "AXTab",
  ]
  static func sanitized(_ value: String) -> String? {
    let clean = value.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
      .joined(separator: " ")
    guard !clean.isEmpty, clean.count <= 95, !clean.contains("@"), !clean.contains("://"),
      clean.range(of: #"\d{6,}|[\u202A-\u202E\u2066-\u2069]"#, options: .regularExpression) == nil
    else { return nil }
    return clean
  }
  static func isPrivate(_ label: String) -> Bool {
    label.range(
      of:
        #"(?i)\b(?:pin|one.time code|passcode|password|verification code|security code|otp|credit card|cvv|recovery key|api key|secret key)\b"#,
      options: .regularExpression) != nil
  }
  static func isSearchHint(_ hint: String) -> Bool {
    let words = NavigationGoal.words(hint)
    if words.range(of: #"\b(search|find|look up)\b"#, options: .regularExpression) != nil {
      return true
    }
    // Some media search boxes list the searchable categories instead of a verb.
    let categories = Set(words.split(separator: " "))
    return categories.contains("titles")
      && !categories.isDisjoint(with: ["people", "genres", "actors", "artists"])
  }

  static func privateField(_ element: AXUIElement, role: String) -> Bool {
    guard ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) else {
      return false
    }
    if AX.get(element, kAXSubroleAttribute) as? String == "AXSecureTextField" { return true }
    for attr in [
      kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute,
      kAXIdentifierAttribute, "AXDOMIdentifier", kAXHelpAttribute,
    ] {
      if let hint = AX.get(element, attr) as? String {
        let spaced = hint.replacingOccurrences(
          of: #"([a-z])([A-Z])"#, with: "$1 $2", options: .regularExpression)
        if isPrivate(NavigationGoal.words(spaced)) { return true }
      }
    }
    return false
  }

  static func name(_ el: AXUIElement, _ role: String) -> String? {
    for attr in [
      kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute,
    ] {
      if let text = AX.get(el, attr) as? String, let label = sanitized(text) { return label }
    }
    if role == "AXButton" || role == "AXLink" {
      // Some controls expose the accessible name only on an image or text child.
      for node in (AX.get(el, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(4) {
        let child = AX.get(node, kAXRoleAttribute) as? String
        guard child == "AXImage" || child == "AXStaticText" else { continue }
        let attr = child == "AXImage" ? kAXDescriptionAttribute : kAXValueAttribute
        if let text = AX.get(node, attr) as? String, let label = sanitized(text) { return label }
      }
    }
    return nil
  }
  static func read(_ element: AXUIElement) -> VisibleControl? {
    guard let role = AX.get(element, kAXRoleAttribute) as? String,
      roles.contains(role) || role == "AXImage",
      !privateField(element, role: role),
      AX.get(element, kAXEnabledAttribute) as? Bool != false, let box = AX.rect(element)
    else { return nil }
    let identifier = [kAXIdentifierAttribute, "AXDOMIdentifier", kAXRoleDescriptionAttribute]
      .compactMap { AX.get(element, $0) as? String }.joined(separator: " ")
    let search =
      (["AXTextField", "AXComboBox"].contains(role) && identifier.lowercased().contains("search"))
      || role == "AXSearchField"
      || AX.get(element, kAXSubroleAttribute) as? String == "AXSearchField"
    guard
      let label = name(element, role)
        ?? (search ? "Search" : role == "AXTextArea" ? "Text editor" : nil), !isPrivate(label)
    else {
      return nil
    }
    var control = VisibleControl(element: element, label: label, role: role, box: box)
    if control.writable {
      control.focused = AX.get(element, kAXFocusedAttribute) as? Bool == true
      if let length = AX.get(element, kAXNumberOfCharactersAttribute) as? NSNumber {
        control.empty = length.intValue == 0
      }
    }
    if role == "AXLink" {
      let href = AX.get(element, kAXURLAttribute)
      control.destination = (href as? URL) ?? (href as? String).flatMap { URL(string: $0) }
    }
    let hint = (AX.get(element, kAXPlaceholderValueAttribute) as? String ?? "") + " " + label
    control.search =
      control.writable
      && (search || isSearchHint(hint))
    return control
  }
  static func scan(
    pid: pid_t, web: Bool = false, host: String? = nil, original: AXUIElement? = nil,
    hoverTitle: String? = nil, observePlayback: Bool = false
  )
    throws -> Self
  {
    guard AXIsProcessTrusted() else {
      throw SandError("Allow SAND in Accessibility to inspect controls.")
    }
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(ax, 0.16)
    guard let window = AX.child(ax, kAXFocusedWindowAttribute), let frame = AX.rect(window)
    else { throw NavigationPause("Waiting for the active window timed out.", .loading) }
    guard original.map({ CFEqual($0, window) }) ?? true
    else {
      throw NavigationPause("Bring the original window forward to continue.")
    }
    let doc = web ? try DocumentTarget.find(in: window, host: host) : nil
    if doc?.loading == true {
      throw NavigationPause("The page is still loading. Resume when it’s ready.", .loading)
    }
    let viewport = doc.flatMap { AX.rect($0.element) }?.intersection(frame) ?? frame
    var queue = [doc?.element ?? window]
    var items = [VisibleControl]()
    var seekPosition: Double?
    let deadline = CACurrentMediaTime() + 2.8
    var cursor = 0
    while cursor < queue.count && cursor < 1100 && items.count < 96
      && CACurrentMediaTime() < deadline
    {
      try Task.checkCancellation()
      let node = queue[cursor]
      cursor += 1
      let role = AX.get(node, kAXRoleAttribute) as? String ?? ""
      if role == "AXWebArea" { guard let doc, CFEqual(doc.element, node) else { continue } }
      if observePlayback, role == "AXSlider", doc != nil,
        let label = name(node, role),
        label.range(of: #"(?i)\b(seek|scrubber|playback position)\b"#, options: .regularExpression)
          != nil,
        let box = AX.rect(node), viewport.contains(CGPoint(x: box.midX, y: box.midY))
      {
        seekPosition = (AX.get(node, kAXValueAttribute) as? NSNumber)?.doubleValue
        continue
      }
      if role == "AXImage", let hoverTitle, doc != nil {
        // Retain only an exact title match, never page images or alt text in bulk.
        if let label = name(node, role), NavigationGoal.words(label) == hoverTitle,
          let item = read(node), item.box.width >= 60, item.box.height >= 40,
          viewport.contains(CGPoint(x: item.box.midX, y: item.box.midY))
        {
          items.append(item)
        }
        continue
      }
      if roles.contains(role) {
        if let box = AX.rect(node), viewport.contains(CGPoint(x: box.midX, y: box.midY)) {
          if privateField(node, role: role) {
            throw NavigationPause(
              "A private field is visible. Finish this step yourself, then continue. I won’t read or enter a PIN or password."
            )
          }
          if let item = read(node) { items.append(item) }
        }
        continue
      }
      if ["AXStaticText", "AXImage", "AXScrollBar", "AXMenuBar"].contains(role)
        || (web && role == "AXToolbar")
      {
        continue
      }
      if queue.count < 1700, let children = AX.get(node, kAXChildrenAttribute) as? [AXUIElement] {
        queue.append(contentsOf: children.prefix(min(160, 1700 - queue.count)))
      }
    }
    if !web {
      let menu = applicationCommands(ax)
      if let focused = AX.child(ax, kAXFocusedUIElementAttribute), let field = read(focused),
        field.writable, !items.contains(where: { CFEqual($0.element, focused) })
      {
        items.insert(field, at: 0)
      }
      items += menu
    }
    return .init(
      pid: pid, window: window, controls: items, document: doc, seekPosition: seekPosition)
  }
  // Inspect only first-level command titles. Skip recents, document lists and submenus.
  static func applicationCommands(_ app: AXUIElement) -> [VisibleControl] {
    guard let bar = AX.child(app, kAXMenuBarAttribute) else { return [] }
    func children(_ item: AXUIElement) -> [AXUIElement] {
      AX.get(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    let deadline = CACurrentMediaTime() + 0.55
    var entries = [VisibleControl]()
    for heading in children(bar).dropFirst(2).prefix(10) {
      guard let title = name(heading, "AXMenuBarItem"),
        !["Window", "Help", "History", "Bookmarks", "Recent", "Profiles"].contains(title),
        let box = AX.rect(heading), let menu = children(heading).first
      else { continue }
      for item in children(menu).prefix(40) {
        if Task.isCancelled || entries.count >= 64 || CACurrentMediaTime() > deadline {
          return entries
        }
        guard AX.get(item, kAXRoleAttribute) as? String == "AXMenuItem",
          let command = name(item, "AXMenuItem"), SuggestedAction.safe(command),
          !isPrivate(command),
          AX.get(item, kAXEnabledAttribute) as? Bool == true, children(item).isEmpty
        else { continue }
        entries.append(
          VisibleControl(
            element: item, label: title + " → " + command,
            role: "AXMenuItem", box: box))
      }
    }
    return entries
  }

  var summary: String {
    let objects = labels.filter { SuggestedAction.safe($0.label) }.map {
      let item = controls[$0.id]
      var info = [
        "id": String($0.id), "role": $0.search ? "search field" : $0.role, "name": $0.label,
      ]
      if item.focused { info["focused"] = "yes" }
      if let empty = item.empty { info["empty"] = empty ? "yes" : "no" }
      return info
    }
    return String(
      decoding: (try? JSONSerialization.data(withJSONObject: objects, options: .sortedKeys))
        ?? Data(), as: UTF8.self)
  }
  func validate() throws {
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(ax, 0.15)
    guard AXIsProcessTrusted(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let focused = AX.child(ax, kAXFocusedWindowAttribute), CFEqual(window, focused)
    else {
      throw NavigationPause("The active window changed. Bring it back to continue.")
    }
    if let document {
      let latest = try DocumentTarget.find(in: focused, host: document.host)
      guard CFEqual(document.element, latest.element), latest.url == document.url, !latest.loading
      else {
        throw NavigationPause("The page kept changing. Resume when it settles.", .stale)
      }
    }
  }
  func check(_ item: VisibleControl) throws {
    try validate()
    if item.role == "AXMenuItem" {
      let matches = Self.applicationCommands(AXUIElementCreateApplication(pid)).filter {
        $0.label == item.label
      }
      guard matches.count == 1, let entry = matches.first, CFEqual(entry.element, item.element)
      else {
        throw NavigationPause("The menu changed. I’ll check again.", .stale)
      }
      return
    }
    guard let actual = Self.read(item.element), actual.role == item.role,
      actual.label == item.label, actual.destination == item.destination,
      actual.search == item.search, abs(actual.box.midX - item.box.midX) < 4,
      abs(actual.box.midY - item.box.midY) < 4
    else {
      throw NavigationPause("The target moved. I stopped before pressing it.", .stale)
    }
    let system = AXUIElementCreateSystemWide()
    var hit: AXUIElement?
    guard
      AXUIElementCopyElementAtPosition(system, Float(item.box.midX), Float(item.box.midY), &hit)
        == AXError.success
    else {
      throw NavigationPause("The control is no longer visible.", .stale)
    }
    for _ in 0..<12 {
      guard let current = hit else { break }
      if CFEqual(current, item.element) { return }
      hit = AX.child(current, kAXParentAttribute)
    }
    throw NavigationPause("Another item covers that control.", .stale)
  }
}
