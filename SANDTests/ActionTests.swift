import XCTest

@testable import SAND

final class ActionTests: XCTestCase {
  func testIntent() {
    XCTAssertEqual(Intent.parse(" Open Netflix! "), .site("Netflix", "www.netflix.com"))
    for text in [
      "How do I open Netflix?", "Don't open Netflix", "Open Netflix and delete",
      "open netflix.com.evil.test", "open javascript:alert(1)", "open Netflix?",
    ] {
      XCTAssertNil(Intent.parse(text))
    }
    XCTAssertEqual(Intent.parse("search for open Netflix"), .search("open Netflix"))
    XCTAssertTrue(Intent.matches("https://www.netflix.com/login", domain: "www.netflix.com"))
    XCTAssertFalse(Intent.matches("https://www.netflix.com.evil.test", domain: "www.netflix.com"))
    XCTAssertFalse(Intent.matches("https://someone@www.netflix.com", domain: "www.netflix.com"))
    XCTAssertFalse(Intent.matches("http://www.netflix.com", domain: "www.netflix.com"))
  }
  @MainActor func testFocusChanged() async {
    var text = ""
    do {
      try await AddressEntry.run(
        "https://www.netflix.com/", focused: { text.count < 2 }, read: { text },
        type: { _, char in text += char }, submit: { XCTFail("Submitted after losing focus") })
      XCTFail("Ignored focus change")
    } catch { XCTAssertEqual(text, "ht") }
  }
  @MainActor func testAddressMismatch() async {
    do {
      try await AddressEntry.run(
        "abc", focused: { true }, read: { "wrong" }, type: { _, _ in },
        submit: { XCTFail("Submitted a changed address") })
      XCTFail("Ignored text change")
    } catch { XCTAssertTrue(error.localizedDescription.contains("confirm")) }
  }
  @MainActor func testTypingCancellation() async {
    let task = Task {
      try await AddressEntry.run(
        "https://example.org/", focused: { true }, read: { nil }, type: { _, _ in },
        submit: { XCTFail("Submitted after cancellation") })
    }
    task.cancel()
    do {
      try await task.value
      XCTFail("Ignored cancellation")
    } catch { XCTAssertTrue(error is CancellationError) }
  }
  func testMovementBounds() {
    let p = CGPoint(x: -420, y: 100)
    XCTAssertEqual(Motion.travel(.zero, p, progress: 1.3, lift: 20), p)
    XCTAssertEqual(Motion.travel(.zero, p, progress: 0.5, lift: 20), CGPoint(x: -210, y: 70))
    for pose in Pose.allCases {
      for frame in pose.times.indices {
        let img = Atlas.shared.image(pose, frame)
        XCTAssertEqual(img.width, 192)
        XCTAssertEqual(img.height, 208)
      }
    }
  }
}
