import ServiceManagement
import SwiftUI

private enum SettingsPage: String, CaseIterable {
  case pet = "Pet"
  case ai = "AI"
  case actions = "Actions"
  case gmail = "Gmail"
  case general = "General"

  var icon: String {
    switch self {
    case .pet: "pawprint.fill"
    case .ai: "bubble.left.and.bubble.right.fill"
    case .actions: "cursorarrow.motionlines"
    case .gmail: "envelope.fill"
    case .general: "gearshape.fill"
    }
  }
  var title: String {
    switch self {
    case .pet: "Your pet"
    case .ai: "AI providers"
    case .actions: "Desktop actions"
    case .gmail: "Gmail"
    case .general: "General"
    }
  }
}

struct SettingsView: View {
  @ObservedObject var state: Assistant
  @ObservedObject private var updates = AppUpdates.shared
  @State private var page = SettingsPage.pet
  @State private var hovered: SettingsPage?
  @State private var trusted = AXIsProcessTrusted()

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 5) {
          Image(decorative: Atlas.shared.image(.wave, 1), scale: 2)
            .resizable().scaledToFit().frame(width: 41, height: 45)
          Text("SAND").font(.system(size: 23, weight: .black, design: .rounded)).tracking(-1)
        }.padding(.horizontal, 5).padding(.bottom, 21)
        ForEach(SettingsPage.allCases, id: \.self) { item in
          Button {
            page = item
            trusted = AXIsProcessTrusted()
          } label: {
            HStack(spacing: 10) {
              Image(systemName: item.icon).frame(width: 19)
              Text(item.rawValue).fontWeight(page == item ? .semibold : .medium)
              Spacer()
            }
            .padding(.horizontal, 12).frame(height: 36)
            .foregroundStyle(page == item ? Color.sandInk : Color.primary)
            .background(
              page == item ? Color.sandYellow : Color.primary.opacity(hovered == item ? 0.06 : 0),
              in: RoundedRectangle(cornerRadius: 10)
            )
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain).onHover { over in hovered = over ? item : nil }
          .accessibilityAddTraits(page == item ? .isSelected : [])
        }
        Spacer()
        Button {
          state.showGuide()
        } label: {
          Label("Permission guide", systemImage: trusted ? "checkmark.shield.fill" : "lock.open")
        }.buttonStyle(.plain).font(.callout).padding(.horizontal, 7)
          .disabled(state.working || state.sendingMail)
        Divider().padding(.vertical, 10)
        Text(updates.version.map { "SAND \($0)" } ?? "SAND for macOS")
          .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 7)
      }
      .padding(.horizontal, 13).padding(.vertical, 22)
      .frame(width: 186).background(.regularMaterial)
      Divider()
      VStack(alignment: .leading, spacing: 0) {
        Text(page.title).font(.system(size: 23, weight: .bold, design: .rounded))
          .accessibilityAddTraits(.isHeader).padding(.top, 20).padding(.horizontal, 23)
        switch page {
        case .pet: PetSettings(state: state)
        case .ai: AISettings(state: state)
        case .actions: ActionSettings(state: state, trusted: trusted)
        case .gmail: GmailSettings(gmail: state.gmail)
        case .general: GeneralSettings(state: state, updates: updates)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .frame(width: 746, height: min(600, (NSScreen.main?.visibleFrame.height ?? 650) - 50))
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in trusted = AXIsProcessTrusted() }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SandShowActions"))) {
      _ in
      page = .actions
    }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SandShowGmail"))) { _ in
      page = .gmail
    }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SandShowAI"))) { _ in
      page = .ai
    }
  }
}

private struct PetSettings: View {
  @ObservedObject var state: Assistant
  @AppStorage("reactWindows") private var reactWindows = true
  @AppStorage("reactMedia") private var reactMedia = true
  @AppStorage("rest") private var rest = true
  @AppStorage("size") private var size = 130.0
  @AppStorage("speed") private var speed = 1.0
  @AppStorage("reduce") private var reduce = false
  @AppStorage("gaze") private var gaze = true
  @AppStorage("roam") private var roam = true
  @SwiftUI.Environment(\.accessibilityReduceMotion) private var systemReduce
  @State private var sample = Pose.wave

