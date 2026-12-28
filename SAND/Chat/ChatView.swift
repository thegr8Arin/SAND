import SwiftUI

extension Color {
  static let sandYellow = Color(red: 1, green: 0.91, blue: 0.46)
  static let sandInk = Color(red: 0.095, green: 0.092, blue: 0.11)
}

struct ChatView: View {
  @ObservedObject var state: Assistant
  @FocusState private var focused: Bool
  @State private var replyHeight: CGFloat = 42
  @State private var history = false
  @State private var replying = false
  @State private var trusted = AXIsProcessTrusted()
  @State private var dismissal: Task<Void, Never>?
  private var needsPlanner: Bool {
    state.choice == .inspect && state.agent?.allowsSharing == false
      && state.agent?.steps.isEmpty == false
  }
  var body: some View {
    VStack(alignment: .trailing, spacing: 6) {
      if let draft = state.letter {
        LetterView(state: state, gmail: state.gmail, letter: draft)
      } else if let intent = state.choice {
        VStack(alignment: .leading, spacing: 7) {
          Text(
            state.fallback
              ? "I couldn’t verify the address bar."
              : needsPlanner
                ? "Use " + state.current.name + " for the next step?"
                : intent.steps.count > 1 ? "Review these steps" : intent.title
          ).bold()
          if intent.requiresWindow, let name = state.targetName {
            Text("In " + name).font(.callout)
          }
          if intent.steps.count > 1 {
            ForEach(Array(intent.steps.enumerated()), id: \.offset) { i, step in
              Text("\(i+1). \(step.title)").textSelection(.enabled)
              if let url = step.url {
                Text(url.absoluteString).font(.caption).textSelection(.enabled)
              }
            }
          }
          if intent.requiresShortcutApproval {
            Text(
              "This runs the entire shortcut, including any changes it makes. Only continue if you trust it."
            ).font(.callout)
          }
          if let url = intent.url {
            Text(url.absoluteString).font(.caption).textSelection(.enabled)
          }
          if let sharing = state.sharing {
            if let goal = state.agent?.goal {
              Text(goal).font(.callout).lineLimit(5).textSelection(.enabled)
            }
            if state.agent?.draft == nil {
              Toggle("Continue routine navigation", isOn: $state.navigateAutomatically).toggleStyle(
                .switch
              ).controlSize(.small)
              Text(
                state.navigateAutomatically
                  ? "Follow matching controls and wait for results in this task. Click or press a key to stop."
                  : "Review each action before it runs."
              ).font(.caption)
            }
            Text(sharing).font(.caption).foregroundStyle(.secondary)
          }
          if !trusted && !intent.requiresShortcutApproval {
            Button("Guide me through setup…") { state.showGuide() }.buttonStyle(.link).fontWeight(
              .medium)
            Text(
              (intent.requiresWindow || state.sharing != nil)
                ? "Enable Accessibility for this step in System Settings."
                : "Enable Accessibility for animated actions in System Settings."
            ).font(.caption)
              .foregroundStyle(.secondary)
          }
          HStack {
            Button("Cancel") {
              state.decline()
              state.dismissChat()
            }
            Spacer()
            let direct =
              state.fallback || !trusted
              || !UserDefaults.standard.bool(forKey: "animated")
            Button(
              state.agent?.draft != nil
                ? "Create & write"
                : needsPlanner
                  ? "Allow for this task"
                  : state.sharing != nil
                    ? (state.navigateAutomatically ? "Run task & share" : "Approve & share")
                    : state.agent != nil
                      ? "Approve"
                      : intent.requiresShortcutApproval
                        ? "Run shortcut" : direct ? "Open directly" : "Go ahead"
            ) { state.execute(intent, direct: direct) }
            .buttonStyle(.borderedProminent).disabled(
              (intent.requiresWindow || state.sharing != nil) && !trusted)
          }
        }.task {
          while !Task.isCancelled {
            let allowed = AXIsProcessTrusted()
            if allowed != trusted { trusted = allowed }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
          .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 18))
      } else {
        if let notice = state.notice {
          VStack(alignment: .leading, spacing: 9) {
            Text(notice).font(.callout).textSelection(.enabled)
            if state.paused {
              HStack {
                Button("Stop task") {
                  state.decline()
                  state.paused = false
                  state.notice = nil
                  state.dismissChat()
                }
                Spacer()
                Button("Resume task") { state.resumeTask() }.buttonStyle(.borderedProminent)
              }
            }
          }.padding(12).background(.thickMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
        if history
          || (replying && state.lines.last?.role == "assistant" && state.lines.last?.text != "")
        {
          VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { scroll in
              ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                  ForEach(history ? state.lines : Array(state.lines.suffix(1))) { line in
                    Text(line.text).font(
                      .system(size: 14, weight: line.role == "user" ? .semibold : .regular)
                    )
                    .lineSpacing(2).textSelection(.enabled).frame(
                      maxWidth: .infinity, alignment: .leading
                    )
                    .contextMenu {
                      Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(line.text, forType: .string)
                      }
                    }
                  }
                  Color.clear.frame(height: 1).id("end")
                }.background(
                  GeometryReader { geo in
                    Color.clear.onChange(of: geo.size.height, initial: true) { _, v in
                      replyHeight = min(150, max(22, v.rounded(.up)))
                    }
                  })
              }.frame(height: history ? 252 : replyHeight)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: state.lines.last?.text, initial: true) { _, _ in
                  scroll.scrollTo("end", anchor: .bottom)
                }
            }
            if let retry = state.retry {
              HStack {
                Button("Retry") { state.submit(retry) }
                Button("AI settings") { state.openSettings() }
              }
            }
          }.padding(14).frame(maxHeight: history ? 300 : 210)
            .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
        HStack(spacing: 10) {
          if !state.lines.isEmpty {
            Button {
              history.toggle()
              dismissal?.cancel()
            } label: {
              Image(systemName: history ? "chevron.down" : "clock.arrow.circlepath")
            }.help("Conversation")
          }
          TextField(state.working ? state.waitingFor : "Ask SAND…", text: $state.text)
            .textFieldStyle(.plain).focused($focused).onSubmit { submit() }
          if state.text.count > 8000 { Text("Too long").font(.caption) }
          if state.working {
            Button {
              state.cancel()
            } label: {
              Image(systemName: "stop.fill")
            }.help("Stop")
          } else if state.text.isEmpty {
            Button {
              state.dismissChat()
            } label: {
              Image(systemName: "xmark")
            }.help("Close")
          } else {
            Button {
              submit()
            } label: {
              Image(systemName: "arrow.up.circle.fill").font(.title2)
            }.help("Send")
          }
        }.buttonStyle(.plain).padding(.horizontal, 15).frame(height: 40).background(
          .regularMaterial, in: Capsule())
      }
    }.frame(width: state.letter == nil ? 302 : 355)
      .onAppear { focused = true }
      .onExitCommand { state.dismissChat() }
      .onChange(of: state.text) { _, _ in dismissal?.cancel() }
      .onChange(of: state.working) { _, active in
        dismissal?.cancel()
        if !active && !history && state.text.isEmpty && state.retry == nil && state.choice == nil
          && state.letter == nil && !state.paused
        {
          dismissal = Task {
            try? await Task.sleep(for: .seconds(22))
            if !Task.isCancelled { state.dismissChat() }
          }
        }
      }.onDisappear { dismissal?.cancel() }
  }
  private func submit() {
    guard !state.working else { return }
    history = false
    replying = true
    state.submit(state.text)
  }
}
