import Foundation
import Security

struct Line: Identifiable, Equatable, Sendable {
  let id = UUID()
  let role: String
  var text: String
  var context = true
}

struct Profile: Identifiable, Codable, Equatable, Sendable {
  var id = UUID()
  var name: String
  var base: String
  var model: String
  static let presets = [
    Profile(name: "OpenAI", base: "https://api.openai.com/v1", model: "gpt-4.1-mini"),
    Profile(name: "Claude", base: "https://api.anthropic.com/v1", model: "claude-sonnet-4-6"),
    Profile(
      name: "Gemini", base: "https://generativelanguage.googleapis.com/v1beta/interactions",
      model: "gemini-3.5-flash-lite"),
    Profile(name: "Ollama", base: "http://localhost:11434/v1", model: "llama3.2"),
    Profile(name: "Custom", base: "", model: ""),
  ]
  static var saved: [Profile] {
    if let data = UserDefaults.standard.data(forKey: "profiles"),
      let list = try? JSONDecoder().decode([Profile].self, from: data), !list.isEmpty
    {
      return list
    }
    return [presets[0]]
  }
  func validate() throws -> URL {
    guard let url = URL(string: base), let host = url.host, !host.isEmpty, !base.contains(" "),
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
      url.scheme == "https"
        || (url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host))
    else { throw SandError("Use an HTTPS base URL, or HTTP on localhost only.") }
    guard !model.trimmingCharacters(in: .whitespaces).isEmpty, !name.isEmpty else {
      throw SandError("Enter a profile name and a model ID.")
    }
    if usesInteractions { return url.appending(queryItems: [.init(name: "alt", value: "sse")]) }
    if url.path.hasSuffix("/chat/completions") { return url }
    return url.appending(path: "chat/completions")
  }
}

