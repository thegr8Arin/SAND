import Foundation

extension TaskPlanner {
  /// A destination is a starting point, not the entire task. Preserve the original
  /// instruction for every new observation, including site-local searches.
  static func firstDestination(_ request: String) -> Intent? {
    let input = Intent.clean(request)
    guard canSuggest(request), !input.contains("@"), input.count <= 1600,
      let boundary = input.range(
        of:
          #"(?i)(?:[,;]\s*|\.\s+|\s+(?:and then|then|and)\s+|\s+(?=(?:add|make|create|compose|write|type|click|press|choose|select|tap|find|search|play|use|switch|scroll|go to)\s))(?=\S)"#,
        options: .regularExpression),
      let step = Intent.single(String(input[..<boundary.lowerBound]))
    else { return nil }
    switch step {
    case .app, .web, .site: return step
    default: return nil
    }
  }
}

struct NavigationLabel: Equatable {
  let id: Int
  let label: String
  let role: String
  let search: Bool
  var normalized: String { NavigationGoal.words(label) }
  /// Grant the model navigation within the current task, without treating
  /// every push button as harmless. Links also need a checked destination.
  var isNavigation: Bool {
    guard SuggestedAction.safe(label), SuggestedAction.safe(normalized),
      !ControlSnapshot.isPrivate(label)
    else { return false }
    switch role {
    case "AXLink", "AXMenuButton", "AXTab", "AXDisclosureTriangle": return true
    case "AXButton":
      return normalized.range(
        of:
          #"^(?:(?:view|browse|show|expand|explore|more info|details|learn more|see all|see more|read more|go to|open menu|next page|previous page)(?: |$)|menu$)"#,
        options: .regularExpression) != nil
    default: return false
    }
  }
  var canPress: Bool {
    ["AXLink", "AXButton", "AXMenuButton", "AXPopUpButton", "AXTab", "AXRadioButton"].contains(role)
      && SuggestedAction.safe(label)
  }
}

