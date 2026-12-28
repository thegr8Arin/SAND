import AppKit

/// Production uses the foreground app. Tests supply changing observations and
/// advance a virtual clock without opening a browser or synthesizing any input.
@MainActor struct NavigationDriver {
  let observe: () async throws -> ControlSnapshot
  let validate: (ControlSnapshot) throws -> Void
  let propose: () async throws -> SuggestedAction
  let canSubmit: (VisibleControl) -> Bool
  let apply: (Intent) async throws -> Void
  var status: (String) -> Void = { _ in }
  var record: (String) -> Void = { _ in }
  var now: () -> TimeInterval = { CACurrentMediaTime() }
  var sleep: (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) }
}

extension ControlSnapshot {
  fileprivate var fingerprint: String { (document?.url.absoluteString ?? "") + "\n" + summary }
  fileprivate var hasPause: Bool {
    labels.contains {
      $0.canPress
        && ["pause", "pause playback", "pause video", "pause movie"].contains($0.normalized)
    }
  }
}

extension DesktopTask {
  /// Used for both a manually approved step and a step taken in Automatic mode.
  /// Commit only after the input was accepted. Never retry an uncertain write.
  func applied(_ step: Intent, on scan: ControlSnapshot) {
    lastApplied = scan.fingerprint + "#" + step.title
    if case .hover(let id, _) = step {
      hoveredCard = scan.controls[id].box
      rememberResultPage(scan)
      return
    }
    guard case .control(let id, _, let input) = step, scan.controls.indices.contains(id) else {
      return
    }
    let item = scan.controls[id]
    if next?.action == "submitSearch" {
      submitted = true
    } else if let input, item.search {
      typed = input
      lastSearchPage = scan.document?.url
      searchElement = item.element
      submitted = false
    } else if input == nil {
      let name = NavigationGoal.words(item.label)
      pressed.insert(name)
      if item.role == "AXMenuItem" && scan.document == nil { scopeWindow = nil }
      if let profile = navigation.profile, navigation.isProfile(name) { pressed.insert(profile) }
      if navigation.wantsPlayback
        && (navigation.episodeLink(scan.labels[id]) || navigation.isPlay(name)
          || (navigation.isResult(name) && (name.hasPrefix("play ") || name.hasPrefix("resume "))))
      {
        playbackRequested = true
      }
      if navigation.wantsPlayback
        && ((typed != nil && navigation.isResult(name))
          || navigation.isPlay(name))
      {
        if !openedTitle { rememberResultPage(scan) }
        hoveredCard = nil
        openedTitle = true
        pauseWasVisible = scan.hasPause
      }
    }
  }

  private func rememberResultPage(_ scan: ControlSnapshot) {
    resultPage = scan.document?.url
    priorPlayButtons = scan.controls.filter {
      navigation.isPlay(NavigationGoal.words($0.label))
    }.map(\.element)
  }

  private func relevantPlay(_ control: VisibleControl, on scan: ControlSnapshot) -> Bool {
    guard navigation.isPlay(NavigationGoal.words(control.label)) else { return true }
    if scan.document?.url == resultPage,
      priorPlayButtons.contains(where: { CFEqual($0, control.element) })
    {
      return false
    }
    if let card = hoveredCard {
      let expanded = card.insetBy(dx: -card.width * 0.25, dy: -card.height * 0.7)
      return scan.document?.url == resultPage
        && expanded.contains(CGPoint(x: control.box.midX, y: control.box.midY))
    }
    return true
  }

