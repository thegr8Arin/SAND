import AppKit
import Combine

@MainActor final class Assistant: ObservableObject {
  let pet = PetPanel()
  let hotKeys = HotKeys()
  var origin: NSRunningApplication?
  @Published var agent: DesktopTask?
  @Published var sharing: String?
  @Published var targetName: String?
  @Published var navigateAutomatically = true
  @Published var progress = ""
  @Published var paused = false

  private var mode: String {
    return defaults.string(forKey: "mode") ?? "auto"
  }
  enum Start { case reviewed, automatic, resume }

  func resumeTask() {
    guard let agent, !working, paused else { return }
    notice = nil
    paused = false
    agent.next = SuggestedAction(action: "inspect", more: true)
    do {
      try offer(.inspect, session: agent)
      // Restore this task's original grants. Resume never grants new access.
      if AXIsProcessTrusted() { execute(.inspect, start: .resume) }
    } catch {
      paused = true
      notice = error.localizedDescription
    }
  }

  private func presentAgent(_ text: String, request: String, profile: Profile) throws {
    let action = try SuggestedAction.parse(text)
    if ["done", "pause"].contains(action.action) {
      say(action.valueText)
      pet.react(.idle)
      return
    }
    let session = DesktopTask(goal: request, profile: profile, app: origin)
    let step = try action.resolve(in: nil)
    session.draft = DocumentDraft(request: request, destination: step)
    guard action.action != "compose" || session.draft != nil else {
      throw SandError(
        "Name an app and ask for a new note or document so I can write without replacing anything.")
    }
    var first = action
    if case .app = step, Intent.parse(request) == nil { first.more = true }
    if step.url != nil && TaskPlanner.firstDestination(request) != nil { first.more = true }
    session.next = first
    try offer(step, session: session)
  }
  private func offer(_ intent: Intent, session: DesktopTask) throws {
    let inspect = intent == .inspect
    if intent.requiresWindow || session.snapshot != nil {
      guard session.canObserve else { throw SandError("I can’t share controls from this app.") }
    }
    let more =
      inspect || session.next?.more == true || (session.snapshot != nil && intent.requiresWindow)
    let name: String
    switch intent {
    case .app(let display, _): name = display
    case .control, .inspect, .scroll, .hover: name = session.app?.localizedName ?? "this app"
    default: name = intent.url?.host ?? "the browser"
    }
    targetName = name
    agent = session
    sharing =
      more
      ? "SAND can share control labels from "
        + (intent.requiresWindow ? session.titleForScope : name) + " with "
        + session.profile.name + " to plan this task. No screenshots or field values." : nil
    if let draft = session.draft {
      sharing =
        "Create a new document in " + draft.appName
        + " and write the draft. Only your request goes to " + session.profile.name + "."
    }
    choice = intent
    pet.react(.waiting, loop: true)
  }
  let gmail = Gmail()
  @Published var letter: Letter?
  @Published var notice: String?
  @Published var sendingMail = false
  var openGmail: () -> Void = {}
  @Published var lines = [Line]()
  @Published var text = ""
  @Published var waitingFor = "Thinking…"
  @Published var working = false
  @Published var performing = false
  @Published var choice: Intent?
  @Published var fallback = false
  @Published var retry: String?
  @Published var profiles = Profile.saved
  var current: Profile {
    let key = UserDefaults.standard.string(forKey: "selectedProfile")
    return profiles.first { $0.id.uuidString == key } ?? profiles[0]
  }
  var showGuide: () -> Void = {}
  var openSettings: () -> Void = {}
  var showChat: () -> Void = {}
  var dismissChat: () -> Void = {}
  private var job: Task<Void, Never>?
  private var monitor: Any?
  private let defaults = UserDefaults.standard

