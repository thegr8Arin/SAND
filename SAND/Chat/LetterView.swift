import SwiftUI

struct LetterView: View {
  @ObservedObject var state: Assistant
  @ObservedObject var gmail: Gmail
  @State var letter: Letter
  @State private var confirmation: Letter?
  @State private var sender: String?
  @State private var status = ""
  @State private var processing = false
  @State private var uncertain = false
  @State private var sent = false
  @State private var task: Task<Void, Never>?
  @State private var sending = false
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label(
          sent ? "Sent with Gmail" : "Gmail draft",
          systemImage: sent ? "checkmark.circle.fill" : "envelope"
        ).font(.headline)
        Spacer()
        if processing { ProgressView().controlSize(.small) }
        Button {
          task?.cancel()
          state.letter = nil
          state.pet.react(.idle)
          state.dismissChat()
        } label: {
          Image(systemName: "xmark")
        }.buttonStyle(.plain).disabled(sending).help("Close draft")
      }
      if let email = gmail.account { Text("From  " + email).font(.caption).textSelection(.enabled) }
      Group {
        TextField("Recipient", text: $letter.to)
        TextField("Subject", text: $letter.subject)
        TextEditor(text: $letter.body).frame(height: 137).font(.body).padding(4)
          .scrollContentBackground(.hidden)
          .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
      }.disabled(processing || sent)
      if !status.isEmpty { Text(status).font(.callout).textSelection(.enabled) }
      if !sent {
        Text(
          "Opening a draft shares it with Google and can put its contents in browser history. You can review it there before sending."
        ).font(.caption).foregroundStyle(.secondary)
        HStack {
          Button("Polish with AI") { polish() }.disabled(letter.body.isEmpty).help(
            "Share the subject and text with the selected AI to improve the draft")
          Spacer()
          Button("Open in Gmail") { webDraft() }.disabled(!letter.valid)
        }.disabled(processing)
        if let from = gmail.account {
          Button("Review & send…") {
            confirmation = letter
            sender = from
          }
          .buttonStyle(.borderedProminent).disabled(!letter.valid || processing || uncertain)
        } else {
          Button("Connect Gmail to send from SAND…") {
            state.letter = letter
            state.openGmail()
          }
          .buttonStyle(.link).disabled(processing)
        }
      }
    }.frame(width: 323).padding(16).background(
      .thickMaterial, in: RoundedRectangle(cornerRadius: 19)
    )
    .onChange(of: letter) { _, new in state.letter = new }
    .alert(
      "Send this email now?",
      isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
      presenting: confirmation
    ) { draft in
      Button("Cancel", role: .cancel) {}
      Button("Send email") { if let sender { send(draft, from: sender) } }
    } message: { draft in
      Text("From  \(sender ?? "")\nTo  \(draft.to)\nSubject  \(draft.subject)\n\n\(draft.body)")
    }
    .onDisappear { if !sending { task?.cancel() } }
  }
  private func webDraft() {
    do {
      let url = try letter.composeURL()
      guard NSWorkspace.shared.open(url) else { throw SandError("Couldn’t open Gmail.") }
      state.letter = nil
      state.pet.react(.wave)
      state.dismissChat()
    } catch { status = error.localizedDescription }
  }
  private func polish() {
    processing = true
    status = "Rewriting the draft…"
    let original = letter
    task = Task {
      defer { processing = false }
      do {
        let profile = state.current
        var result = ""
        try await Provider.ask(
          profile, key: KeyStore.key(profile),
          lines: [Line(role: "user", text: original.subject + "\n" + original.body)],
          playful: false,
          instruction:
            "Write only a concise polite email body based on the supplied text. Do not invent names, dates, facts or commitments. No subject line or placeholders."
        ) { text in result = text }
        try Task.checkCancellation()
        letter.body = result
        status = "Edited. Review the wording before sending."
      } catch { status = error.localizedDescription }
    }
  }
  private func send(_ draft: Letter, from: String) {
    guard draft == letter, !processing, !sent, !uncertain else { return }
    processing = true
    sending = true
    state.sendingMail = true
    status = "Sending…"
    task = Task {
      defer {
        processing = false
        sending = false
        state.sendingMail = false
      }
      do {
        _ = try await gmail.send(draft, from: from)
        sent = true
        state.letter = nil
        state.pet.react(.wave)
        state.lines.append(
          Line(
            role: "assistant", text: "Gmail confirmed sending your email to \(draft.to).",
            context: false))
        state.notice = "Gmail confirmed sending your email to \(draft.to)."
      } catch {
        uncertain = true
        status = "No send confirmation. Check Gmail’s Sent folder before another attempt."
        state.pet.react(.failed)
      }
    }
  }
}

struct GmailSettings: View {
  @ObservedObject var gmail: Gmail
  var body: some View {
    Form {
      Section {
        HStack(spacing: 12) {
          Image(systemName: "envelope.fill").font(.title3)
            .foregroundStyle(Color.sandInk).frame(width: 40, height: 40)
            .background(Color.sandYellow, in: RoundedRectangle(cornerRadius: 11))
          VStack(alignment: .leading, spacing: 3) {
            Text(gmail.account ?? "Send from SAND").font(.headline)
            Text(gmail.account == nil ? "Optional Google connection" : "Connected for this session")
              .font(.callout).foregroundStyle(.secondary)
          }
        }.padding(.vertical, 3)
        Text(
          "No setup is needed to open a draft in Gmail. To send from SAND after review, sign in with a Google OAuth desktop client. SAND requests your email address and permission to send. It cannot read your inbox."
        ).font(.callout)
        if gmail.account != nil || gmail.connecting {
          Button(gmail.connecting ? "Cancel sign-in" : "Disconnect this session") {
            gmail.disconnect()
          }
        } else {
          Button("Choose client JSON and connect…") { gmail.connect() }
        }
        if !gmail.message.isEmpty { Text(gmail.message).font(.callout) }
      }
      Section("Google Cloud setup") {
        Text(
          "Enable the Gmail API in a Google Cloud project. Configure its consent screen, create a Desktop app OAuth client and download its JSON. This file is separate from a Gemini API key."
        )
        Link(
          "Desktop client instructions",
          destination: URL(
            string: "https://developers.google.com/identity/protocols/oauth2/native-app")!)
        Text(
          "SAND keeps the short-lived Gmail token in memory for this session. Reconnect after it expires or when you quit."
        ).font(.caption)
      }
    }.formStyle(.grouped)
  }
}
