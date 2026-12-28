import AppKit
import XCTest

@testable import SAND

/// In-memory AX handles for identity comparisons only. No other app is inspected.
@MainActor private final class Pages {
  var time = 0.0
  var since = 0.0
  var age: Double { time - since }
  var actions = [Intent]()
  var messages = [String]()
  var calls = 0
  let handle = AXUIElementCreateApplication(getpid())
  let task: DesktopTask
  var read: () throws -> ControlSnapshot = { throw SandError("Missing page") }
  var plan: () throws -> SuggestedAction = { throw SandError("Unexpected planner request") }
  var check: () throws -> Void = {}
  var before: (Intent) throws -> Void = { _ in }
  var canSubmit = false

  init(_ goal: String) {
    task = DesktopTask(
      goal: goal, profile: Profile(name: "Test", base: "", model: "fixture"), app: nil)
    task.approvedNavigation = true
    task.steps = ["Open site"]
  }

  func page(_ names: [String], _ path: String = "/") -> ControlSnapshot {
    let controls = names.map { name in
      let search = name == "[field]"
      return VisibleControl(
        element: handle, label: search ? "Search" : name,
        role: search ? "AXTextField" : "AXButton", box: .zero, search: search)
    }
    return ControlSnapshot(
      pid: getpid(), window: handle, controls: controls,
      document: DocumentTarget(element: handle, url: URL(string: "https://media.example" + path)!))
  }

  func run() async throws -> DesktopTask.Result {
    defer { read = { throw SandError("End") } }
    return try await task.navigate(
      using: NavigationDriver(
        observe: { try self.read() },
        validate: { _ in try self.check() },
        propose: {
          self.calls += 1
          return try self.plan()
        },
        canSubmit: { _ in self.canSubmit },
        apply: {
          try self.before($0)
          self.actions.append($0)
          self.since = self.time
        },
        record: { self.messages.append($0) },
        now: { self.time },
        sleep: { self.time += Double($0) / 1000 }))
  }
}

final class NavigationLoopTests: XCTestCase {
  private let goal =
    "Open Netflix then open my profile River then go to search and search Bluebird and play it."

  @MainActor func testActiveProfileAndSeriesLinkDoNotNeedReview() async throws {
    for button in ["Next Episode", "Resume", "Play"] {
      let p = Pages(goal)
      func item(_ name: String, _ role: String, _ url: String? = nil) -> VisibleControl {
        VisibleControl(
          element: p.handle, label: name, role: role, box: .zero,
          destination: url.flatMap { URL(string: $0) })
      }
      p.read = {
        let doc = p.page([], "/browse").document
        switch p.actions.count {
        case 0:
          return ControlSnapshot(
            pid: getpid(), window: p.handle,
            controls: [
              item("Search", "AXButton"), item("River", "AXPopUpButton"), item("Play", "AXButton"),
            ], document: doc)
        case 1: return p.page(["[field]"], "/browse")
        case 2: return p.page(["Bluebird", "Bluebird LA"], "/search?q=Bluebird")
        case 3:
          return ControlSnapshot(
            pid: getpid(), window: p.handle,
            controls: [
              item(button, "AXLink", "https://media.example/player/12?trackId=42"),
              item("My List", "AXButton"),
            ], document: p.page([], "/info").document)
        default:
          var playback = p.page(["Pause", "Next Episode"], "/player/12")
          playback.seekPosition = max(0, p.age - 1)
          return playback
        }
      }
      guard case .finished = try await p.run() else {
        return XCTFail("Unexpected review for \(button)")
      }
      XCTAssertEqual(
        p.actions,
        [
          .control(0, "Search", nil), .control(0, "Search", "Bluebird"),
          .control(0, "Bluebird", nil), .control(0, button, nil),
        ])
      XCTAssertEqual(p.calls, 0)
      XCTAssertGreaterThan(p.age, 1)
      XCTAssertTrue(p.task.playbackVerified)
    }
  }

  @MainActor func testNeverSkipAnEpisodeFromThePlayer() async throws {
    let p = Pages("Visit media.example then search Bluebird and play it")
    p.read = {
      if p.actions.isEmpty { return p.page(["[field]"]) }
      if p.actions.count == 1 { return p.page(["Bluebird"], "/results") }
      return p.page(["Next Episode", "Seek Forward"], "/player")
    }
    _ = try await p.run()
    XCTAssertEqual(p.actions.count, 2)
    XCTAssertFalse(p.task.playbackVerified)
  }

