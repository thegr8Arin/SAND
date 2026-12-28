import AppKit
import XCTest

@testable import SAND

final class AutomaticTests: XCTestCase {
  func testOnlyExplicitRoutineDestinationsStartAutomatically() throws {
    func starts(_ request: String, mode: String = "auto") throws -> Bool {
      let intent = try XCTUnwrap(TaskPlanner.firstDestination(request) ?? Intent.parse(request))
      return RunPolicy.starts(intent, request: request, mode: mode)
    }
    for request in [
      "Open Netflix", "Visit example.org", "Open Calculator",
      "Open Netflix then use my profile River then search Bluebird and play it",
      "Search for blue flowers", "Visit example.org/help and choose Getting Started",
    ] {
      XCTAssertTrue(try starts(request), request)
      XCTAssertFalse(try starts(request, mode: "ask"))
      XCTAssertFalse(try starts(request, mode: "chat"))
    }
    XCTAssertTrue(try starts("Open Netflix", mode: "allow"))
    XCTAssertFalse(try starts("Open example.org", mode: "allow"))
    for request in [
      "Open Netflix then delete my account", "Run shortcut Publish",
      "Visit example.org/logout", "Open Terminal", "Open example.org?token=secret",
    ] {
      XCTAssertFalse(try starts(request), request)
    }
    XCTAssertFalse(
      RunPolicy.starts(
        .site("Example", "example.org"), request: "How do I open example.org?", mode: "auto"))
  }

  func testExplicitWaitAndShortPlaybackInstructions() throws {
    XCTAssertEqual(
      Intent.parse("Open Netflix then wait for the page to load"),
      .site("Netflix", "www.netflix.com"))
    let title = NavigationGoal("Visit media.example then play Blue Orchid.")
    XCTAssertEqual(title.query, "Blue Orchid")
    let choices = [
      NavigationLabel(id: 0, label: "Play", role: "AXButton", search: false),
      NavigationLabel(id: 1, label: "Search", role: "AXButton", search: false),
    ]
    XCTAssertEqual(title.direct(choices, pressed: [], typed: nil, opened: false)?.id, 1)
    let query = NavigationGoal("Open Netflix then find a timetable")
    XCTAssertNil(
      query.direct(
        [NavigationLabel(id: 0, label: "Timetable", role: "AXLink", search: false)],
        pressed: [], typed: nil, opened: false))
  }

  func testCategoryHints() {
    XCTAssertTrue(ControlSnapshot.isSearchHint("Search for videos"))
    XCTAssertTrue(ControlSnapshot.isSearchHint("Titles, people, genres"))
    XCTAssertFalse(ControlSnapshot.isSearchHint("Display titles"))
    XCTAssertFalse(ControlSnapshot.isSearchHint("Write a message"))
  }

  func testProfileHasPriorityOverSearch() throws {
    for instruction in [
      "open my profile River", "use the River profile", "choose profile River",
      "select River’s profile",
    ] {
      let goal = NavigationGoal(
        "Open the site then \(instruction) then search for Bluebird and play it")
      XCTAssertEqual(goal.profile, "river", instruction)
      let labels = [
        NavigationLabel(id: 0, label: "Search", role: "AXTextField", search: true),
        NavigationLabel(id: 1, label: "River", role: "AXButton", search: false),
      ]
      XCTAssertEqual(goal.direct(labels, pressed: [], typed: nil, opened: false)?.id, 1)
      XCTAssertNil(goal.direct([labels[0]], pressed: [], typed: nil, opened: false))
      XCTAssertEqual(
        goal.direct(labels, pressed: ["river"], typed: nil, opened: false)?.action, "fill")
    }
  }

  func testExplicitSearchDoesNotBecomeAnExternalSearch() {
    let goal = NavigationGoal("Open example.org then search for Blue Orchid and play it")
    let labels = [
      NavigationLabel(id: 0, label: "Blue Orchid 2", role: "AXLink", search: false),
      NavigationLabel(id: 1, label: "More info about Blue Orchid", role: "AXButton", search: false),
    ]
    XCTAssertEqual(goal.direct(labels, pressed: [], typed: "Blue Orchid", opened: false)?.id, 1)
    XCTAssertNil(goal.direct(labels, pressed: [], typed: "Blue Orchid", opened: true))
    XCTAssertNil(goal.direct([labels[0]], pressed: [], typed: "Blue Orchid", opened: false))
  }
}
