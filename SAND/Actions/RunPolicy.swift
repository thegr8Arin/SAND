import Foundation

/// Only apply this to the result of parsing the user's words locally. An AI-proposed
/// destination never inherits permission from a mention in the conversation.
enum RunPolicy {
  static func starts(_ intent: Intent, request: String, mode: String) -> Bool {
    guard TaskPlanner.canSuggest(request) else { return false }
    if mode == "allow", case .site(_, let host) = intent {
      return Intent.sites.values.contains(host)
    }
    guard mode == "auto", SuggestedAction.safe(request), !request.contains("@"),
      !ControlSnapshot.isPrivate(request)
    else { return false }
    return intent.steps.allSatisfy { step in
      switch step {
      case .site(_, let host): return SuggestedAction.safeURL("https://" + host) != nil
      case .web(let url):
        guard url.query == nil, let path = url.path.removingPercentEncoding,
          !path.contains("%"), SuggestedAction.safeURL(url.absoluteString) != nil
        else { return false }
        let words = NavigationGoal.words(path)
        return SuggestedAction.safe(words) && !ControlSnapshot.isPrivate(words)
      case .app(_, let id): return canObserve(id)
      case .search(let query), .lookup(_, let query):
        return query.count <= 180 && !query.contains("://") && !query.contains("=")
      case .scroll: return true
      default: return false
      }
    }
  }

  static func canObserve(_ bundle: String) -> Bool {
    let id = bundle.lowercased()
    return !id.isEmpty && id != Bundle.main.bundleIdentifier?.lowercased()
      && ![
        "terminal", "iterm", "keychain", "password", "systempreferences", "systemsettings",
        "wallet",
        "io.github.thegr8arin.sand", "scripteditor", "authenticator", "bitwarden", "1password",
        "xcode",
        "vscode", "cursor", "warp", "com.apple.securityagent", "com.apple.coreauthui",
        "com.apple.installer", "com.apple.shortcuts", "automator", "ghostty",
      ].contains(where: id.contains)
  }
}

extension Profile {
  // Explicit permission to consult this particular provider about visible controls.
  var controlSharingID: String { id.uuidString + "|" + base + "|" + model }
}
