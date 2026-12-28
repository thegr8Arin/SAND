import AppKit
import XCTest

@testable import SAND

final class NavigationTests: XCTestCase {
  let request =
    "Open Netflix then open my profile River then go to search and search Bluebird and play it."
  private func buttons(_ names: [String]) -> [NavigationLabel] {
    names.enumerated().map {
      .init(id: $0.offset, label: $0.element, role: "AXButton", search: false)
    }
  }
  func testGoalIsNotReducedToOpeningASite() throws {
    XCTAssertNil(Intent.parse(request))
    XCTAssertEqual(TaskPlanner.firstDestination(request)?.url?.host, "www.netflix.com")
    XCTAssertEqual(
      TaskPlanner.firstDestination("Visit example.org/get-started and choose Guides")?.url?.path,
      "/get-started")
    XCTAssertNil(TaskPlanner.firstDestination("What if I open Netflix and choose River?"))
    XCTAssertNil(TaskPlanner.firstDestination("Don't open Netflix then choose a profile"))
    XCTAssertNil(TaskPlanner.firstDestination("Search for tips and open a different tab"))
  }
  func testNamedControlsFollowTheCurrentScreen() {
    let hints = NavigationGoal(request)
    XCTAssertEqual(hints.query, "Bluebird")
    XCTAssertTrue(hints.wantsPlayback)
    func choose(
      _ names: [String], pressed: Set<String> = [], typed: String? = nil, opened: Bool = false
    ) -> Int? {
      hints.direct(buttons(names), pressed: pressed, typed: typed, opened: opened)?.id
    }
    XCTAssertEqual(choose(["Other", "River", "Manage Profiles"]), 1)
    XCTAssertEqual(choose(["Play", "Search", "River"]), 2)
    XCTAssertEqual(choose(["Play", "Search", "River"], pressed: ["river"]), 1)
    let field = NavigationLabel(id: 7, label: "Search", role: "AXTextField", search: true)
    XCTAssertEqual(
      hints.direct([field], pressed: ["river", "search"], typed: nil, opened: false),
      SuggestedAction(action: "fill", value: "Bluebird", id: 7, more: true))
    XCTAssertNil(choose(["Bluebird LA", "Bluebird Japan", "Play"], typed: "Bluebird"))
    XCTAssertNil(choose(["Bluebird", "Bluebird"], typed: "Bluebird"))
    XCTAssertEqual(choose(["Bluebird LA", "Bluebird", "Play"], typed: "Bluebird"), 1)
    XCTAssertEqual(choose(["Watch trailer", "Play"], typed: "Bluebird", opened: true), 1)
    XCTAssertNil(choose(["Other", "River", "River"]))
    XCTAssertNil(choose(["Play"], typed: "Bluebird"))
    XCTAssertNil(choose(["Search"], pressed: ["search"]))
  }
  func testNewWebsiteWithOtherContent() {
    let hints = NavigationGoal(
      "Visit mycinema.example then choose Cedar and search for Blue Orchid and watch it.")
    XCTAssertEqual(hints.query, "Blue Orchid")
    XCTAssertEqual(
      hints.direct(buttons(["Search", "Cedar"]), pressed: [], typed: nil, opened: false)?.id, 1)
    XCTAssertEqual(
      hints.direct(
        buttons(["Blue Orchid 2", "Play Blue Orchid"]), pressed: [], typed: "Blue Orchid",
        opened: false)?.id, 1)
    XCTAssertNil(
      hints.direct(
        buttons(["Play Blue Orchid 2"]), pressed: [], typed: "Blue Orchid", opened: false))
    XCTAssertNil(hints.direct(buttons(["Cedar"]), pressed: ["cedar"], typed: nil, opened: false))
  }
  func testNoUnrequestedFillOrSensitivePress() {
    let hints = NavigationGoal("Open example.org then search for rabbits and play it")
    let field = NavigationLabel(id: 2, label: "Search", role: "AXTextField", search: true)
    XCTAssertFalse(
      hints.accepts(
        field, action: .init(action: "fill", value: "other text", id: 2), typed: nil, opened: false)
    )
    XCTAssertFalse(
      hints.accepts(field, action: .init(action: "submitSearch", id: 2), typed: nil, opened: false))
    for label in [
      "PIN", "Grant access", "Subscribe", "Buy now", "Start membership", "Password", "Transfer",
      "Submit", "Sign out", "Sign in", "Pay now", "Allow", "Delete", "One time code",
    ] {
      XCTAssertTrue(!SuggestedAction.safe(label) || ControlSnapshot.isPrivate(label), label)
    }
    for entry in [
      "Verification code", "Profile PIN", "Your password", "Credit card", "Security code",
      "Passcode",
    ] { XCTAssertTrue(ControlSnapshot.isPrivate(entry)) }
  }
  func testModelResponseAndDuplicateLabels() throws {
    let e = AXUIElementCreateApplication(getpid())
    func item(_ name: String) -> VisibleControl {
      VisibleControl(element: e, label: name, role: "AXButton", box: .zero)
    }
    let scan = ControlSnapshot(
      pid: getpid(), window: e,
      controls: [item("Start"), item("start"), item("Other"), item("Delete")])
    XCTAssertFalse(scan.summary.contains("Delete"))
    let answer = try SuggestedAction.parse(#"{"action":"press","id":2,"more":true}"#)
    XCTAssertEqual(try answer.resolve(in: scan), .control(2, "Other", nil))
    XCTAssertThrowsError(try SuggestedAction(action: "press", id: 1).resolve(in: scan))
    XCTAssertThrowsError(try SuggestedAction(action: "press", id: 3).resolve(in: scan))
    XCTAssertThrowsError(try SuggestedAction(action: "press", id: 4).resolve(in: scan))
    XCTAssertThrowsError(try SuggestedAction.parse("I played it"))
  }
  func testDockFileAndTitleEvidence() throws {
    let safari = URL(fileURLWithPath: "/Applications/Safari.app")
    guard let target = DockIdentity(safari) else {
      throw XCTSkip("Safari is unavailable on this machine.")
    }
    let subrole = "AXApplicationDockItem"
    for url in [safari, safari.resolvingSymlinksInPath()] {
      XCTAssertEqual(target.match(url, title: nil, subrole: subrole), .file)
      XCTAssertEqual(target.match(url.absoluteString, title: nil, subrole: subrole), .file)
      XCTAssertEqual(target.match(url.path, title: nil, subrole: subrole), .file)
    }
    XCTAssertEqual(target.match(nil, title: "Safari", subrole: subrole), .title)
    XCTAssertNil(target.match(nil, title: "Safari", subrole: "AXWindowDockItem"))
    XCTAssertNil(target.match("https://example.org", title: "Safari", subrole: subrole))
    XCTAssertNil(target.match("/Applications/Fake.app", title: "Safari", subrole: subrole))
    XCTAssertNil(DockIdentity.unique([.title, .title]))
    XCTAssertEqual(DockIdentity.unique([.title, .file, .bundle]), 1)
    XCTAssertNil(DockIdentity.unique([.file, .file]))
  }
}
