import AppKit
import XCTest

@testable import SAND

final class DocumentTests: XCTestCase {
  private let request = "open notes add a new note and write a poetry"
  private let app = Intent.app("Notes", "com.apple.Notes")

  func testUnpunctuatedFollowUpPreservesTheTask() throws {
    XCTAssertNil(Intent.parse(request))
    XCTAssertEqual(TaskPlanner.firstDestination(request), app)
    let draft = try XCTUnwrap(DocumentDraft(request: request, destination: app))
    XCTAssertEqual(draft.instruction, request)
    XCTAssertEqual(draft.bundleID, "com.apple.Notes")
    XCTAssertEqual(
      TaskPlanner.firstDestination("Open Calculator press 7"),
      .app("Calculator", "com.apple.calculator"))
    XCTAssertEqual(
      TaskPlanner.firstDestination("Visit example.org/path click Gallery")?.url?.path, "/path")
    XCTAssertNil(TaskPlanner.firstDestination("How do I open Notes and add a new note?"))
  }

  func testEditorIsChosenAtRuntime() throws {
    let action = try SuggestedAction.parse(#"{"action":"compose","value":"TextEdit"}"#)
    let other = try action.resolve(in: nil)
    let text = "In TextEdit create a new document and write a field guide to lichens"
    XCTAssertNotNil(DocumentDraft(request: text, destination: other))
    XCTAssertTrue(DocumentDraft.isNewDocument("New Note"))
    XCTAssertTrue(DocumentDraft.isNewDocument("New Document…"))
    XCTAssertFalse(DocumentDraft.isNewDocument("New Message"))
    XCTAssertFalse(DocumentDraft.isNewDocument("New Window"))
    XCTAssertFalse(DocumentDraft.isNewDocument("Send Note"))
  }

  func testNeverTreatSensitiveOrExistingContentAsANewDraft() {
    for command in [
      "Don't open Notes and write a new note", "Open Notes and write to my existing note",
      "Open Notes create a new note and write down my password",
      "Open Notes write a poem and send it",
      "Open Notes and delete the new note", "Open Notes and type in the current document",
    ] { XCTAssertNil(DocumentDraft(request: command, destination: app), command) }
    XCTAssertNil(
      DocumentDraft(request: request, destination: .app("Terminal", "com.apple.Terminal")))
    XCTAssertNil(DocumentDraft(request: request, destination: .site("Website", "example.org")))
    XCTAssertTrue(DocumentDraft.isBlank(""))
    XCTAssertTrue(DocumentDraft.isBlank("\n"))
    XCTAssertFalse(DocumentDraft.isBlank("My work"))
    XCTAssertFalse(DocumentDraft.isBlank(nil))
    XCTAssertTrue(DocumentDraft.isBlank(nil, count: 0))
    XCTAssertFalse(DocumentDraft.isBlank(nil, count: 5))
    XCTAssertFalse(DocumentDraft.isBlank("", count: 10))
    XCTAssertThrowsError(try DocumentDraft.validated("\u{1B}"))
    XCTAssertThrowsError(try DocumentDraft.validated("   "))
  }

  func testOnlyMultilineEditorsCanReceiveParagraphs() throws {
    let el = AXUIElementCreateApplication(getpid())
    let controls = ["AXTextArea", "AXTextField"].map {
      VisibleControl(element: el, label: "Editor", role: $0, box: .zero)
    }
    let snap = ControlSnapshot(pid: getpid(), window: el, controls: controls)
    let body = "A line\nA second line\n" + String(repeating: "b", count: 780)
    let fill = SuggestedAction(action: "fill", value: body, id: 0)
    XCTAssertEqual(try fill.resolve(in: snap), .control(0, "Editor", body))
    XCTAssertThrowsError(try SuggestedAction(action: "fill", value: body, id: 1).resolve(in: snap))
    XCTAssertThrowsError(
      try SuggestedAction(action: "fill", value: "a\u{0}", id: 0).resolve(in: snap))
  }

  @MainActor func testPoetryThroughProvider() async throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: ".build/fixture-port")
    guard let port = try? String(contentsOf: file, encoding: .utf8) else {
      throw XCTSkip("Run python3 scripts/test-provider.py")
    }
    let profile = Profile(name: "Test", base: "http://127.0.0.1:\(port)/v1", model: "writer")
    let draft = try XCTUnwrap(DocumentDraft(request: request, destination: app))
    let result = try await draft.compose(profile: profile, key: "")
    XCTAssertEqual(result, "Streetlight\nThe last bus hums\nthrough sleeping rain.")
  }
}
