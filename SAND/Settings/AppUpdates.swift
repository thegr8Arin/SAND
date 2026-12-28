import AppKit
import Sparkle

/// Signed updates are available in the packaged app only. A development build
/// should never try to replace a SwiftPM product or its host process.
@MainActor final class AppUpdates: ObservableObject {
  static let shared = AppUpdates()
  @Published private(set) var version: String?
  @Published private(set) var automatic = false
  @Published private(set) var available = false
  @Published private(set) var problem: String?
  private var updater: SPUUpdater?
  private var driver: UpdateDriver?

  func start(state: Assistant) {
    guard updater == nil, Bundle.main.bundleURL.pathExtension == "app" else { return }
    version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else {
      problem =
        "This local build uses a separate app identity. Install a matching build to update it."
      return
    }
    let driver = UpdateDriver(hostBundle: .main, delegate: nil)
    driver.busy = { [weak state] in
      guard let state else { return true }
      return state.working || state.sendingMail || state.letter != nil || state.paused
        || state.choice != nil
    }
    let updater = SPUUpdater(
      hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
    do {
      try updater.start()
      self.driver = driver
      self.updater = updater
      automatic = updater.automaticallyChecksForUpdates
      available = true
    } catch {
      problem = error.localizedDescription
    }
  }

  func setAutomatic(_ enabled: Bool) {
    guard let updater else { return }
    updater.automaticallyChecksForUpdates = enabled
    automatic = updater.automaticallyChecksForUpdates
  }

  func check() {
    guard let updater else { return }
    if driver?.busy() == true {
      let alert = NSAlert()
      alert.messageText = "Finish your current task first"
      alert.informativeText = "Finish the task or close the email draft before restarting SAND."
      alert.runModal()
      return
    }
    updater.checkForUpdates()
  }
}

@MainActor private final class UpdateDriver: SPUStandardUserDriver {
  var busy: () -> Bool = { false }
  private var accepted = false

  override func showUpdateFound(
    with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
    reply: @escaping (SPUUserUpdateChoice) -> Void
  ) {
    accepted = false
    guard !busy() || state.userInitiated else {
      reply(.dismiss)
      return
    }
    super.showUpdateFound(with: appcastItem, state: state) { [weak self] choice in
      self?.accepted = choice == .install
      reply(choice)
    }
  }

  override func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
    let canRelaunch = accepted && !busy()
    accepted = false
    if canRelaunch {
      reply(.install)
    } else {
      super.showReady(toInstallAndRelaunch: reply)
    }
  }
}
