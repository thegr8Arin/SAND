import ServiceManagement
import SwiftUI

struct SettingsView: View {
  @ObservedObject var state: Assistant
  @AppStorage("reactWindows") var reactWindows = true
  @AppStorage("reactMedia") var reactMedia = true
  @AppStorage("rest") var rest = true
  @AppStorage("readAloud") var readAloud = false
  @AppStorage("size") var size = 130.0
  @AppStorage("speed") var speed = 1.0
  @AppStorage("reduce") var reduce = false
  @AppStorage("gaze") var gaze = true
  @AppStorage("roam") var roam = true
  @AppStorage("playful") var playful = true
  @AppStorage("animated") var animated = true
  @AppStorage("mode") var mode = "auto"
  @AppStorage("navigationProvider") var navigationProvider = ""
  @AppStorage("browser") var browser = ""
  @State private var trusted = AXIsProcessTrusted()
  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var loginError = ""
  @State private var sample = Pose.jump
  @State private var tab = 0
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 5) {
        ForEach(0..<4, id: \.self) { index in
          Button {
            trusted = AXIsProcessTrusted()
            tab = index
          } label: {
            Label(
              ["Pet", "AI", "Actions", "Gmail"][index],
              systemImage: [
                "pawprint.fill", "bubble.left.and.bubble.right.fill", "hand.raised.fill",
                "envelope.fill",
              ][index]
            )
            .font(.system(size: 12, weight: .semibold))
            .padding(.vertical, 7).padding(.horizontal, 11)
            .foregroundStyle(tab == index ? Color.sandInk : Color.primary)
            .background(tab == index ? Color.sandYellow : .clear, in: Capsule())
          }.buttonStyle(.plain)
        }
      }.padding(.vertical, 9)
      Divider()
      if tab == 0 {
        Form {
          Section {
            HStack {
              Image(decorative: Atlas.shared.image(.wave, 1), scale: 1).resizable().scaledToFit()
                .frame(width: 65, height: 69)
              VStack(alignment: .leading, spacing: 4) {
                Text("SAND").font(.system(size: 19, weight: .black, design: .rounded))
                Text("Drag to move. Click to chat. Right-click for more.").font(.callout)
              }
              Spacer()
            }
            HStack {
              Picker("Animation", selection: $sample) {
                ForEach(Pose.allCases) { Text($0.title).tag($0) }
              }
              Button("Play") {
                if !state.pet.isVisible { state.pet.reveal() }
                state.pet.react(sample)
              }.disabled(state.working)
            }
            Slider(value: $size, in: 60...192) {
              Text("Size")
            } minimumValueLabel: {
              Text("S")
            } maximumValueLabel: {
              Text("L")
            }
            .onChange(of: size) { _, _ in state.pet.resize() }
            Slider(value: $speed, in: 0.5...2) {
              Text("Travel speed")
            } minimumValueLabel: {
              Text("½×")
            } maximumValueLabel: {
              Text("2×")
            }
          }
          Section {
            Toggle("Follow the pointer with his eyes", isOn: $gaze)
            Toggle("Wander when idle", isOn: $roam)
            Toggle("Dodge moving windows", isOn: $reactWindows)
            Toggle("React to music and video", isOn: $reactMedia)
            Toggle("Sit or lie down after a minute", isOn: $rest)
            Toggle("Read replies aloud", isOn: $readAloud).onChange(of: readAloud) { _, _ in
              state.pet.controls.updateVoice()
            }
            Toggle("Reduce motion", isOn: $reduce)
            Toggle("Playful answers", isOn: $playful)
            Toggle("Open at login", isOn: $login).onChange(of: login) { _, on in
              Task {
                do {
                  if on {
                    try SMAppService.mainApp.register()
                  } else {
                    try await SMAppService.mainApp.unregister()
                  }
                  loginError =
                    SMAppService.mainApp.status == .requiresApproval
                    ? "Allow SAND under Login Items in System Settings." : ""
                } catch { loginError = error.localizedDescription }
              }
            }
            if !loginError.isEmpty { Text(loginError).font(.caption) }
          }
          Section("Global shortcuts") {
            ShortcutSettings(keys: state.hotKeys)
          }
        }.formStyle(.grouped)
      } else if tab == 3 {
        GmailSettings(gmail: state.gmail)
      } else if tab == 1 {
        AISettings(state: state)
      } else {
        Form {
          Section("Desktop control") {
            Picker("Actions", selection: $mode) {
              Text("Automatic").tag("auto")
              Text("Ask first").tag("ask")
              Text("Allow familiar sites").tag("allow")
              Text("Chat only").tag("chat")
            }.onChange(of: mode) { _, _ in
              if state.choice != nil { state.decline() }
              state.cancel()
              if state.paused { state.decline() }
            }
            if mode == "auto" {
              Text(
                "Start sites, apps and searches you name. SAND waits for pages and continues on its own. Press a key, click or scroll to stop."
              ).font(.callout).foregroundStyle(.secondary)
              Toggle(
                "Let " + state.current.name + " plan from control labels",
                isOn: Binding(
                  get: { navigationProvider == state.current.controlSharingID },
                  set: { navigationProvider = $0 ? state.current.controlSharingID : "" }
                )
              ).disabled(state.working)
              Text(
                "When needed, share the task, steps and filtered labels with this AI profile. Labels may be personal. Leave off to ask before sharing."
              ).font(.caption).foregroundStyle(.secondary)
            }
            Picker("Browser", selection: $browser) {
              Text("System default").tag("")
              ForEach(["com.apple.Safari", "com.google.Chrome"], id: \.self) { id in
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                  Text(url.deletingPathExtension().lastPathComponent).tag(id)
                }
              }
            }
            Toggle("Animate supported actions", isOn: $animated)
            Text(
              "Shortcuts and destinations suggested by AI still need review. Sign in and enter private codes yourself."
            ).font(.callout).foregroundStyle(.secondary)
          }
          Section("Browser check") {
            TargetCheckRow(pet: state.pet, browser: browser).disabled(!trusted || state.working)
          }
          Section("Last action") {
            TraceSummary(trace: state.pet.trace)
          }
          Section("Privacy") {
            HStack {
              Label(
                trusted ? "Accessibility granted" : "Accessibility is off",
                systemImage: trusted ? "checkmark.circle.fill" : "lock")
              Spacer()
              Button("Permission guide…") { state.showGuide() }
            }
            Text(
              "SAND uses Accessibility to find controls and type in the browser. Without it, links open directly. No screen recording. Only approved AI tasks can share control labels. Window and media reactions are local."
            ).font(.callout).foregroundStyle(.secondary)
            Button("Clear conversation") { state.clear() }
          }
        }.formStyle(.grouped)
      }
    }
    .frame(width: 498, height: 552)
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in trusted = AXIsProcessTrusted() }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SandShowActions"))) {
      _ in tab = 2
    }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SandShowGmail"))) { _ in
      tab = 3
    }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SandShowAI"))) { _ in
      tab = 1
    }
  }
}