  var body: some View {
    Form {
      Section {
        HStack(spacing: 18) {
          TimelineView(.animation(minimumInterval: 1.0 / 15, paused: reduce || systemReduce)) {
            time in
            let t = time.date.timeIntervalSinceReferenceDate
            let frame =
              reduce || systemReduce
              ? 0
              : sample.frame(
                at: min(sample.length, t.truncatingRemainder(dividingBy: sample.length + 1.6)))
            Image(decorative: Atlas.shared.image(sample, frame), scale: 2)
              .resizable().scaledToFit().frame(width: 85, height: 92)
          }
          .frame(width: 113, height: 105)
          .background(Color.sandYellow, in: RoundedRectangle(cornerRadius: 15))
          .accessibilityLabel("Preview of \(sample.title)")
          VStack(alignment: .leading, spacing: 9) {
            Text("Try an animation").font(.headline)
            Text("Click SAND to chat or drag him to a new spot.").font(.callout).foregroundStyle(
              .secondary)
            HStack {
              Picker("Animation", selection: $sample) {
                ForEach(Pose.allCases) { Text($0.title).tag($0) }
              }.labelsHidden()
              Button {
                if !state.pet.isVisible { state.pet.reveal() }
                state.pet.react(sample)
              } label: {
                Label("Play on desktop", systemImage: "play.fill")
              }
              .disabled(state.working)
            }
          }
        }.padding(.vertical, 4)
      }
      Section {
        HStack {
          Text("Size").frame(width: 100, alignment: .leading)
          Slider(value: $size, in: 60...192) { Text("Size") }
            .labelsHidden().onChange(of: size) { _, _ in state.pet.resize() }
          Text("\(Int(size)) pt").monospacedDigit().foregroundStyle(.secondary).frame(
            width: 54, alignment: .trailing)
        }
        HStack {
          Text("Travel speed").frame(width: 100, alignment: .leading)
          Slider(value: $speed, in: 0.5...2) { Text("Travel speed") }.labelsHidden()
          Text("\(speed, specifier: "%.2f")×").monospacedDigit().foregroundStyle(.secondary).frame(
            width: 54, alignment: .trailing)
        }
        Toggle("Reduce motion", isOn: $reduce)
      }
      Section("Reactions") {
        Toggle("Follow the pointer with his eyes", isOn: $gaze)
        Toggle("Wander when idle", isOn: $roam)
        Toggle("Dodge moving windows", isOn: $reactWindows)
        Toggle("React to music and video", isOn: $reactMedia)
        Toggle("Sit or lie down after a minute", isOn: $rest)
      }
    }.formStyle(.grouped)
  }
}

private struct GeneralSettings: View {
  @ObservedObject var state: Assistant
  @ObservedObject var updates: AppUpdates
  @AppStorage("readAloud") private var readAloud = false
  @AppStorage("playful") private var playful = true
  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var loginError = ""
  @State private var changingLogin = false

  var body: some View {
    Form {
      Section {
        Toggle("Open at login", isOn: Binding(get: { login }, set: changeLogin))
          .disabled(changingLogin)
        if !loginError.isEmpty { Text(loginError).font(.callout) }
        Toggle("Read replies aloud", isOn: $readAloud).onChange(of: readAloud) { _, _ in
          state.pet.controls.updateVoice()
        }
        Toggle("Playful answers", isOn: $playful)
      }
      Section("Global shortcuts") { ShortcutSettings(keys: state.hotKeys) }
      Section("Software updates") {
        if updates.available {
          Toggle(
            "Check for updates automatically",
            isOn: Binding(
              get: { updates.automatic }, set: updates.setAutomatic))
          HStack {
            Text("SAND " + (updates.version ?? "")).foregroundStyle(.secondary)
            Spacer()
            Button("Check for Updates…") { updates.check() }
          }
          Text(
            "SAND checks GitHub for new releases. Choosing Install Update downloads the verified app and restarts SAND."
          )
          .font(.callout).foregroundStyle(.secondary)
        } else {
          Text(updates.problem ?? "Automatic updates are available in the packaged app.")
          Link(
            "View releases",
            destination: URL(string: "https://github.com/thegr8Arin/SAND/releases")!)
        }
      }
      Section {
        Button("Clear conversation") { state.clear() }.disabled(state.working || state.sendingMail)
      }
    }.formStyle(.grouped)
  }

