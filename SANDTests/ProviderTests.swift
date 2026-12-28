import XCTest

@testable import SAND

final class ProviderTests: XCTestCase {
  func testEndpoints() throws {
    var profile = Profile.presets[0]
    XCTAssertEqual(
      try profile.validate().absoluteString, "https://api.openai.com/v1/chat/completions")
    XCTAssertNoThrow(try Profile.presets[3].validate())
    for url in [
      "http://test.com", "file:///private", "https://me:pass@example.com",
      "https://api.test/v1?key=secret", "http://localhost.example.com",
    ] {
      profile.base = url
      XCTAssertThrowsError(try profile.validate())
    }
  }
  func testStreamingDecode() throws {
    let sample = #"{"choices":[{"delta":{"content":"hello"}}]}"#
    let reply = try JSONDecoder().decode(Provider.Response.self, from: Data(sample.utf8))
    XCTAssertEqual(reply.choices.first?.delta?.content, "hello")
  }
}