  private func automaticStep(_ step: Intent, decision: SuggestedAction, scan: ControlSnapshot)
    -> Bool
  {
    guard approvedNavigation else { return false }
    if case .hover = step { return true }
    if case .scroll = step { return steps.suffix(2).filter { $0 == step.title }.count < 2 }
    guard case .control(let id, _, _) = step else { return false }
    let item = scan.controls[id]
    let label = scan.labels[id]
    if item.role == "AXMenuItem" {
      let command = NavigationGoal.words(item.label.components(separatedBy: " → ").last ?? "")
      return allowsSharing && decision.action == "press" && !pressed.contains(label.normalized)
        && command.range(
          of: #"^(show |view |zoom |find |go to |next |previous )"#, options: .regularExpression)
          != nil
        && navigation.terms.contains(" " + command + " ")
    }
    guard relevantPlay(item, on: scan) else { return false }
    if navigation.episodeLink(label) {
      guard openedTitle, !playbackRequested, item.destination != nil,
        !scan.hasPause
          && !scan.labels.contains(where: {
            ["seek back", "seek forward", "full screen"].contains($0.normalized)
          })
      else { return false }
    }
    if let url = item.destination {
      guard let doc = scan.document, Intent.matches(url.absoluteString, domain: doc.host),
        SuggestedAction.safe(NavigationGoal.words(url.path)),
        SuggestedAction.safe(NavigationGoal.words(url.query?.removingPercentEncoding ?? ""))
      else { return false }
    }
    if decision.action == "press", pressed.contains(label.normalized) { return false }
    if let profile = navigation.profile, !pressed.contains(profile) {
      guard
        navigation.isProfile(label.normalized)
          || NavigationGoal.profileMenus.contains(label.normalized)
      else { return false }
    }
    if navigation.accepts(
      label, action: decision, typed: typed, opened: openedTitle || hoveredCard != nil)
    {
      return true
    }
    // A media title or profile must still match the user's own words.
    guard allowsSharing && decision.action == "press" && !navigation.wantsPlayback,
      label.isNavigation
    else { return false }
    return label.role != "AXLink" || item.destination != nil
  }

  private func localDecision(_ scan: ControlSnapshot) -> SuggestedAction? {
    let labels = scan.labels.filter { relevantPlay(scan.controls[$0.id], on: scan) }
    if let direct = navigation.direct(
      labels, pressed: pressed, typed: typed,
      opened: openedTitle || hoveredCard != nil)
    {
      return direct
    }
    guard let typed, navigation.wantsPlayback, !openedTitle, hoveredCard == nil,
      !labels.contains(where: { $0.canPress && navigation.isResult($0.normalized) })
    else { return nil }
    let cards = labels.filter {
      $0.role == "AXImage" && $0.normalized == NavigationGoal.words(typed)
    }
    guard cards.count == 1, let card = cards.first else { return nil }
    return SuggestedAction(action: "hover", id: card.id, more: true)
  }

  func navigate(using driver: NavigationDriver) async throws -> Result {
    let taskEnd = driver.now() + 150
    var transition = driver.now()
    var stableSince = transition
    var fingerprint: String?
    var unchangedSinceWait: String?
    var plans = 0
    var timeline: (url: URL?, value: Double)?
    var lastStatus = ""
    var obstacle = "No matching controls became available."
    func report(_ status: String) {
      let value = "Step \(steps.count + 1) · " + status
      if lastStatus != value {
        lastStatus = value
        driver.status(value)
      }
    }
    func waiting() {
      if !lastStatus.contains("Waiting") { driver.record("Waiting for page controls") }
      report("Waiting")
    }
    report("Checking")
    while steps.count < 14 && driver.now() < taskEnd {
      try Task.checkCancellation()
      try await driver.sleep(driver.now() - transition < 3 ? 240 : 480)
      try Task.checkCancellation()
      if driver.now() >= min(taskEnd, transition + 22) {
        throw NavigationPause(
          "I ran out of time verifying step \(steps.count + 1) in \(titleForScope). \(obstacle) Check the window and resume."
        )
      }
      do {
        let scan = try await driver.observe()
        try Task.checkCancellation()
        snapshot = scan
        let now = driver.now()
        let key = scan.fingerprint
        if key != fingerprint {
          stableSince = now
          fingerprint = key
          unchangedSinceWait = nil
        }
        if navigation.wantsPlayback && openedTitle && scan.hasPause && !pauseWasVisible {
          try driver.validate(scan)
          if let seconds = scan.seekPosition {
            defer { timeline = (scan.document?.url, seconds) }
            guard let timeline, timeline.url == scan.document?.url, seconds > timeline.value else {
              waiting()
              continue
            }
            driver.record("Player timeline advanced with Pause visible")
            playbackVerified = true
            return .finished("The player is running and the playhead is moving.")
          }
          driver.record("Observed new Pause control")
          playbackVerified = true
          return .finished("The player now shows Pause. Playback is active.")
        }
        guard !scan.controls.isEmpty else {
          waiting()
          continue
        }
        let elapsed = now - transition
        let stable = now - stableSince
        // Wait for a second observation. Dynamic secondary labels may keep
        // changing, so a fresh target is always validated again before input.
        if stable < 0.18 && elapsed < 2.5 {
          waiting()
          continue
        }
        if let profile = navigation.profile, !pressed.contains(profile), typed == nil,
          scan.document != nil, navigation.hasActiveProfile(scan.labels)
        {
          try driver.validate(scan)
          pressed.insert(profile)
          driver.record("Requested profile is already active")
        }
        if playbackRequested {
          if elapsed >= 14 {
            throw NavigationPause("I selected playback but couldn’t verify the player.")
          }
          // Never advance the player during startup, even if its Next button
          // arrives before the playback state.
          waiting()
          continue
        }
        var decision = feedback.isEmpty ? localDecision(scan) : nil
        if feedback.isEmpty, decision == nil,
          let result = localCompletion(scan, elapsed: elapsed, stable: stable)
        {
          try driver.validate(scan)
          return .finished(result)
        }
        if decision == nil, let typed, typed == navigation.query, !openedTitle && hoveredCard == nil
        {
          // Live search results often arrive seconds after the field changes.
          // Only submit a traditional search when the original field still owns
          // focus and the site has not already navigated or produced a match.
          let fields = scan.controls.indices.filter { scan.controls[$0].search }
          if scan.document != nil && !submitted && elapsed >= 2.5 && stable >= 1.2
            && scan.document?.url == lastSearchPage,
            fields.count == 1, let id = fields.first, driver.canSubmit(scan.controls[id]),
            !scan.labels.contains(where: { navigation.isResult($0.normalized) })
          {
            decision = SuggestedAction(action: "submitSearch", id: id, more: true)
          } else if elapsed < 7 {
            waiting()
            continue
          }
        }
        if decision == nil {
          let expecting =
            navigation.profile != nil || navigation.query != nil
            || !navigation.namedControls.isEmpty
          let grace: Double =
            !allowsSharing && expecting
            ? 12 : (openedTitle || hoveredCard != nil ? 6 : (expecting ? 4 : 1.5))
          if (elapsed < grace && feedback.isEmpty) || (unchangedSinceWait == key && elapsed < 18) {
            waiting()
            continue
          }
          guard allowsSharing else {
            next = SuggestedAction(action: "inspect", more: true)
            return .review(.inspect)
          }
          guard plans < 6 else {
            throw NavigationPause(
              "I couldn’t find a reliable next step. Check the page and resume.")
          }
          report(feedback.isEmpty ? "Planning" : "Trying again")
          plans += 1
          do { decision = try await driver.propose() } catch let pause as NavigationPause {
            throw pause
          } catch {
            try Task.checkCancellation()
            throw NavigationPause("I kept your progress. " + error.localizedDescription)
          }
        }
        try Task.checkCancellation()
        try driver.validate(scan)
        guard driver.now() < taskEnd, let decision else { break }
        switch decision.action {
        case "done":
          if navigation.wantsPlayback && !playbackVerified {
            throw NavigationPause(
              "I couldn’t verify playback. Check the player and resume if needed.")
          }
          return .finished(
            decision.valueText.isEmpty ? "I finished the approved steps." : decision.valueText)
        case "pause":
          throw NavigationPause(
            decision.valueText.isEmpty
              ? "Finish this step yourself, then resume." : decision.valueText)
        case "wait", "inspect":
          unchangedSinceWait = key
          waiting()
          continue
        default: break
        }
        func retryPlan(_ message: String) -> Bool {
          guard allowsSharing, plans < 4 else { return false }
          obstacle = message
          feedback = message + " Inspect the current controls and choose a different action."
          driver.record("Refreshing controls for another approach")
          return true
        }
        guard let step = try? decision.resolve(in: scan) else {
          if retryPlan("Invalid, ambiguous or restricted target.") { continue }
          throw NavigationPause("I can’t identify a unique control. Choose it yourself and resume.")
        }
        if case .app(_, let id) = step, app?.bundleIdentifier == id {
          if retryPlan("The requested app is already open.") { continue }
          throw NavigationPause("The app is open. I couldn’t find the next control.")
        }
        if lastApplied == key + "#" + step.title {
          if retryPlan("The previous action is already complete or had no visible effect.") {
            continue
          }
          throw NavigationPause(
            "The last step had no visible effect. I stopped before repeating it.")
        }
        feedback = ""
        next = decision
        guard automaticStep(step, decision: decision, scan: scan) else { return .review(step) }
        report(
          decision.action == "fill"
            ? "Typing"
            : decision.action == "scroll"
              ? "Scrolling" : decision.action == "hover" ? "Hovering" : "Selecting")
        try Task.checkCancellation()
        try await driver.apply(step)
        applied(step, on: scan)
        try Task.checkCancellation()
        steps.append(step.title)
        driver.record(
          "Completed step \(steps.count) · "
            + (playbackRequested ? "requested playback" : decision.action))
        transition = driver.now()
        fingerprint = nil
        plans = 0
        report("Checking")
      } catch let pause as NavigationPause where pause.reason != .blocked {
        // Only observation and pre-input checks emit these transient errors.
        // Focus loss, private fields and partial input must never land here.
        obstacle = pause.explanation
        fingerprint = nil
        waiting()
      }
    }
    throw SandError(
      "I stopped after \(steps.count) steps in \(titleForScope). I reached the time or step limit before I could verify the goal. \(obstacle)"
    )
  }

  private func localCompletion(_ scan: ControlSnapshot, elapsed: Double, stable: Double) -> String?
  {
    guard !navigation.wantsPlayback, elapsed > 1.2, stable >= 0.45 else { return nil }
    if let typed, typed == navigation.query, submitted || scan.document?.url != lastSearchPage,
      navigation.terms.hasSuffix(" " + NavigationGoal.words(typed) + " ")
    {
      return "I ran the search for “" + typed + "”."
    }
    if let name = navigation.namedControls.last, pressed.contains(name),
      navigation.terms.hasSuffix(" " + name + " ")
    {
      return "I selected “" + name + "”."
    }
    return nil
  }
}