  @MainActor func testDelayedPagesAndResultsRunWithoutReviews() async throws {
    let p = Pages(goal)
    p.canSubmit = true
    var moved = false
    p.before = { step in
      if !moved && step.title.contains("River") {
        moved = true
        throw NavigationPause("Layout just changed", .stale)
      }
    }
    p.read = {
      switch p.actions.count {
      case 0:
        if p.time < 6 { throw NavigationPause("Loading", .loading) }
        return p.page(["Someone else", "River", "Manage Profiles"])
      case 1:
        if p.age < 3 { return p.page([]) }
        return p.page(["Play", "Search"], "/browse")
      case 2:
        return p.page(["Play", "[field]"], "/browse")
      case 3:
        if p.age < 5 { return p.page(["[field]", "Bluebird LA", "Play"], "/search?q=Bluebird") }
        return p.page(["[field]", "Bluebird LA", "Bluebird", "Play"], "/search?q=Bluebird")
      case 4:
        if p.age < 2 { return p.page(["Bluebird", "Play"], "/search?q=Bluebird") }
        return p.page(["Play", "Trailer"], "/details")
      case 5:
        if p.age < 4 { throw NavigationPause("Player loading", .loading) }
        return p.page(["Pause", "Next Episode"], "/player")
      default: throw SandError("Unexpected input")
      }
    }
    guard case .finished = try await p.run() else { return XCTFail("Unexpected Run prompt") }
    XCTAssertEqual(
      p.actions,
      [
        .control(1, "River", nil), .control(1, "Search", nil),
        .control(1, "Search", "Bluebird"), .control(2, "Bluebird", nil), .control(0, "Play", nil),
      ])
    XCTAssertTrue(p.task.playbackVerified)
    XCTAssertTrue(moved)
    XCTAssertEqual(p.calls, 0)
    XCTAssertGreaterThan(p.time, 20)
  }

  @MainActor func testPINStopsAndResumeKeepsProfileAndScope() async throws {
    let p = Pages(goal)
    p.read = {
      if p.actions.isEmpty { return p.page(["River"]) }
      throw NavigationPause("Private field")
    }
    do {
      _ = try await p.run()
      XCTFail("Ignored a private field")
    } catch let stop as NavigationPause { XCTAssertEqual(stop.explanation, "Private field") }
    XCTAssertEqual(p.actions, [.control(0, "River", nil)])
    XCTAssertEqual(p.calls, 0)
    p.read = {
      switch p.actions.count {
      case 1: return p.page(["[field]"])
      case 2: return p.page(["Play Bluebird"], "/results")
      default: return p.page(["Pause video"], "/watch")
      }
    }
    guard case .finished = try await p.run() else { return XCTFail("Unexpected second review") }
    XCTAssertEqual(p.actions.count, 3)
    XCTAssertTrue(p.task.playbackVerified)
  }

  @MainActor func testTraditionalSearchSubmitsOnceAndWaits() async throws {
    let p = Pages("Visit media.example then search for Blue Orchid and watch it")
    p.canSubmit = true
    p.read = {
      switch p.actions.count {
      case 0, 1: return p.page(["[field]"])
      case 2: return p.age < 4 ? p.page(["[field]"]) : p.page(["Play Blue Orchid"], "/result")
      default: return p.page(["Pause playback"], "/player")
      }
    }
    guard case .finished = try await p.run() else { return XCTFail("Unexpected review") }
    XCTAssertEqual(
      p.actions.map(\.title),
      [
        "Enter “Blue Orchid” in Search",
        "Press “Return in the search field”", "Press “Play Blue Orchid”",
      ])
    XCTAssertTrue(p.task.submitted)
    XCTAssertGreaterThan(p.time, 6)
  }

  @MainActor func testAmbiguousTitleAndPreviousPauseCannotProvePlayback() async throws {
    for results in [["Bluebird", "Bluebird"], ["Bluebird LA", "Bluebird Japan"], ["Bluebird", "Pause"]] {
      let p = Pages("Open media.example then search Bluebird and play it")
      p.read = { p.actions.isEmpty ? p.page(["[field]"]) : p.page(results, "/results") }
      guard case .review(.inspect) = try await p.run() else { return XCTFail("Unverified result") }
      XCTAssertFalse(p.task.playbackVerified)
      XCTAssertEqual(p.calls, 0)
      XCTAssertEqual(p.actions.count, results.contains("Pause") ? 2 : 1)
    }
  }

  @MainActor func testPreInputRescanAndBlockedInputAreDifferent() async throws {
    let p = Pages(goal)
    var attempts = 0
    p.read = { p.page(["River"]) }
    p.before = { _ in
      attempts += 1
      throw NavigationPause("Focus changed")
    }
    do {
      _ = try await p.run()
      XCTFail("Ignored focus change")
    } catch let error as NavigationPause { XCTAssertEqual(error.explanation, "Focus changed") }
    XCTAssertEqual(attempts, 1)
    XCTAssertTrue(p.actions.isEmpty)
    let stalled = Pages(goal)
    stalled.read = { throw NavigationPause("Loading", .loading) }
    do {
      _ = try await stalled.run()
      XCTFail("Unbounded page load")
    } catch let error as NavigationPause { XCTAssertTrue(error.explanation.contains("time")) }
    XCTAssertLessThan(stalled.time, 23)
    XCTAssertTrue(stalled.actions.isEmpty)
  }