/// Resolve unambiguous, explicitly named controls locally. The provider handles
/// indirect language and intermediate steps. There are no service-specific routes.
struct NavigationGoal {
  let text: String
  let terms: String
  let query: String?
  let profile: String?
  let namedControls: [String]
  let wantsPlayback: Bool
  static func words(_ text: String) -> String {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")
    )
    .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(
      separator: " ")
  }
  init(_ goal: String) {
    text = goal
    terms = " " + Self.words(goal) + " "
    wantsPlayback =
      terms.contains(" play ") || terms.contains(" watch ") || terms.contains(" listen to ")
    let clauses = goal.replacingOccurrences(
      of:
        #"(?i)\s+(?:and then|then|and)\s+(?=(?:open|go to|find|choose|select|press|search|type|click|watch|play|start|look up|listen|switch|use|pick|visit)\b)|[,;]\s+"#,
      with: "\n", options: .regularExpression
    ).components(separatedBy: .newlines)
    // An isolated word in a search phrase or site name is not a click instruction.
    let commands = clauses.count > 1 ? Array(clauses.dropFirst()) : clauses
    namedControls = commands.compactMap { clause in
      let text = Self.words(clause)
      guard
        let verb = text.range(
          of:
            #"^(?:then )?(?:(?:click|press|tap)(?: on)?|open|go to|select|choose|switch to|pick|use) (?:the |my )?"#,
          options: .regularExpression)
      else { return nil }
      let name = String(text[verb.upperBound...])
      return name.isEmpty ? nil : name
    }
    let profiles = clauses.compactMap { part -> String? in
      let text = part.trimmingCharacters(in: .whitespacesAndNewlines)
      let patterns = [
        #"(?i)^(?:then )?(?:open|go to|choose|select|use|pick|switch to|click) (?:my |the )?profile (?:named )?(.+)$"#,
        #"(?i)^(?:then )?(?:open|go to|choose|select|use|pick|switch to|click) (?:my |the )?(.+?)(?:['’]s)? profile[.!]?$"#,
      ]
      for pattern in patterns {
        guard let re = try? NSRegularExpression(pattern: pattern),
          let match = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
          let range = Range(match.range(at: 1), in: text)
        else { continue }
        let name = Self.words(String(text[range]))
        if !name.isEmpty && name != "my" && name != "the" && name.count <= 45 { return name }
      }
      return nil
    }
    profile = profiles.count == 1 ? profiles.first : nil
    let queries = clauses.compactMap { part -> String? in
      let phrase = part.trimmingCharacters(in: .whitespacesAndNewlines)
      guard
        let match = phrase.range(
          of: #"(?i)^(?:(?:please|then)\s+)*(?:search(?:\s+for)?|look up|find)\s+"#,
          options: .regularExpression)
      else { return nil }
      let value = String(phrase[match.upperBound...]).trimmingCharacters(
        in: CharacterSet(charactersIn: " .!?'\"“”"))
      guard !value.isEmpty, value.count < 120, !value.contains("@"), !value.contains("://"),
        SuggestedAction.safe(value)
      else { return nil }
      return value
    }
    let title = clauses.last.flatMap { part -> String? in
      let phrase = part.trimmingCharacters(in: .whitespacesAndNewlines)
      guard
        let verb = phrase.range(
          of: #"(?i)^(?:then )?(?:play|watch|listen to)\s+"#, options: .regularExpression)
      else { return nil }
      let name = String(phrase[verb.upperBound...]).trimmingCharacters(
        in: CharacterSet(charactersIn: " .!?'\"“”"))
      guard
        !["it", "this", "that", "now", "the video", "the first result", "the show", "the movie"]
          .contains(Self.words(name)),
        !Self.words(name).isEmpty, name.count < 120, !name.contains("@"), SuggestedAction.safe(name)
      else { return nil }
      return name
    }
    query = queries.isEmpty ? title : (queries.count == 1 ? queries.first : nil)
  }
  func isProfile(_ name: String) -> Bool {
    guard let profile else { return false }
    return [
      profile, "profile " + profile, profile + " profile", "switch to " + profile,
      "switch to profile " + profile, profile + " profile lock is on",
      profile + " locked", profile + " profile locked", profile + " profile lock",
    ].contains(name)
  }
  func isResult(_ name: String) -> Bool {
    guard let query else { return false }
    let title = Self.words(query)
    return [
      title, "play " + title, "resume " + title, "more info about " + title,
      "more info for " + title, "details for " + title, title + " more info",
    ].contains(name)
  }
  func isPlay(_ name: String) -> Bool {
    ["play", "resume", "play now", "play video", "start playing", "resume playback"].contains(name)
  }
  func hasActiveProfile(_ labels: [NavigationLabel]) -> Bool {
    guard let profile,
      labels.contains(where: { $0.search || Self.searchButtons.contains($0.normalized) })
    else { return false }
    let matches = labels.filter { isProfile($0.normalized) }
    guard matches.count == 1, let active = matches.first else { return false }
    // A named menu in a site's navigation bar represents the signed-in
    // profile. Opening it hides the underlying page and selects nothing.
    return ["AXPopUpButton", "AXMenuButton"].contains(active.role)
      && [profile, "profile " + profile, profile + " profile"].contains(active.normalized)
  }

  func episodeLink(_ item: NavigationLabel) -> Bool {
    item.role == "AXLink"
      && [
        "next episode", "play next episode", "resume episode",
        "continue watching", "continue playing",
      ].contains(item.normalized)
  }

  static let profileMenus = [
    "switch profiles", "switch profile", "choose profile", "select profile", "profiles",
    "profile menu",
  ]
  static let searchButtons = [
    "search", "open search", "show search", "search titles", "search button",
  ]
  func accepts(_ item: NavigationLabel, action: SuggestedAction, typed: String?, opened: Bool)
    -> Bool
  {
    guard SuggestedAction.safe(item.label) else { return false }
    switch action.action {
    case "fill": return item.search && query == action.value && typed == nil
    case "submitSearch": return item.search && typed != nil && typed == query
    case "press":
      guard item.canPress, !item.label.contains("\n") else { return false }
      let name = item.normalized
      if episodeLink(item) { return wantsPlayback && typed == query && typed != nil && opened }
      if isPlay(name) {
        return wantsPlayback && (opened || query == nil)
      }
      if isResult(name) {
        return wantsPlayback && typed != nil
      }
      if Self.searchButtons.contains(name) { return query != nil && typed == nil }
      if isProfile(name) || (profile != nil && Self.profileMenus.contains(name)) {
        return typed == nil
      }
      return namedControls.contains(name)
        && ![
          "it", "the", "my", "then", "on", "to", "profile", "go", "open", "and", "search", "play",
          "yes", "ok", "continue", "next", "home", "back", "done",
        ].contains(name)
    default: return false
    }
  }

  func direct(_ labels: [NavigationLabel], pressed: Set<String>, typed: String?, opened: Bool)
    -> SuggestedAction?
  {
    let choices = labels.filter { $0.canPress && !pressed.contains($0.normalized) }
    func one(_ options: [NavigationLabel]) -> SuggestedAction? {
      guard options.count == 1, let c = options.first else { return nil }
      return .init(action: "press", id: c.id, more: true)
    }
    if let profile, !pressed.contains(profile), typed == nil {
      let profiles = choices.filter { isProfile($0.normalized) }
      if !profiles.isEmpty { return one(profiles) }
      return one(choices.filter { Self.profileMenus.contains($0.normalized) })
    }
    if let query, typed != nil {
      let q = Self.words(query)
      if wantsPlayback {
        if let play = one(choices.filter { ["play " + q, "resume " + q].contains($0.normalized) }) {
          return play
        }
        if opened {
          let primary = choices.filter { isPlay($0.normalized) }
          if !primary.isEmpty { return one(primary) }
          return one(choices.filter(episodeLink))
        }
      }
      if !opened && wantsPlayback {
        let titles = choices.filter { $0.normalized == q }
        if !titles.isEmpty { return one(titles) }
        return one(choices.filter { isResult($0.normalized) })
      }
      return nil
    }
    if let query {
      let fields = labels.filter { $0.search }
      if fields.count == 1 {
        return .init(action: "fill", value: query, id: fields[0].id, more: true)
      }
    }
    if query != nil {
      let earlier = namedControls.prefix(while: { $0 != "search" }).contains { name in
        !pressed.contains(name) && choices.contains { $0.normalized == name }
      }
      if !earlier {
        let search = choices.filter { Self.searchButtons.contains($0.normalized) }
        if !search.isEmpty { return one(search) }
      }
    }
    // Select the earliest explicit instruction that has a unique matching target.
    let matches = choices.compactMap { item -> (NavigationLabel, String.Index)? in
      let action = SuggestedAction(action: "press", id: item.id)
      guard accepts(item, action: action, typed: typed, opened: opened),
        query.map(Self.words) != item.normalized
      else { return nil }
      let needle = Self.searchButtons.contains(item.normalized) ? "search" : item.normalized
      guard let range = terms.range(of: " " + needle + " ") else { return nil }
      return (item, range.lowerBound)
    }
    if let first = matches.map(\.1).min() { return one(matches.filter { $0.1 == first }.map(\.0)) }
    return nil
  }
}
