import AppKit

enum Intent: Equatable {
  case site(String, String)
  case app(String, String)
  case search(String)
  case lookup(SearchEngine, String)
  case sequence([Intent])
  case shortcut(String)
  case web(URL)
  case scroll(ScrollDirection)
  case inspect
  case hover(Int, String)
  case control(Int, String, String?)

  static let apps = [
    "safari": "com.apple.Safari", "chrome": "com.google.Chrome", "finder": "com.apple.finder",
    "notes": "com.apple.Notes", "music": "com.apple.Music", "photos": "com.apple.Photos",
    "calculator": "com.apple.calculator",
    "calendar": "com.apple.iCal", "spotify": "com.spotify.client",
    "messages": "com.apple.MobileSMS", "mail": "com.apple.mail",
    "maps": "com.apple.Maps", "whatsapp": "net.whatsapp.WhatsApp",
    "whats app": "net.whatsapp.WhatsApp",
  ]
  static let sites = [
    "netflix": "www.netflix.com", "youtube": "www.youtube.com", "google": "www.google.com",
    "github": "github.com", "chatgpt": "chatgpt.com", "reddit": "www.reddit.com",
    "wikipedia": "www.wikipedia.org",
    "gmail": "mail.google.com", "google drive": "drive.google.com",
    "google maps": "maps.google.com",
    "google calendar": "calendar.google.com", "whatsapp web": "web.whatsapp.com",
    "instagram": "www.instagram.com",
    "google docs": "docs.google.com", "linkedin": "www.linkedin.com",
    "google meet": "meet.google.com",
  ]
  static let names = [
    "whatsapp": "WhatsApp", "whats app": "WhatsApp", "gmail": "Gmail",
    "whatsapp web": "WhatsApp Web",
    "youtube": "YouTube", "github": "GitHub", "chatgpt": "ChatGPT", "linkedin": "LinkedIn",
  ]
  var title: String {
    switch self {
    case .app(let name, _), .site(let name, _): return "Open " + name
    case .search(let query): return "Search Google for “" + query + "”"
    case .lookup(let site, let query): return "Search \(site.rawValue) for “\(query)”"
    case .sequence(let steps): return steps.map(\.title).joined(separator: " → ")
    case .web(let url): return "Open " + (url.host ?? "site")
    case .scroll(let direction): return "Scroll " + direction.rawValue
    case .hover(_, let name): return "Hover over “" + name + "”"
    case .inspect: return "Inspect this app’s controls"
    case .control(_, let name, let value):
      return value.map { "Enter “" + $0 + "” in " + name } ?? "Press “" + name + "”"
    case .shortcut(let name): return "Run your shortcut “\(name)”"
    }
  }
  var steps: [Intent] {
    if case .sequence(let steps) = self { return steps }
    return [self]
  }
  var url: URL? {
    switch self {
    case .web(let url): return url
    case .site(_, let host): return URL(string: "https://" + host + "/")
    case .search(let term): return SearchEngine.google.url(term)
    case .lookup(let site, let term): return site.url(term)
    default: return nil
    }
  }
  var requiresWindow: Bool {
    switch self {
    case .scroll, .control, .inspect, .hover: return true
    default: return false
    }
  }
  var requiresShortcutApproval: Bool {
    if case .shortcut = self { return true }
    return false
  }