  private func changeLogin(_ on: Bool) {
    changingLogin = true
    Task {
      defer {
        login = SMAppService.mainApp.status == .enabled
        changingLogin = false
      }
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
}

private struct ActionSettings: View {
  @ObservedObject var state: Assistant
  let trusted: Bool
  @AppStorage("animated") private var animated = true
  @AppStorage("mode") private var mode = "auto"
  @AppStorage("navigationProvider") private var navigationProvider = ""
  @AppStorage("browser") private var browser = ""

  var body: some View {
    Form {
      Section {
        HStack {
          Image(systemName: trusted ? "checkmark.shield.fill" : "lock.open.fill")
            .font(.title2).foregroundStyle(Color.sandInk).frame(width: 39, height: 39)
            .background(Color.sandYellow, in: RoundedRectangle(cornerRadius: 11))
          VStack(alignment: .leading, spacing: 3) {
            Text(trusted ? "Accessibility granted" : "Accessibility is off").font(.headline)
            Text(
              trusted
                ? "SAND can find controls and type in apps."
                : "Enable it to click and type in apps."
            )
            .font(.callout).foregroundStyle(.secondary)
          }
          Spacer()
          Button("Permission guide…") { state.showGuide() }.disabled(
            state.working || state.sendingMail)
        }.padding(.vertical, 3)
      }
      Section {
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
            "SAND follows the controls you name and waits for pages to load. Click, scroll or press a key to stop."
          )
          .font(.callout).foregroundStyle(.secondary)
          Toggle(
            "Let " + state.current.name + " plan from control labels",
            isOn: Binding(
              get: { navigationProvider == state.current.controlSharingID },
              set: { navigationProvider = $0 ? state.current.controlSharingID : "" }
            )
          ).disabled(state.working)
          Text(
            "Share the task, steps and filtered labels with this provider as needed. Labels can contain personal details. Leave off to decide each time."
          )
          .font(.callout).foregroundStyle(.secondary)
        }
      }
      Section("Browser") {
        Picker("Open websites in", selection: $browser) {
          Text("System default").tag("")
          ForEach(["com.apple.Safari", "com.google.Chrome"], id: \.self) { id in
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
              Text(url.deletingPathExtension().lastPathComponent).tag(id)
            }
          }
        }
        Toggle("Animate supported actions", isOn: $animated)
        TargetCheckRow(pet: state.pet, browser: browser).disabled(!trusted || state.working)
      }.disabled(mode == "chat")
      Section("Last action") { TraceSummary(trace: state.pet.trace) }
      Section("Privacy") {
        Text(
          "SAND asks before running shortcuts or opening AI suggestions. Enter passwords and codes directly in the app. Window and media reactions stay on your Mac. No screen recording is needed."
        )
        .font(.callout).foregroundStyle(.secondary)
      }
    }.formStyle(.grouped)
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
          Image(systemName: "bubble.left.and.bubble.right.fill")
            .foregroundStyle(Color.sandInk).frame(width: 36, height: 36)
            .background(Color.sandYellow, in: RoundedRectangle(cornerRadius: 10))
          Text("Profile").font(.headline)
          Spacer()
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
          if testing { ProgressView().controlSize(.small) }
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
          DisclosureGroup("Manage profile") {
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
