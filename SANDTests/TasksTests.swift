import XCTest

@testable import SAND

final class TasksTests: XCTestCase {
  func testCommands() throws {
    XCTAssertEqual(Intent.parse("Open Gmail"), .site("Gmail", "mail.google.com"))
    let whatsapp = Intent.parse("Can you open WhatsApp?")
    XCTAssertTrue(whatsapp == .app("WhatsApp", "net.whatsapp.WhatsApp")
      || whatsapp == .site("WhatsApp Web", "web.whatsapp.com"))
    XCTAssertEqual(
      Intent.parse("Open Netflix and then open Notes"),
      .sequence([.site("Netflix", "www.netflix.com"), .app("Notes", "com.apple.Notes")]))
    XCTAssertNil(Intent.parse("Open Netflix and delete my account"))
    XCTAssertEqual(Intent.parse("Open Safari"), .app("Safari", "com.apple.Safari"))
    XCTAssertNil(Intent.parse("How do I open Gmail?"))
    XCTAssertEqual(Intent.parse("Open TextEdit")?.title.lowercased(), "open textedit")
    XCTAssertEqual(Intent.parse("Search YouTube for train journeys")?.url?.host, "www.youtube.com")
  }
  func testUnfamiliarSite() {
    XCTAssertEqual(
      Intent.parse("visit example.org/learn/Swift")?.url?.absoluteString,
      "https://example.org/learn/Swift")
    XCTAssertEqual(Intent.parse("open https://example.org/a")?.url?.path, "/a")
    XCTAssertNil(Intent.parse("open intranet.local"))
    XCTAssertNil(Intent.parse("open example.org and delete this"))
  }
  func testQuestionRouting() {
    for phrase in [
      "How do I open Netflix?", "Don’t open Safari", "Do you know how to scroll?", "“Open YouTube”",
      "What if I open a site?",
    ] {
      XCTAssertFalse(TaskPlanner.canSuggest(phrase), phrase)
      XCTAssertFalse(TaskPlanner.wantsPlan(phrase), phrase)
    }
    XCTAssertTrue(
      TaskPlanner.wantsPlan("Bring up the official website of the Python programming language."))
    XCTAssertTrue(TaskPlanner.canSuggest("Can you help me buy a book?"))
  }
  func testBoundedScroll() throws {
    XCTAssertEqual(Intent.parse("Please scroll down"), .scroll(.down))
    XCTAssertEqual(Intent.parse("Could you scroll up a page?"), .scroll(.up))
    XCTAssertNil(Intent.parse("Don't scroll down"))
    XCTAssertNil(Intent.parse("scroll down until you buy something"))
    XCTAssertEqual(
      try SuggestedAction(action: "scroll", value: "up").resolve(in: nil), .scroll(.up))
    XCTAssertThrowsError(try SuggestedAction(action: "scroll", value: "forever").resolve(in: nil))
    XCTAssertTrue(Intent.scroll(.up).requiresWindow)
  }
  func testGmailPreview() throws {
    let draft = try XCTUnwrap(
      Letter.parse(
        "open gmail and send a mail to sam+test@example.org about resheduling the meeting."))
    XCTAssertEqual(draft.to, "sam+test@example.org")
    XCTAssertTrue(draft.subject.lowercased().contains("reschedul"))
    XCTAssertTrue(draft.body.contains("meeting"))
    XCTAssertTrue(draft.valid)
    XCTAssertEqual(try draft.composeURL().host, "mail.google.com")
    XCTAssertTrue(try draft.composeURL().absoluteString.contains("%2B"))
    var unsafe = draft
    unsafe.subject = "Hi\r\nBcc: hidden@example.org"
    XCTAssertThrowsError(try unsafe.mime(from: "user@example.org"))
    unsafe = draft
    unsafe.to = "a@example.org,b@example.org"
    XCTAssertFalse(unsafe.valid)
    XCTAssertNil(Letter.parse("Don't email sam@example.org about a meeting"))
    XCTAssertNil(Letter.parse("How do I send mail to sam@example.org?"))
  }
}