  static func clean(_ raw: String) -> String {
    raw.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(
        of: #"(?i)^(?:hey\s+sand[,\s]+)?(?:(?:can|would|could) you\s+)?(?:please\s+)?"#, with: "",
        options: .regularExpression)
  }
  static func parse(_ raw: String) -> Intent? {
    var input = clean(raw).replacingOccurrences(
      of:
        #"(?i)(?:,\s*|\s+(?:and then|then|and)\s+)wait (?:for (?:the |this )?(?:page|site|website|app|it) to load|until (?:it|the (?:page|site|app)) loads)[.!]?$"#,
      with: "", options: .regularExpression)
    if input.hasSuffix("?")
      && raw.range(of: #"(?i)^(can|could|would) you "#, options: .regularExpression) != nil
    {
      input.removeLast()
    }
    guard !input.isEmpty, input.count < 1200 else { return nil }
    if let direction = ScrollDirection.parse(input) { return .scroll(direction) }
    if input.lowercased().hasPrefix("run shortcut ") {
      let name = String(input.dropFirst(13)).trimmingCharacters(in: .whitespaces)
      guard !name.isEmpty, !name.hasPrefix("-"), name.count < 100, !name.contains("\n") else {
        return nil
      }
      return .shortcut(name)
    }
    let divider =
      #"\s*,?\s+(?:and then|then|and)\s+(?=(?:open|launch|search|look up|go to|bring up|google)\s)"#
    let parts = input.replacingOccurrences(
      of: "(?i)" + divider, with: "\u{1F}", options: .regularExpression
    ).components(separatedBy: "\u{1F}")
    guard parts.count <= 5 else { return nil }
    let steps = parts.compactMap { single($0) }
    guard steps.count == parts.count, let first = steps.first else { return nil }
    return steps.count == 1 ? first : .sequence(steps)
  }
  static func single(_ input: String) -> Intent? {
    let lower = input.lowercased()
    for engine in SearchEngine.allCases {
      let prefix = "search \(engine.rawValue.lowercased()) for "
      if lower.hasPrefix(prefix) {
        let term = String(input.dropFirst(prefix.count))
        guard !term.isEmpty, term.count <= 300 else { return nil }
        return .lookup(engine, term)
      }
    }
    for prefix in ["search for ", "look up ", "google ", "search "] where lower.hasPrefix(prefix) {
      let query = String(input.dropFirst(prefix.count))
      return !query.isEmpty && query.count <= 300 ? .search(query) : nil
    }
    for prefix in [
      "open ", "launch ", "go to ", "bring up ", "start ", "switch to ", "take me to ", "pull up ",
      "visit ",
    ] where lower.hasPrefix(prefix) {
      var item = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
      if item.hasSuffix("!") || item.hasSuffix(".") { item.removeLast() }
      let display = names[item] ?? item.capitalized
      if let host = sites[item] { return .site(display, host) }
      if let id = apps[item] {
        if id == "net.whatsapp.WhatsApp",
          NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) == nil
        {
          return .site("WhatsApp Web", "web.whatsapp.com")
        }
        return .app(display, id)
      }
      if let installed = AppCatalog.lookup(item) { return installed }
      let original = String(input.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
      let candidate = original.contains("://") ? original : "https://" + original
      if !original.contains(" "), let valid = SuggestedAction.safeURL(candidate),
        !valid.path.isEmpty && valid.path != "/" || valid.query != nil
      {
        return .web(valid)
      }
      if item.hasPrefix("https://") { item.removeFirst(8) }
      if item.hasSuffix("/") { item.removeLast() }
      if sites.values.contains(item) { return .site(item, item) }
      guard
        !sites.values.contains(where: {
          item.contains(String($0.dropFirst($0.hasPrefix("www.") ? 4 : 0)) + ".")
        })
      else { return nil }
      if item.count < 200, SuggestedAction.safeURL("https://" + item) != nil,
        item.range(of: #"^(?:[a-z0-9][a-z0-9-]{0,61}\.)+[a-z]{2,20}$"#, options: .regularExpression)
          != nil
      {
        return .site(item, item)
      }
    }
    return nil
  }
  static func matches(_ value: String, domain: String) -> Bool {
    guard let url = URL(string: value), url.scheme == "https", let host = url.host?.lowercased(),
      url.user == nil,
      url.password == nil, url.port == nil || url.port == 443
    else { return false }
    let expected = domain.hasPrefix("www.") ? String(domain.dropFirst(4)) : domain
    return host == expected || host == "www." + expected
  }
}

enum SearchEngine: String, CaseIterable {
  case google = "Google"
  case youtube = "YouTube"
  case maps = "Google Maps"
  case github = "GitHub"
  case wikipedia = "Wikipedia"
  case reddit = "Reddit"
  func url(_ term: String) -> URL? {
    let path: String
    switch self {
    case .google: path = "https://www.google.com/search?q="
    case .youtube: path = "https://www.youtube.com/results?search_query="
    case .maps: path = "https://www.google.com/maps/search/?api=1&query="
    case .github: path = "https://github.com/search?q="
    case .wikipedia: path = "https://en.wikipedia.org/wiki/Special:Search?search="
    case .reddit: path = "https://www.reddit.com/search/?q="
    }
    return term.addingPercentEncoding(withAllowedCharacters: .alphanumerics).flatMap {
      URL(string: path + $0)
    }
  }
}

enum AppCatalog {
  static func lookup(_ item: String) -> Intent? {
    guard !item.contains("/"), !item.isEmpty, item.count <= 90 else { return nil }
    let fm = FileManager.default
    let paths = [
      "/Applications", "/System/Applications", "/System/Applications/Utilities",
      "/Applications/Utilities",
      fm.homeDirectoryForCurrentUser.appending(path: "Applications").path,
    ]
    var matches = [String: String]()
    for root in paths {
      guard
        let entries = try? fm.contentsOfDirectory(
          at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil,
          options: .skipsHiddenFiles)
      else { continue }
      for url in entries where url.pathExtension == "app" {
        let name = url.deletingPathExtension().lastPathComponent
        guard name.lowercased() == item, let id = Bundle(url: url)?.bundleIdentifier,
          id != "io.github.thegr8arin.SAND", id != Bundle.main.bundleIdentifier
        else { continue }
        matches[id] = name
      }
    }
    guard matches.count == 1, let match = matches.first else { return nil }
    return .app(match.value, match.key)
  }
}
struct SandError: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
