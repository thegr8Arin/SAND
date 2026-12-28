import ApplicationServices
import SwiftUI

/// Provide the app file itself to macOS. A text path or a picture of the icon won't work.
struct ApplicationFile: NSViewRepresentable {
  let url: URL
  func makeNSView(context: Context) -> DragView { DragView(url: url) }
  func updateNSView(_ nsView: DragView, context: Context) {}
  final class DragView: NSView, NSDraggingSource {
    let url: URL
    private var start: CGPoint?
    init(url: URL) {
      self.url = url
      super.init(frame: .zero)
      toolTip = "Drag SAND into the Accessibility list"
    }
    required init?(coder: NSCoder) { fatalError("Programmatic view") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
    override func mouseDragged(with event: NSEvent) {
      guard let start,
        hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3
      else { return }
      self.start = nil
      let here = convert(event.locationInWindow, from: nil)
      let item = NSDraggingItem(pasteboardWriter: url as NSURL)
      item.setDraggingFrame(
        NSRect(x: here.x - 26, y: here.y - 26, width: 52, height: 52),
        contents: NSWorkspace.shared.icon(forFile: url.path))
      beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(
      _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation { .copy }
  }
}

struct AccessGuide: View {
  let app: URL
  let resume: Bool
  let close: () -> Void
  @State private var granted = AXIsProcessTrusted()
  @State private var opened = false
  @State private var error = false
  @State private var troubleshooting = false
  private var installed: Bool { app.isFileURL && app.pathExtension == "app" }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack(spacing: 12) {
        Image(decorative: Atlas.shared.image(granted ? .wave : .look, granted ? 1 : 5), scale: 2)
          .resizable().scaledToFit().frame(width: 60, height: 65)
        VStack(alignment: .leading, spacing: 5) {
          Text(granted ? "SAND is ready" : "Let SAND help").font(
            .system(size: 21, weight: .bold, design: .rounded))
          Label(
            granted ? "Accessibility granted" : "Accessibility is off",
            systemImage: granted ? "checkmark.circle.fill" : "lock"
          )
          .foregroundStyle(granted ? Color.green : Color.secondary)
        }
      }
      if !granted {
        Text(
          "Accessibility lets SAND follow windows and control apps on your Mac. You can still chat and open links without it."
        )
        VStack(alignment: .leading, spacing: 10) {
          step(1, "Open Accessibility in System Settings", done: opened)
          Button("Open Accessibility…") { openSettings() }
            .buttonStyle(.borderedProminent).controlSize(.large).padding(.leading, 29)
          if error {
            Text("Open System Settings → Privacy & Security → Accessibility.").font(.callout)
          }
          step(2, "Drag this app into the list")
          HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(
              width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
              Text("SAND.app").font(.headline)
              Text("Drag to Accessibility").font(.callout)
            }
            Spacer()
            Image(systemName: "hand.draw").font(.title2)
          }.padding(12).foregroundStyle(Color.sandInk)
            .background(Color.sandYellow, in: RoundedRectangle(cornerRadius: 14))
            .overlay { if installed { ApplicationFile(url: app) } }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
              "SAND application. You can also use Show in Finder and the plus button in Accessibility."
            )
          HStack {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app]) }
              .buttonStyle(.link)
            Spacer()
            Button("Check again") { granted = AXIsProcessTrusted() }.buttonStyle(.link)
          }
          step(3, "Switch on SAND and approve on your Mac")
          DisclosureGroup("Already switched on?", isExpanded: $troubleshooting) {
            Text(
              "Quit and reopen SAND. If it still shows as off after an update, remove the old SAND entry with −. Drag the current app in again, or use + and choose SAND in Applications."
            ).font(.callout).padding(.top, 4)
          }
        }
      } else {
        Text(
          "Try “Open Netflix” with Safari or Chrome in the Dock. Choose Automatic or Ask first in Actions. Press a key or click to interrupt browser control."
        )
      }
      Divider()
      VStack(alignment: .leading, spacing: 6) {
        Label("Other permissions", systemImage: "key").font(.headline)
        Text(
          "Allow Keychain when SAND asks to read your saved AI key. Google sign-in is optional for Gmail sending. Login items are optional too. No microphone or screen recording needed."
        ).font(.callout).foregroundStyle(.secondary)
      }
      HStack {
        if !granted {
          ProgressView().controlSize(.small)
          Text("Checking access…").font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button(granted ? (resume ? "Review request" : "Done") : "Maybe later") { close() }
          .keyboardShortcut(.cancelAction)
      }
    }.padding(21).frame(width: 350).fixedSize(horizontal: false, vertical: true)
      .task {
        while !Task.isCancelled {
          let allowed = AXIsProcessTrusted()
          if granted != allowed { withAnimation(.easeOut(duration: 0.18)) { granted = allowed } }
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
      }
  }
  private func step(_ index: Int, _ text: String, done: Bool = false) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: done ? "checkmark.circle.fill" : String(index) + ".circle.fill").font(
        .title3)
      Text(text).fontWeight(.semibold)
    }
  }
  private func openSettings() {
    guard
      let destination = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    else { return }
    opened = NSWorkspace.shared.open(destination)
    error = !opened
  }
}
