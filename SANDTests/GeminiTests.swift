import XCTest

@testable import SAND

final class GeminiTests: XCTestCase {
  let profile = Profile(
    name: "Gemini", base: "https://generativelanguage.googleapis.com/v1beta/interactions",
    model: "gemini-3.5-flash-lite")
  func testModelChoices() throws {
    let bytes = Data(
      #"{"models":[{"name":"models/gemini-example"},{"name":"models/gemini-tts"},{"name":"models/gemini-image-test"},{"name":"models/other"}],"nextPageToken":"next"}"#
        .utf8)
    let page = try JSONDecoder().decode(Provider.ModelPage.self, from: bytes)
    XCTAssertEqual(page.nextPageToken, "next")
    XCTAssertEqual(page.choices, ["gemini-example"])
  }
  func testInteractionsEndpoint() throws {
    XCTAssertEqual(try profile.validate().absoluteString, profile.base + "?alt=sse")
    let request = try Provider.request(
      profile, key: "test-key", lines: [Line(role: "user", text: "Hi")], instruction: "Be brief.")
    XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "test-key")
    XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    let body = try XCTUnwrap(
      JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
    XCTAssertEqual(body["store"] as? Bool, false)
    XCTAssertEqual(body["input"] as? String, "Hi")
    XCTAssertEqual(body["stream"] as? Bool, true)
    XCTAssertNil(body["messages"])
  }
  func testEventStream() throws {
    var decoder = InteractionStream()
    let frames = [
      #"{"event_type":"step.start","index":0,"step":{"type":"thought"}}"#,
      #"{"event_type":"step.delta","index":0,"delta":{"type":"text","text":"private"}}"#,
      #"{"event_type":"step.start","index":1,"step":{"type":"model_output"}}"#,
      #"{"event_type":"step.delta","index":1,"delta":{"type":"text","text":"Hi!"}}"#,
      #"{"event_type":"interaction.completed","interaction":{"status":"completed"}}"#,
    ]
    XCTAssertEqual(try frames.compactMap { try decoder.read(Data($0.utf8)) }.joined(), "Hi!")
    XCTAssertTrue(decoder.done)
    XCTAssertThrowsError(try decoder.read(Data(#"{"event_type":"error"}"#.utf8)))
  }
}
