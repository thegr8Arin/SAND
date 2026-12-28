import AppKit
import XCTest

@testable import SAND

/// Exercise the real HTTP client, full streamed tool response parser and current
/// control resolution. The loopback model sees synthetic control labels only.
final class ModelNavigationTests: XCTestCase {
  @MainActor func testUnexpectedControlsWithLoopbackModel() async throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
    guard
      let value = try? String(
        contentsOf: root.appending(path: ".build/fixture-port"), encoding: .utf8),
      let port = Int(value)
    else { throw XCTSkip("Run python3 scripts/test-provider.py") }
    let profile = Profile(name: "Test", base: "http://127.0.0.1:\(port)/v1", model: "navigation")
    let el = AXUIElementCreateApplication(getpid())
    let goal = "Find the transit timetable for the cedar walk"
    let pages = [
      ["Weather", "Visit", "Delete"], ["Accessibility", "Trail maps", "Local routes"],
      ["Cedar walk", "Riverside", "Garden"],
    ]
    let expected = ["Visit", "Local routes", "Cedar walk"]
    var completed = [String]()
    var last: ControlSnapshot?
    for (index, page) in pages.enumerated() {
      let controls = page.map {
        VisibleControl(element: el, label: $0, role: "AXButton", box: .zero)
      }
      let snapshot = ControlSnapshot(pid: getpid(), window: el, controls: controls)
      let body = [
        "goal": goal, "completed": completed.joined(separator: " → "), "controls": snapshot.summary,
      ]
      let prompt = String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
      var output = ""
      var chunks = 0
      try await Provider.ask(
        profile, key: "", lines: [Line(role: "user", text: prompt)], playful: false,
        instruction: SuggestedAction.instructions
      ) {
        output = $0
        chunks += 1
      }
      XCTAssertGreaterThan(chunks, 1)
      let action = try SuggestedAction.parse(output)
      let step = try action.resolve(in: snapshot)
      XCTAssertEqual(step, .control(page.firstIndex(of: expected[index])!, expected[index], nil))
      if index == 0 {
        XCTAssertFalse(
          NavigationGoal(goal).accepts(
            snapshot.labels[1], action: action, typed: nil, opened: false))
      }
      completed.append(step.title)
      last = snapshot
    }
    XCTAssertThrowsError(try SuggestedAction(action: "press", id: 12).resolve(in: last))
    XCTAssertThrowsError(
      try SuggestedAction.parse(#"{"action":"shell","value":"run arbitrary code"}"#))
  }
}