  @MainActor func testOptionalAIUsesLatestPageAndOnlyInScopeLinks() async throws {
    for host in ["media.example", "outsider.example"] {
      let p = Pages("Visit media.example then find a timetable")
      p.task.allowsSharing = true
      p.read = {
        let page = p.page(["Explore"])
        if !p.actions.isEmpty { return p.page(["Timetable"], "/explore") }
        var item = page.controls[0]
        item = VisibleControl(
          element: item.element, label: item.label, role: "AXLink", box: .zero,
          destination: URL(string: "https://" + host + "/explore"))
        return ControlSnapshot(
          pid: getpid(), window: p.handle, controls: [item], document: page.document)
      }
      p.plan = {
        p.actions.isEmpty
          ? .init(action: "press", id: 0, more: true) : .init(action: "done", value: "Visible")
      }
      defer { p.plan = { throw SandError("End") } }
      let result = try await p.run()
      if host == "media.example" {
        guard case .finished = result else { return XCTFail("Same-site link required a review") }
        XCTAssertEqual(p.actions.count, 1)
        XCTAssertEqual(p.calls, 2)
      } else {
        guard case .review = result else { return XCTFail("Left the site") }
        XCTAssertTrue(p.actions.isEmpty)
      }
    }
  }

  @MainActor func testHoverOnlyCardRequiresNewNearbyPlayAndIgnoresPreview() async throws {
    for near in [false, true] {
      let p = Pages("Visit media.example then search for Blue Orchid and watch it")
      p.read = {
        if p.actions.isEmpty { return p.page(["[field]"]) }
        let result = p.page([], "/results")
        var items = [
          VisibleControl(
            element: p.handle, label: "Blue Orchid", role: "AXImage",
            box: CGRect(x: 100, y: 100, width: 200, height: 120))
        ]
        if p.actions.count == 2 {
          items.append(
            VisibleControl(element: p.handle, label: "Pause", role: "AXButton", box: .zero))
          items.append(
            VisibleControl(
              element: p.handle, label: "Play", role: "AXButton",
              box: CGRect(x: near ? 140 : 790, y: 239, width: 32, height: 32)))
        }
        return ControlSnapshot(
          pid: getpid(), window: p.handle, controls: items, document: result.document)
      }
      do {
        guard case .review(.inspect) = try await p.run() else {
          return XCTFail("Preview claimed as playback")
        }
      } catch let stop as NavigationPause {
        XCTAssertTrue(near && stop.explanation.contains("verify the player"))
      }
      XCTAssertEqual(p.actions[1], .hover(0, "Blue Orchid"))
      XCTAssertEqual(p.actions.count, near ? 3 : 2)
      if near { XCTAssertEqual(p.actions.last, .control(2, "Play", nil)) }
      XCTAssertFalse(p.task.playbackVerified)
    }
  }

  @MainActor func testModelWaitsForChangingMenusWithoutRepeatedApproval() async throws {
    let p = Pages("Visit example.org then check the weekday transit schedule")
    p.task.allowsSharing = true
    p.read = {
      switch p.actions.count {
      case 0: return p.page(["Explore routes", "Main menu"])
      case 1: return p.age < 7 ? p.page(["Loading"]) : p.page(["Map", "View weekday service"])
      default: return p.page(["Route 21", "Route 23"], "/weekday")
      }
    }
    p.plan = {
      switch p.task.snapshot?.controls.first?.label {
      case "Explore routes": return .init(action: "press", id: 0, more: true)
      case "Loading": return .init(action: "wait")
      case "Map": return .init(action: "press", id: 1, more: true)
      case "Route 21": return .init(action: "done", value: "Weekday routes include 21 and 23.")
      default: throw SandError("Unexpected observation")
      }
    }
    defer { p.plan = { throw SandError("End") } }
    guard case .finished = try await p.run() else {
      return XCTFail("Asked again during navigation")
    }
    XCTAssertEqual(
      p.actions, [.control(0, "Explore routes", nil), .control(1, "View weekday service", nil)])
    XCTAssertEqual(p.calls, 4)
    XCTAssertEqual(p.task.steps.count, 3)
  }

  @MainActor func testModelDoesNotGetBlanketButtonApproval() async throws {
    for name in [
      "Change preferences", "Join the group", "Show passwords", "Export all", "Upgrade now",
    ] {
      let p = Pages("Visit example.org then find membership details")
      p.task.allowsSharing = true
      p.read = { p.page([name]) }
      p.plan = { .init(action: "press", id: 0, more: true) }
      do {
        guard case .review = try await p.run() else { return XCTFail("Auto-approved " + name) }
      } catch is NavigationPause {}
      XCTAssertTrue(p.actions.isEmpty, name)
    }
  }

  @MainActor func testStepByStepStillHonoredAndInterruptStops() async throws {
    let p = Pages(goal)
    p.task.approvedNavigation = false
    p.read = { p.page(["River"]) }
    guard case .review(.control(0, "River", nil)) = try await p.run() else {
      return XCTFail("Missing review")
    }
    XCTAssertTrue(p.actions.isEmpty)
    let cancelled = Pages(goal)
    cancelled.read = { throw CancellationError() }
    do {
      _ = try await cancelled.run()
      XCTFail("Ignored cancellation")
    } catch is CancellationError {}
    XCTAssertTrue(cancelled.actions.isEmpty)
  }
}
