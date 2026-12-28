import AppKit

/// A writing task never needs the contents of the user's open document.
/// The provider sees only the instruction, before any edit is attempted.
struct DocumentDraft: Equatable {
  let instruction: String
  let appName: String
  let bundleID: String

  init?(request: String, destination: Intent) {
    guard case .app(let name, let id) = destination, RunPolicy.canObserve(id),
      !DocumentTarget.browsers.contains(id), TaskPlanner.canSuggest(request),
      !request.contains("@"), !ControlSnapshot.isPrivate(request), request.count <= 1600
    else { return nil }
    let words = NavigationGoal.words(request)
    let unrelated = words.replacingOccurrences(
      of: #"\b(?:write|create|add to)\b"#, with: "", options: .regularExpression)
    guard SuggestedAction.safe(unrelated),
      words.range(
        of:
          #"\b(?:existing|append|replace|overwrite|current|selected|send|pasteboard|clipboard|mail|message|terminal|script|command|code)\b"#,
        options: .regularExpression) == nil,
      words.range(
        of:
          #"\b(?:write|compose|draft|type|jot down|put|fill|summari[sz]e|generate|make a list)\b"#,
        options: .regularExpression) != nil,
      words.range(
        of: #"\b(?:new|blank|fresh|make|create|add|write|compose|draft)\b"#,
        options: .regularExpression) != nil
    else { return nil }
    instruction = request
    appName = name
    bundleID = id
  }

  static func validated(_ text: String) throws -> String {
    let body = text.replacingOccurrences(of: "\r\n", with: "\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !body.isEmpty, body.count <= 8000, !body.hasPrefix("{\"action\""),
      body.unicodeScalars.allSatisfy({ $0 == "\n" || !CharacterSet.controlCharacters.contains($0) })
    else {
      throw SandError("I couldn’t prepare plain text for the new document. Nothing was written.")
    }
    return body
  }

  func compose(profile: Profile, key: String) async throws -> String {
    var output = ""
    let prompt = """
      Write the actual, original contents of the requested new document. Return ONLY the text to insert.
      Follow the user's language, topic, tone, form, and length. Preserve verbatim text if specified.
      Use real line breaks for poetry, paragraphs and lists. If no subject is specified, choose one.
      Do not describe app actions, claim completion, output JSON or add a preamble. No code fences.
      """
    try await Provider.ask(
      profile, key: key, lines: [Line(role: "user", text: instruction)],
      playful: false, instruction: prompt
    ) { output = $0 }
    try Task.checkCancellation()
    return try Self.validated(output)
  }

  static func isNewDocument(_ title: String) -> Bool {
    let label = NavigationGoal.words(title)
    return [
      "new", "new note", "new document", "new file", "new text file", "new text document",
      "new blank document", "new page", "new plain text document",
    ].contains(label)
  }

  /// Read only the names of menu items bound to the standard New command.
  /// Other items, including recent files, never leave the application.
  static func newCommand(_ app: AXUIElement) -> AXUIElement? {
    guard let bar = TargetLocator.child(app, kAXMenuBarAttribute) else { return nil }
    func children(_ element: AXUIElement) -> [AXUIElement] {
      TargetLocator.get(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    for group in children(bar).prefix(12) {
      guard let menu = children(group).first else { continue }
      for item in children(menu).prefix(48) {
        guard
          (TargetLocator.get(item, kAXMenuItemCmdCharAttribute) as? String)?.lowercased() == "n",
          let modifiers = TargetLocator.get(item, kAXMenuItemCmdModifiersAttribute) as? NSNumber,
          modifiers.intValue == 0,
          let name = TargetLocator.get(item, kAXTitleAttribute) as? String,
          isNewDocument(name)
        else { continue }
        return item
      }
    }
    return nil
  }

  static func isBlank(_ value: String?, count: Int? = nil) -> Bool {
    guard (count ?? 0) <= 2 else { return false }
    guard let value else { return count == 0 }
    return value == "" || value == "\n" || value == "\r\n"
  }

  private static func characterCount(_ element: AXUIElement) -> Int? {
    (TargetLocator.get(element, kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue
  }

  // A rich text editor may omit AXValue for an empty string or expose text only by range.
  private static func content(_ element: AXUIElement) -> String? {
    let count = characterCount(element)
    if let value = TargetLocator.get(element, kAXValueAttribute) as? String,
      !value.isEmpty || count == nil || count == 0
    {
      return value
    }
    guard let count, count >= 0, count <= 32000 else { return nil }
    if count == 0 { return "" }
    var range = CFRange(location: 0, length: count)
    guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
    var result: CFTypeRef?
    guard
      AXUIElementCopyParameterizedAttributeValue(
        element,
        kAXStringForRangeParameterizedAttribute as CFString, parameter, &result) == .success
    else { return nil }
    return result as? String
  }

  @MainActor func insert(
    _ text: String, in app: NSRunningApplication, pet: PetPanel,
    animated: Bool
  ) async throws {
    let pid = app.processIdentifier
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.20)
    func active() throws {
      try Task.checkCancellation()
      guard AXIsProcessTrusted(), app.bundleIdentifier == bundleID, !app.isTerminated,
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
      else { throw SandError("The app changed. I stopped before sending more text.") }
    }
    try active()
    var command: AXUIElement?
    for _ in 0..<8 {
      try active()
      command = Self.newCommand(root)
      if command != nil { break }
      try await Task.sleep(for: .milliseconds(180))
    }
    guard let command else {
      throw SandError("I couldn't verify a New document command in \(appName). Here's the draft.")
    }
    try active()
    // Some editors disable New while the current, untitled document is still empty.
    // Only reuse that state if the focused editor independently proves it is empty.
    if TargetLocator.get(command, kAXEnabledAttribute) as? Bool == true {
      let result = AXUIElementPerformAction(command, kAXPressAction as CFString)
      if result == .actionUnsupported || result == .notImplemented {
        try BrowserInput.press(45, pid: pid, command: true)
      } else if result != .success {
        throw SandError("I couldn’t confirm creation. Check the document before retrying.")
      }
    }
    func focused() -> AXUIElement? { TargetLocator.child(root, kAXFocusedUIElementAttribute) }
    var issue = "The editor never received focus."
    func blankEditor() -> AXUIElement? {
      guard let element = focused(),
        TargetLocator.get(element, kAXRoleAttribute) as? String == "AXTextArea",
        !ControlSnapshot.privateField(element, role: "AXTextArea")
      else {
        issue = "I didn’t find a focused text editor."
        return nil
      }
      guard TargetLocator.get(element, kAXEnabledAttribute) as? Bool != false,
        TargetLocator.rect(element) != nil
      else {
        issue = "The text editor isn't available for writing."
        return nil
      }
      let count = Self.characterCount(element)
      guard (count ?? 0) <= 2, Self.isBlank(Self.content(element), count: count) else {
        issue =
          count == nil
          ? "The editor didn’t report whether it was empty." : "The editor already contains text."
        return nil
      }
      return element
    }
    var editor: AXUIElement?
    for _ in 0..<35 {
      try await Task.sleep(for: .milliseconds(130))
      try active()
      let field = blankEditor()
      if let field, let editor, CFEqual(editor, field) { break }
      editor = field
    }
    guard let editor, let window = TargetLocator.child(root, kAXFocusedWindowAttribute),
      let box = TargetLocator.rect(editor)
    else { throw SandError("\(issue) I kept the draft in chat.") }
    let point = ActionRunner(pet).location(box)
    if animated {
      let side = CGPoint(x: point.x + box.width * 0.38, y: point.y - pet.frame.height / 2)
      try await pet.go(pet.clamp(side), jump: true)
      pet.look(at: point)
    }
    func checkFocus() throws {
      try active()
      guard let current = focused(), CFEqual(editor, current),
        let actual = TargetLocator.child(root, kAXFocusedWindowAttribute), CFEqual(window, actual)
      else { throw SandError("The editor changed. I stopped before writing more.") }
    }
    try checkFocus()
    guard let blank = blankEditor(), CFEqual(blank, editor) else {
      throw SandError("The document is no longer empty. I kept your draft here.")
    }
    // Insert at the caret. Never replace the existing document or use the clipboard.
    var writable = DarwinBoolean(false)
    let selection = kAXSelectedTextAttribute as CFString
    if AXUIElementIsAttributeSettable(editor, selection, &writable) == .success
      && writable.boolValue
    {
      guard AXUIElementSetAttributeValue(editor, selection, text as CFString) == .success else {
        throw SandError("I couldn’t verify the insertion. Check the document before retrying.")
      }
    } else {
      var prefix = ""
      var remaining = text[...]
      while !remaining.isEmpty {
        try checkFocus()
        for _ in 0..<5 {
          let current = Self.content(editor)
          if current == prefix || current == prefix + "\n" { break }
          try await Task.sleep(for: .milliseconds(45))
          try checkFocus()
        }
        guard let current = Self.content(editor), current == prefix || current == prefix + "\n"
        else {
          throw SandError("The document changed. I stopped before typing further.")
        }
        let part = remaining.prefix(6).prefix { $0 != "\n" }
        if part.isEmpty {
          try BrowserInput.press(36, pid: pid)
          prefix.append("\n")
          remaining = remaining.dropFirst()
        } else {
          try BrowserInput.press(0, pid: pid, text: String(part))
          prefix += part
          remaining = remaining.dropFirst(part.count)
        }
        try await Task.sleep(for: .milliseconds(65))
      }
    }
    for _ in 0..<12 {
      try await Task.sleep(for: .milliseconds(90))
      try checkFocus()
      if let written = Self.content(editor), written == text || written == text + "\n" { return }
    }
    throw SandError(
      "I tried inserting the draft, but couldn’t verify the result. Check the document before retrying."
    )
  }
}
