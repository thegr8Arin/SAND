import AppKit
import XCTest

@testable import SAND

final class SceneTests: XCTestCase {
  let area = CGRect(x: 0, y: 60, width: 1470, height: 864)
  let size = CGSize(width: 130, height: 141)
  let corner = CGPoint(x: 365, y: 310)
  func plan(
    _ rect: CGRect, old: CGRect? = nil, idle: Double = 10, media: Reaction? = nil,
    full: Bool = false
  ) -> ReactionPlan? {
    ReactionPlan.decide(
      .init(window: rect, fullScreen: full, media: media, pid: 6),
      previous: old.map { .init(window: $0, fullScreen: false, media: nil, pid: 6) },
      area: area, feet: corner, size: size, idle: idle, avoid: true, media: true, rest: true)
  }
  func testMovingWindowDodge() throws {
    let rect = CGRect(x: 325, y: 160, width: 620, height: 480)
    let position = try XCTUnwrap(plan(rect, old: rect.offsetBy(dx: 450, dy: 0)))
    XCTAssertTrue(position.jump)
    XCTAssertFalse(rect.contains(position.destination))
    XCTAssertEqual(plan(rect, old: rect.offsetBy(dx: 5, dy: 0))?.pose, .perched)
    XCTAssertNil(plan(rect, old: rect))
  }
  func testDesktopWithoutAccessibleWindow() {
    XCTAssertNil(plan(.zero, idle: 59))
    XCTAssertEqual(plan(.zero, idle: 60)?.pose, .rest)
    XCTAssertEqual(plan(.zero, idle: 60, media: .listening)?.pose, .listening)
    XCTAssertEqual(plan(.zero, idle: 15, media: .watching)?.pose, .watching)
  }
  func testRestingAndWatching() {
    let window = CGRect(x: 120, y: 90, width: 700, height: 516)
    XCTAssertEqual(plan(window, idle: 80)?.pose, .perched)
    XCTAssertEqual(plan(area, idle: 62, full: true)?.pose, .rest)
    XCTAssertEqual(plan(area, idle: 80, media: .watching, full: true)?.pose, .watching)
    XCTAssertEqual(
      Environment.classify(
        "com.apple.Safari", output: ["com.apple.webkit.webcontent"], domain: "www.netflix.com",
        fullscreen: false), .watching)
    XCTAssertNil(
      Environment.classify(
        "com.apple.Safari", output: [], domain: "www.netflix.com", fullscreen: false))
    XCTAssertEqual(
      Environment.classify(
        "com.apple.finder", output: ["com.spotify.client"], domain: "", fullscreen: false),
      .listening)
  }
  func testDockTargets() {
    for icon in [
      CGRect(x: 180, y: 5, width: 48, height: 48), CGRect(x: 1390, y: 5, width: 45, height: 45),
      CGRect(x: 5, y: 550, width: 55, height: 55),
    ] {
      let path = DockPath(
        home: corner, icon: icon, screen: CGRect(x: 0, y: 0, width: 1470, height: 956),
        width: size.width)
      XCTAssertTrue(icon.contains(path.landing))
      XCTAssertFalse(icon.contains(path.approach))
    }
  }
  @MainActor func testPermissionDragPayload() throws {
    let expected = URL(fileURLWithPath: "/Applications/SAND.app", isDirectory: true)
    let file = ApplicationFile(url: expected)
    let view = ApplicationFile.DragView(url: file.url)
    let writer = view.url as NSURL
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    XCTAssertTrue(board.writeObjects([writer]))
    let payload = try XCTUnwrap(board.string(forType: .fileURL))
    XCTAssertEqual(URL(string: payload)?.path, expected.path)
  }
  func testSupportChanges() {
    func support(_ dx: Double, _ dy: Double, _ pid: pid_t = 10) -> Surroundings {
      .init(window: area.offsetBy(dx: dx, dy: dy), fullScreen: false, media: nil, pid: pid)
    }
    let original = support(0, 0)
    XCTAssertFalse(Fall.lostSupport(original, support(2, 3)))
    XCTAssertTrue(Fall.lostSupport(original, support(-5, 0)))
    XCTAssertTrue(Fall.lostSupport(original, support(0, 10)))
    XCTAssertTrue(Fall.lostSupport(original, support(0, 0, 12)))
    XCTAssertTrue(Fall.lostSupport(original, nil))
  }
  func testLandingAndRecovery() {
    let drop = Fall(start: corner, floor: area.minY, drift: -23)
    XCTAssertEqual(drop.position(at: Fall.wobble), corner)
    let midpoint = drop.position(at: Fall.wobble + drop.flight / 2)
    XCTAssertEqual(midpoint.y, corner.y - (corner.y - area.minY) * 0.25, accuracy: 0.001)
    XCTAssertEqual(drop.position(at: drop.impact).y, area.minY, accuracy: 0.001)
    XCTAssertGreaterThan(drop.position(at: drop.impact + 0.19).y, area.minY)
    XCTAssertEqual(drop.position(at: drop.duration), CGPoint(x: corner.x - 23, y: area.minY))
    for i in 0...120 {
      XCTAssertGreaterThanOrEqual(
        drop.position(at: Double(i) / 120 * drop.duration).y, area.minY - 0.001)
    }
  }
  func testProposals() throws {
    let step = try SuggestedAction.parse(
      #"{"action":"open","value":"https://example.org/learn","more":true}"#)
    XCTAssertEqual(try step.resolve(in: nil).url?.path, "/learn")
    XCTAssertThrowsError(try SuggestedAction.parse(#"{"action":"run","value":"command"}"#))
    XCTAssertThrowsError(try SuggestedAction(action: "press", id: 10).resolve(in: nil))
    for value in [
      "http://example.org", "https://example.com@other.org", "https://127.0.0.1",
      "https://localhost/", "https://example.local", "https://netflix.com.badsite.io",
      "file:///tmp",
    ] { XCTAssertNil(SuggestedAction.safeURL(value)) }
    XCTAssertNil(ControlSnapshot.sanitized("example@example.org"))
    XCTAssertNil(ControlSnapshot.sanitized("Code 987654"))
    XCTAssertFalse(SuggestedAction.safe("Send now"))
    XCTAssertFalse(SuggestedAction.safe("Delete"))
  }
  @MainActor func testGoogleCallback() {
    XCTAssertEqual(
      Gmail.authorizationCode("GET /callback?state=abc&code=example HTTP/1.1", state: "abc"),
      "example")
    XCTAssertNil(
      Gmail.authorizationCode("GET /callback?state=other&code=example HTTP/1.1", state: "abc"))
    XCTAssertNil(
      Gmail.authorizationCode(
        "GET /callback?state=abc&state=wrong&code=example HTTP/1.1", state: "abc"))
  }
}