struct AISettings: View {
  @ObservedObject var state: Assistant
  @State private var draft = Profile.presets[0]
  @State private var key = ""
  @State private var message = ""
  @State private var testing = false
  @State private var models = [String]()
  @State private var confirm = false

  private func load(_ profile: Profile) {
    models = []
    draft = profile
    key = ""
    message = ""
  }
  private var existing: Profile? { state.profiles.first { $0.id == draft.id } }
  private var unchangedServer: Bool { existing?.base == draft.base }
  private func save() {
    do {
      _ = try draft.validate()
      if !key.isEmpty { try KeyStore.set(key, for: draft) }
      if let old = existing, !unchangedServer { try KeyStore.set("", for: old) }
      var all = state.profiles
      if let i = all.firstIndex(where: { $0.id == draft.id }) {
        all[i] = draft
      } else {
        all.append(draft)
      }
      try state.store(all, selected: draft.id)
      key = ""
      message = "Saved. Now using \(draft.name)."
    } catch { message = error.localizedDescription }
  }
  var body: some View {
    Form {
      Section {
        HStack {
          Menu(existing?.name ?? "New profile") {
            ForEach(state.profiles) { profile in
              Button(profile.name + (state.current.id == profile.id ? " ✓" : "")) { load(profile) }
            }
          }
          Menu("Add provider") {
            ForEach(Profile.presets) { preset in
              Button(preset.name) {
                var p = preset
                p.id = UUID()
                load(p)
              }
            }
          }
        }
        TextField("Name", text: $draft.name)
        TextField("Base URL", text: $draft.base)
          .onChange(of: draft.base) { _, _ in
            key = ""
            models = []
            message = ""
          }
        TextField("Model ID", text: $draft.model)
        if draft.usesInteractions {
          HStack {
            Button(models.isEmpty ? "List Gemini models" : "Refresh models") {
              testing = true
              message = "Checking Google’s model list…"
              Task {
                defer { testing = false }
                do {
                  let token = key.isEmpty && unchangedServer ? try await KeyStore.key(draft) : key
                  models = try await Provider.geminiModels(draft, key: token)
                  message = "Google listed \(models.count) models. Test your choice before saving."
                } catch { message = error.localizedDescription }
              }
            }
            if !models.isEmpty {
              Menu("Choose model") {
                ForEach(models, id: \.self) { name in
                  Button(name + (name == draft.model ? " ✓" : "")) {
                    draft.model = name
                    message = "Test the selected model before saving."
                  }
                }
              }
            }
          }
        }
        SecureField(
          "API key", text: $key,
          prompt: Text(unchangedServer ? "Leave blank to keep saved key" : "Optional for localhost")
        )
        Text(
          "Use the Gemini Interactions URL or a Chat Completions base URL. Verify the address before adding a key. Saving clears this chat."
        ).font(.caption).foregroundStyle(.secondary)
      }
      Section {
        HStack {
          Button("Test connection") {
            testing = true
            message = "Sending a short test…"
            Task {
              defer { testing = false }
              do {
                let token = key.isEmpty && unchangedServer ? try await KeyStore.key(draft) : key
                try await Provider.ask(
                  draft, key: token, lines: [Line(role: "user", text: "Reply only with OK.")],
                  playful: false
                ) { _ in }
                message = "Connected to \(draft.model)."
              } catch { message = error.localizedDescription }
            }
          }
          Spacer()
          Button("Save & use") { save() }.buttonStyle(.borderedProminent)
        }
        if !message.isEmpty { Text(message).font(.callout).textSelection(.enabled) }
        if let old = existing {
          HStack {
            Button("Delete key", role: .destructive) {
              do {
                try KeyStore.set("", for: old)
                key = ""
                message = "Saved key removed."
              } catch { message = error.localizedDescription }
            }
            Spacer()
            Button("Remove profile", role: .destructive) { confirm = true }.disabled(
              state.profiles.count < 2)
          }.confirmationDialog("Remove this profile and its saved key?", isPresented: $confirm) {
            Button("Remove", role: .destructive) {
              do {
                let all = state.profiles.filter { $0.id != old.id }
                guard let next = all.first else { return }
                try KeyStore.set("", for: old)
                let selection = state.current.id == old.id ? next : state.current
                try state.store(all, selected: selection.id)
                load(selection)
              } catch { message = error.localizedDescription }
            }
          }
        }
      }
    }.formStyle(.grouped).disabled(testing).onAppear { load(state.current) }
  }
}

struct TraceSummary: View {
  @ObservedObject var trace: ActionTrace
  var body: some View {
    Text(trace.summary.isEmpty ? "Run a command to see motion and timing here." : trace.summary)
      .font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
  }
}

private struct ShortcutSettings: View {
  @ObservedObject var keys: HotKeys
  var body: some View {
    Picker("Ask / Stop", selection: Binding(get: { keys.selection }, set: { keys.apply($0) })) {
      ForEach(HotKeys.Layout.allCases, id: \.rawValue) { Text($0.label).tag($0) }
    }
    if !keys.message.isEmpty { Text(keys.message).font(.callout) }
    Text(
      "The first shortcut opens or closes the composer. The second stops speech, a reply or desktop control."
    ).font(.caption).foregroundStyle(.secondary)
  }
}