enum KeyStore {
  private static func query(_ profile: Profile) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.sand.desktop.api",
      kSecAttrAccount as String: profile.id.uuidString + "|" + profile.base,
    ]
  }
  static func key(_ profile: Profile) async throws -> String {
    // A Keychain prompt may wait for the owner. Keep the pet and Stop responsive.
    let secret = try await Task.detached(priority: .userInitiated) { try read(profile) }.value
    try Task.checkCancellation()
    return secret
  }
  private static func read(_ profile: Profile) throws -> String {
    var q = query(profile)
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    let code = SecItemCopyMatching(q as CFDictionary, &result)
    if code == errSecItemNotFound { return "" }
    guard code == errSecSuccess, let data = result as? Data,
      let key = String(data: data, encoding: .utf8)
    else { throw SandError("Couldn’t read this key from Keychain.") }
    return key
  }
  static func set(_ key: String, for profile: Profile) throws {
    var q = query(profile)
    if key.isEmpty {
      let status = SecItemDelete(q as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else {
        throw SandError("Couldn’t remove that key.")
      }
      return
    }
    let value = [kSecValueData as String: Data(key.utf8)]
    var status = SecItemUpdate(q as CFDictionary, value as CFDictionary)
    if status == errSecItemNotFound {
      q[kSecValueData as String] = Data(key.utf8)
      q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      status = SecItemAdd(q as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw SandError("Keychain couldn’t save that key.") }
  }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

enum Provider {
  static func retryDelay(_ header: String?) -> Double? {
    guard let header else { return 1.5 }
    guard let secs = Int(header), (0...5).contains(secs) else { return nil }
    return max(0.3, Double(secs))
  }
  struct Response: Decodable {
    struct Choice: Decodable {
      struct Part: Decodable { let content: String? }
      let delta: Part?
      let message: Part?
      let finish_reason: String?
    }
    let choices: [Choice]
  }
  static func ask(
    _ profile: Profile, key: String, lines: [Line], playful: Bool, instruction: String? = nil,
    receive: @escaping @MainActor (String) -> Void
  ) async throws {
    let persona =
      "You are SAND, a helpful Mac desktop pet. Answer directly. Never claim to operate the computer or see the screen. Desktop actions are handled by the app separately. "
      + (playful
        ? "Talk like a witty friend with gentle dry humor." : "Keep a plain, concise tone.")
    var request = try Self.request(
      profile, key: key, lines: lines, instruction: instruction ?? persona)
    let planning = instruction == SuggestedAction.instructions
    request.timeoutInterval = planning ? 24 : 45
    var native = InteractionStream()
    let interactions = profile.usesInteractions
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpShouldSetCookies = false
    config.timeoutIntervalForResource = planning ? 34 : 90
    let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    try Task.checkCancellation()
    func connect() async throws -> (URLSession.AsyncBytes, URLResponse) {
      do { return try await session.bytes(for: request) } catch let error as URLError
        where error.code == .timedOut
      {
        let hint =
          profile.usesInteractions
          ? " Try another model in AI settings." : " Check your connection and try again."
        throw SandError(profile.name + " timed out while waiting for " + profile.model + "." + hint)
      }
    }
    var (bytes, response) = try await connect()
    // Retry only an explicit 503 before consuming any answer, once, on the same provider.
    // Never replay a partial stream, a desktop action or email.
    if let http = response as? HTTPURLResponse, http.statusCode == 503,
      let delay = retryDelay(http.value(forHTTPHeaderField: "Retry-After"))
    {
      bytes.task.cancel()
      try await Task.sleep(for: .seconds(delay))
      try Task.checkCancellation()
      (bytes, response) = try await connect()
    }
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    switch status {
    case 200..<300: break
    case 400:
      throw SandError("The provider rejected the request. Check your key, model and API format.")
    case 401, 403: throw SandError("The provider rejected the key. Check API access in Settings.")
    case 500...599:
      throw SandError(
        "\(profile.name) is temporarily unavailable (HTTP \(status)). Try again in a moment.")
    case 429: throw SandError("The provider hit a rate or billing limit. Try again later.")
    default: throw SandError("Provider returned HTTP \(status). Check your endpoint and model ID.")
    }
    var answer = ""
    var finished = false
    for try await line in bytes.lines {
      try Task.checkCancellation()
      let data =
        line.hasPrefix("data:")
        ? String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces) : line
      if data == "[DONE]" {
        finished = true
        break
      }
      if interactions {
        guard line.hasPrefix("data:"), !data.isEmpty else { continue }
        if let chunk = try native.read(Data(data.utf8)) {
          answer += chunk
          guard answer.utf8.count <= 200000 else {
            throw SandError("Reply too long. Please try a shorter question.")
          }
          await receive(answer)
        }
        if native.done {
          finished = true
          break
        }
        continue
      }
      guard let message = try? JSONDecoder().decode(Response.self, from: Data(data.utf8)),
        let part = message.choices.first
      else { continue }
      if let text = part.delta?.content ?? part.message?.content, !text.isEmpty {
        answer += text
        guard answer.count < 64000 else {
          throw SandError("Answer too long. Ask for a shorter version.")
        }
        await receive(answer)
      }
      if part.finish_reason != nil || part.message != nil { finished = true }
    }
    guard !answer.isEmpty, finished else {
      throw SandError("The reply was empty or interrupted. Check the model and try again.")
    }
  }
}

extension Provider {
  struct ModelPage: Decodable {
    struct Entry: Decodable {
      let name: String
      let supportedGenerationMethods: [String]?
    }
    let models: [Entry]?
    let nextPageToken: String?
    var choices: [String] {
      (models ?? []).compactMap { entry in
        guard entry.name.hasPrefix("models/gemini-"),
          entry.name.range(of: #"^models/gemini-[a-z0-9.-]+$"#, options: .regularExpression) != nil,
          !["audio", "tts", "image", "live", "embedding", "robotics", "computer-use"].contains(
            where: entry.name.contains)
        else { return nil }
        return String(entry.name.dropFirst(7))
      }
    }
  }
  static func geminiModels(_ profile: Profile, key: String) async throws -> [String] {
    guard profile.usesInteractions, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      throw SandError("Add your Gemini API key first.")
    }
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var models = Set<String>()
    var token: String?
    for _ in 0..<4 {
      try Task.checkCancellation()
      var query = [URLQueryItem(name: "pageSize", value: "100")]
      if let token { query.append(.init(name: "pageToken", value: token)) }
      let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!.appending(
        queryItems: query)
      var request = URLRequest(url: url, timeoutInterval: 12)
      request.setValue(
        key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-goog-api-key")
      let (data, response) = try await session.data(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      guard status == 200 else {
        throw SandError("Couldn’t list Gemini models (HTTP \(status)). Check access for this key.")
      }
      let page = try JSONDecoder().decode(ModelPage.self, from: data)
      models.formUnion(page.choices)
      guard let next = page.nextPageToken, !next.isEmpty, next != token else { break }
      token = next
    }
    guard !models.isEmpty else {
      throw SandError("Google didn’t list any matching models. You can enter the ID manually.")
    }
    return models.sorted()
  }
}
