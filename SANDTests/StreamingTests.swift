import XCTest

@testable import SAND

final class StreamingTests: XCTestCase {
  func testRetryDelay() {
    XCTAssertEqual(Provider.retryDelay(nil), 1.5)
    XCTAssertEqual(Provider.retryDelay("2"), 2)
    XCTAssertNil(Provider.retryDelay("120"))
    XCTAssertNil(Provider.retryDelay("-1"))
    XCTAssertNil(Provider.retryDelay("not a time"))
  }
  @MainActor func testLocalProvider() async throws {
    let portPath = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: ".build/fixture-port")
    guard let text = try? String(contentsOf: portPath, encoding: .utf8), let port = Int(text) else {
      throw XCTSkip("Run python3 scripts/test-provider.py for the loopback tests.")
    }
    for (model, expected) in [
      ("ok", ""), ("transient", ""), ("overloaded", "temporarily unavailable"),
      ("interrupted", "interrupted"), ("rate", "rate"), ("redirect", "307"),
    ] {
      let profile = Profile(name: "Stub", base: "http://127.0.0.1:\(port)/v1", model: model)
      var values = [String]()
      do {
        try await Provider.ask(
          profile, key: "", lines: [Line(role: "user", text: "testing")], playful: false
        ) { values.append($0) }
        XCTAssertEqual(expected, "")
        XCTAssertEqual(values, ["Hello", "Hello Mac"])
      } catch {
        XCTAssertFalse(expected.isEmpty)
        XCTAssertTrue(error.localizedDescription.contains(expected), error.localizedDescription)
      }
    }
  }
}
