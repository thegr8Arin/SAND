import AppKit

extension DesktopTask {
  enum Result {
    case review(Intent)
    case finished(String)
  }

  func enterScope(_ intent: Intent, app: NSRunningApplication) {
    self.app = app
    scopeWindow = nil
    requestedHost = intent.url?.host
    snapshot = nil
    typed = nil
    searchElement = nil
    submitted = false
    openedTitle = false
    playbackVerified = false
    playbackRequested = false
    pressed = []
    pauseWasVisible = false
    lastApplied = nil
    lastSearchPage = nil
    resultPage = nil
    hoveredCard = nil
    priorPlayButtons = []
  }

  func navigate(pet: PetPanel, animated: Bool, progress: @escaping (String) -> Void) async throws
    -> Result
  {
    try await navigate(
      using: NavigationDriver(
        observe: { try await self.observe() },
        validate: { try $0.validate() },
        propose: { try await self.propose() },
        canSubmit: { self.canSubmit($0) },
        apply: { step in
          switch step {
          case .hover(let id, _):
            try await self.control(id: id, text: nil, pet: pet, animated: animated)
          case .control(let id, _, let value):
            try await self.control(id: id, text: value, pet: pet, animated: animated)
          case .scroll(let direction):
            try await self.scroll(direction, pet: pet, animated: animated)
          default: throw SandError("This step needs your review.")
          }
        },
        status: { message in
          progress(message)
          if message.contains("Waiting") {
            pet.react(.waiting, loop: true)
          } else if message.contains("Checking") || message.contains("Planning") {
            pet.react(.review, loop: true)
          }
        },
        record: { pet.trace.record($0) }))
  }

  private func canSubmit(_ item: VisibleControl) -> Bool {
    guard let snapshot, let searchElement, CFEqual(searchElement, item.element),
      let typed, !typed.isEmpty, item.search, !submitted
    else { return false }
    return Self.value(item) == typed && Self.focused(item, pid: snapshot.pid)
  }

  func control(id: Int, text: String?, pet: PetPanel, animated: Bool) async throws {
    guard let snapshot, snapshot.controls.indices.contains(id), let app, app.isActive else {
      throw NavigationPause("The requested app or control changed.")
    }
    let item = snapshot.controls[id]
    try snapshot.check(item)
    let position = ActionRunner(pet).location(item.box)
    if animated {
      pet.look(at: position)
      let dx = pet.frame.width / 2 + 18
      let left = CGPoint(x: position.x - dx, y: position.y - pet.frame.height * 0.45)
      let right = CGPoint(x: position.x + dx, y: left.y)
      let side = abs(pet.clamp(left).x - position.x) < dx - 9 ? right : left
      try await pet.go(pet.clamp(side), jump: true)
      pet.look(at: position)
    }
    try Task.checkCancellation()
    try snapshot.check(item)
    if next?.action == "hover" {
      guard item.role == "AXImage", snapshot.document != nil else {
        throw NavigationPause("The title card changed.")
      }
      try BrowserInput.hover(item.box, pid: snapshot.pid)
      return
    }
    if next?.action == "submitSearch" {
      guard canSubmit(item)
      else {
        throw NavigationPause(
          "The field SAND filled is no longer focused. Please run the search yourself.")
      }
      try BrowserInput.press(36, pid: snapshot.pid)
      return
    }
    if let text {
      guard item.writable, Self.value(item) == "" else {
        throw NavigationPause("I won’t overwrite an existing field. Clear it to continue.")
      }
      if item.search && snapshot.document != nil {
        try await typeSearch(text, item: item, scan: snapshot, pet: pet)
      } else {
        guard
          AXUIElementSetAttributeValue(
            item.element, kAXValueAttribute as CFString, text as CFString) == .success,
          Self.value(item) == text
        else {
          throw NavigationPause("The app didn’t accept this text. Check the field to continue.")
        }
      }
    } else {
      guard AXUIElementPerformAction(item.element, kAXPressAction as CFString) == .success else {
        throw NavigationPause(
          "The app couldn’t activate that control. Choose it yourself and continue.")
      }
    }
  }

  private static func value(_ item: VisibleControl) -> String? {
    TargetLocator.get(item.element, kAXValueAttribute) as? String
  }
  private static func focused(_ item: VisibleControl, pid: pid_t) -> Bool {
    guard
      let focus = TargetLocator.child(
        AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
    else { return false }
    return CFEqual(focus, item.element)
      && TargetLocator.get(focus, kAXSubroleAttribute) as? String != "AXSecureTextField"
  }

  private func typeSearch(
    _ text: String, item: VisibleControl, scan: ControlSnapshot, pet: PetPanel
  ) async throws {
    let stop = NavigationPause("Search focus or text changed. I stopped before typing further.")
    guard item.search, !text.isEmpty, text.count <= 180,
      text.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw stop }
    if !Self.focused(item, pid: scan.pid) {
      guard
        AXUIElementSetAttributeValue(item.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
          == .success
      else { throw stop }
      try await Task.sleep(for: .milliseconds(125))
    }
    var prefix = ""
    let origin = ActionRunner(pet).location(item.box)
    for char in text {
      try Task.checkCancellation()
      // A live search often updates the query string after each character.
      // Require the same document, host, field and user-visible prefix.
      let ax = AXUIElementCreateApplication(scan.pid)
      guard let window = TargetLocator.child(ax, kAXFocusedWindowAttribute),
        CFEqual(window, scan.window),
        let approved = scan.document,
        let current = try? DocumentTarget.find(in: window, host: approved.host),
        CFEqual(approved.element, current.element), Self.focused(item, pid: scan.pid),
        Self.value(item) == prefix
      else { throw stop }
      pet.look(
        at: CGPoint(x: origin.x - item.box.width / 2 + CGFloat(prefix.count) * 7 + 10, y: origin.y))
      try BrowserInput.press(0, pid: scan.pid, text: String(char))
      prefix.append(char)
      try await Task.sleep(for: .milliseconds(66))
      for _ in 0..<4 where Self.value(item) != prefix {
        try await Task.sleep(for: .milliseconds(35))
      }
    }
    guard Self.value(item) == text else { throw stop }
  }
}