  func store(_ list: [Profile], selected: UUID) throws {
    let data = try JSONEncoder().encode(list)
    defaults.set(data, forKey: "profiles")
    defaults.set(selected.uuidString, forKey: "selectedProfile")
    profiles = list
    clear()
  }
  func clear() {
    cancel()
    lines.removeAll()
    notice = nil
    letter = nil
    agent = nil
    paused = false
    sharing = nil
    choice = nil
    retry = nil
    text = ""
  }
  private func say(_ message: String) {
    lines.append(Line(role: "assistant", text: message, context: false))
  }
  func submit(_ value: String) {
    let request = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !working, !request.isEmpty, request.count <= 8000 else { return }
    text = ""
    choice = nil
    retry = nil
    fallback = false
    notice = nil
    agent = nil
    sharing = nil
    targetName = nil
    paused = false
    navigateAutomatically = true
    let actionsEnabled = mode != "chat"
    if actionsEnabled, let draft = Letter.parse(request) {
      letter = draft
      pet.react(.review)
      return
    }
    let candidate = Intent.parse(request)
    lines.append(Line(role: "user", text: request, context: candidate == nil))
    if actionsEnabled, let first = TaskPlanner.firstDestination(request),
      candidate == nil
        || candidate?.steps.contains(where: {
          if case .search = $0 { return true }
          return false
        }) == true
    {
      let session = DesktopTask(goal: request, profile: current, app: origin)
      session.next = SuggestedAction(action: "open", value: first.title, more: true)
      session.draft = DocumentDraft(request: request, destination: first)
      lines[lines.count - 1].context = false
      do {
        try offer(first, session: session)
        if AXIsProcessTrusted(),
          session.draft != nil || RunPolicy.starts(first, request: request, mode: mode),
          mode == "auto"
        {
          execute(first, start: .automatic)
        }
      } catch { say(error.localizedDescription) }
      return
    }
    if let intent = candidate {
      if mode == "chat" {
        say("Desktop actions are off. Change the action mode in Settings to run this.")
      } else if case .scroll = intent {
        let session = DesktopTask(goal: request, profile: current, app: origin)
        guard session.canObserve, let app = origin, !app.isTerminated else {
          say("Bring an app you want me to scroll to the front, then click SAND.")
          return
        }
        agent = session
        targetName = app.localizedName
        if AXIsProcessTrusted(), RunPolicy.starts(intent, request: request, mode: mode) {
          execute(intent, start: .automatic)
        } else {
          choice = intent
          pet.react(.waiting, loop: true)
        }
      } else if RunPolicy.starts(intent, request: request, mode: mode) {
        execute(intent, start: .automatic)
      } else {
        choice = intent
        pet.react(.waiting, loop: true)
      }
      return
    }
    if actionsEnabled && TaskPlanner.wantsPlan(request) {
      lines[lines.count - 1].context = false
      plan(request)
      return
    }
    let transcript = lines
    let profile = current
    let playful = defaults.bool(forKey: "playful")
    working = true
    pet.react(.review, loop: true)
    let line = Line(role: "assistant", text: "")
    lines.append(line)
    job = Task {
      do {
        waitingFor = "Checking Keychain…"
        let key = try await KeyStore.key(profile)
        waitingFor = "Waiting for " + profile.name + "…"
        let prompt =
          actionsEnabled && TaskPlanner.canSuggest(request)
          ? (playful
            ? "You are SAND, a witty desktop pet. " : "You are SAND, a concise Mac assistant. ")
            + "For ordinary questions answer normally in clear friendly prose, never output action JSON for a question. For an explicit request to take action on this Mac use the following protocol. "
            + SuggestedAction.instructions : nil
        var raw = ""
        try await Provider.ask(
          profile, key: key, lines: transcript, playful: playful, instruction: prompt
        ) { content in
          guard !Task.isCancelled, self.lines.last?.id == line.id else { return }
          self.waitingFor = "Answering…"
          raw = content
          if !actionsEnabled
            || !content.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{")
          {
            self.lines[self.lines.count - 1].text = content
          }
        }
        try Task.checkCancellation()
        if actionsEnabled, TaskPlanner.canSuggest(request), (try? SuggestedAction.parse(raw)) != nil
        {
          lines.removeLast()
          lines[lines.count - 1].context = false
          try presentAgent(raw, request: request, profile: profile)
        } else {
          lines[lines.count - 1].text = raw
          pet.react(.wave)
        }
      } catch {
        guard !Task.isCancelled else { return }
        if lines.last?.text.isEmpty == true {
          lines.removeLast()
        } else if !lines.isEmpty {
          lines[lines.count - 1].context = false
        }
        if let i = lines.lastIndex(where: { $0.role == "user" }) { lines[i].context = false }
        say(error.localizedDescription)
        retry = request
        pet.react(.failed)
      }
      working = false
      job = nil
    }
  }
  private func plan(_ request: String) {
    working = true
    pet.react(.review, loop: true)
    let profile = current
    job = Task {
      do {
        var response = ""
        waitingFor = "Checking Keychain…"
        let key = try await KeyStore.key(profile)
        waitingFor = "Planning with " + profile.name + "…"
        try await Provider.ask(
          profile, key: key, lines: [Line(role: "user", text: request)],
          playful: false, instruction: SuggestedAction.instructions
        ) { response = $0 }
        try Task.checkCancellation()
        try presentAgent(response, request: request, profile: profile)
      } catch {
        guard !Task.isCancelled else { return }
        say(error.localizedDescription)
        retry = request
        pet.react(.failed)
      }
      working = false
      job = nil
    }
  }
  func decline() {
    choice = nil
    fallback = false
    agent = nil
    sharing = nil
    paused = false
    notice = nil
    say("Cancelled.")
    pet.react(.idle)
  }
  func execute(_ intent: Intent, direct: Bool = false, start: Start = .reviewed) {
    guard !working, defaults.string(forKey: "mode") != "chat" else { return }
    if intent.requiresWindow || sharing != nil {
      guard AXIsProcessTrusted() else { return }
    }
    if let agent, sharing != nil {
      switch start {
      case .automatic:
        agent.approvedNavigation = true
        agent.allowsSharing =
          defaults.string(forKey: "navigationProvider") == agent.profile.controlSharingID
      case .reviewed:
        agent.approvedNavigation = navigateAutomatically
        agent.allowsSharing = true
      case .resume: break
      }
    }
    notice = nil
    dismissChat()
    if !pet.isVisible { pet.reveal() }
    pet.busy = true
    pet.trace.begin()
    let home = pet.feet
    working = true
    performing = true
    progress = "Starting"
    choice = nil
    fallback = false
    let animated = !direct && defaults.bool(forKey: "animated") && AXIsProcessTrusted()
    if !intent.requiresShortcutApproval {
      monitor = NSEvent.addGlobalMonitorForEvents(matching: [
        .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
      ]) { [weak self] event in
        if !BrowserInput.ours(event) { self?.cancel() }
      }
    }
    job = Task {
      var failed = false
      do {
        let session = agent
        if (intent.requiresWindow || sharing != nil) && monitor == nil {
          throw SandError("Couldn’t monitor Stop. I didn’t start the task.")
        }
        var mayContinue = true
        let runner = ActionRunner(pet)
        runner.automaticallyOpen = start == .automatic || session?.approvedNavigation == true
        runner.continuingInPage = session != nil && sharing != nil
        runner.status = { self.progress = $0 }
        var draftText: String?
        if let draft = session?.draft, let profile = session?.profile {
          progress = "Writing with " + profile.name
          pet.react(.review, loop: true)
          let key = try await KeyStore.key(profile)
          draftText = try await draft.compose(profile: profile, key: key)
          try Task.checkCancellation()
        }
        switch intent {
        case .scroll(let direction):
          guard let session else { throw SandError("The request expired.") }
          try await session.scroll(direction, pet: pet, animated: animated)
          say("Requested a scroll " + direction.rawValue + ".")
        case .inspect:
          guard let session else { throw SandError("No current app.") }
          try await session.activate()
        case .hover(let index, _):
          guard let session else { throw SandError("Expired card.") }
          try await session.activate()
          try await session.control(id: index, text: nil, pet: pet, animated: animated)
          if let scan = session.snapshot { session.applied(intent, on: scan) }
        case .control(let index, _, let text):
          guard let session else { throw SandError("Expired action.") }
          try await session.activate()
          try await session.control(id: index, text: text, pet: pet, animated: animated)
          if let scan = session.snapshot { session.applied(intent, on: scan) }
          say("Performed the approved step.")
        default:
          let result = try await runner.run(intent, animated: animated && monitor != nil)
          try Task.checkCancellation()
          switch result {
          case .done(let message):
            if session == nil || sharing == nil { say(message) }
          case .offerDirect(let reason):
            say(reason)
            choice = intent
            fallback = true
            mayContinue = false
          }
          if let session, let app = runner.appURL(intent),
            let id = Bundle(url: app)?.bundleIdentifier,
            let active = NSWorkspace.shared.frontmostApplication, active.bundleIdentifier == id
          {
            session.enterScope(intent, app: active)
            session.scopeWindow = runner.openedWindow
          } else if session != nil && sharing != nil && mayContinue {
            throw SandError("Couldn’t confirm the new app. No labels were shared.")
          }
        }
        if mayContinue, let draft = session?.draft, let draftText, let app = session?.app {
          progress = "Writing in " + draft.appName
          do {
            try await draft.insert(draftText, in: app, pet: pet, animated: animated)
          } catch {
            try Task.checkCancellation()
            throw SandError(error.localizedDescription + "\n\n" + draftText)
          }
          try Task.checkCancellation()
          let result = "I wrote and verified the new document in " + draft.appName + "."
          say(result)
          agent = nil
          sharing = nil
        } else if mayContinue, let session, sharing != nil {
          if intent != .inspect { session.steps.append(intent.title) }
          let result = try await session.navigate(pet: pet, animated: animated) {
            self.progress = $0
          }
          try Task.checkCancellation()
          switch result {
          case .finished(let text):
            say(text)
            if !session.playbackVerified { notice = text }
            agent = nil
            sharing = nil
          case .review(let action):
            try offer(action, session: session)
          }
        } else if mayContinue {
          agent = nil
          sharing = nil
        }
      } catch {
        guard !Task.isCancelled else { return }
        if error is NavigationPause, let session = agent, session.steps.count < 14 {
          paused = true
          choice = nil
          sharing = nil
          pet.trace.record("Paused for input")
        } else {
          agent = nil
          sharing = nil
        }
        failed = true
        notice = error.localizedDescription
        say(error.localizedDescription)
      }
      if !failed && hypot(pet.feet.x - home.x, pet.feet.y - home.y) > 8 {
        // The action has already finished. The return trip never generates input.
        if let monitor {
          NSEvent.removeMonitor(monitor)
          self.monitor = nil
        }
        pet.react(.wave)
        try? await Task.sleep(for: .milliseconds(520))
        guard !Task.isCancelled else { return }
        try? await pet.go(home, jump: abs(home.y - pet.feet.y) > pet.frame.height * 0.7)
        guard !Task.isCancelled else { return }
      }
      pet.trace.finish(
        failed ? "Stopped on error" : fallback ? "Offered direct link" : "Finished step")
      pet.resize(at: home)
      finish()
      pet.react(failed ? .failed : (choice == nil ? .wave : .waiting))
      if failed || choice != nil || notice != nil { showChat() }
    }
  }
  private func finish() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    pet.busy = false
    performing = false
    progress = ""
    working = false
    job = nil
  }
  func cancel() {
    guard working else { return }
    pet.trace.finish("Cancelled")
    job?.cancel()
    if lines.last?.text == "" { lines.removeLast() }
    if !performing, let i = lines.lastIndex(where: { $0.role == "user" }) {
      for index in i..<lines.count { lines[index].context = false }
    }
    agent = nil
    paused = false
    sharing = nil
    choice = nil
    say("Stopped. No more input will be sent.")
    finish()
    pet.resize()
    pet.react(.idle)
  }
}
