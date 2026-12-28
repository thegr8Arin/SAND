import AppKit
import CryptoKit
import Network
import UniformTypeIdentifiers

extension Data {
  fileprivate var web64: String {
    base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(
      of: "/", with: "_"
    ).replacingOccurrences(of: "=", with: "")
  }
}

private final class GmailTransport: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

@MainActor final class Gmail: ObservableObject {
  @Published private(set) var account: String?
  @Published var message = ""
  @Published private(set) var connecting = false
  private var token: String?
  private var expires: Date = .distantPast
  private var authTask: Task<Void, Never>?
  private var callbackPort: UInt16?
  private var server: NWListener?
  private var completion: CheckedContinuation<String, Error>?
  private var sessionID = UUID()
  private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpShouldSetCookies = false
    configuration.urlCache = nil
    configuration.timeoutIntervalForRequest = 30
    return URLSession(configuration: configuration, delegate: GmailTransport(), delegateQueue: nil)
  }()
  private struct ClientFile: Decodable {
    struct Client: Decodable {
      let client_id: String
      let client_secret: String?
    }
    let installed: Client
  }
  private func finish(_ result: Result<String, Error>, id: UUID) {
    guard sessionID == id else { return }
    server?.cancel()
    server = nil
    completion?.resume(with: result)
    completion = nil
  }
  func disconnect() {
    authTask?.cancel()
    finish(.failure(CancellationError()), id: sessionID)
    sessionID = UUID()
    connecting = false
    account = nil
    token = nil
    expires = .distantPast
    message = ""
  }
  static func authorizationCode(_ request: String, state: String) -> String? {
    guard request.hasPrefix("GET /callback?"),
      let raw = request.split(separator: " ").dropFirst().first,
      let parsed = URLComponents(string: String(raw)), parsed.path == "/callback",
      parsed.queryItems?.filter({ $0.name == "state" }).count == 1,
      parsed.queryItems?.first(where: { $0.name == "state" })?.value == state
    else { return nil }
    return parsed.queryItems?.first(where: { $0.name == "code" })?.value
  }
  private func authorize(_ client: String, id: UUID, verifier: String, port: inout UInt16)
    async throws -> String
  {
    let state = UUID().uuidString
    let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).web64
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: params)
    server = listener
    let result: String = try await withCheckedThrowingContinuation { continuation in
      completion = continuation
      listener.newConnectionHandler = { [weak self] conn in
        conn.start(queue: .main)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) {
          [weak self] data, _, _, _ in
          guard let data, let text = String(data: data, encoding: .utf8),
            text.hasPrefix("GET /callback?")
          else {
            conn.cancel()
            return
          }
          Task { @MainActor in
            let code = Self.authorizationCode(text, state: state)
            let result =
              code != nil
              ? "Return to SAND to finish connecting." : "Gmail authorization cancelled."
            let page =
              "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
              + result
            conn.send(
              content: Data(page.utf8), completion: .contentProcessed { _ in conn.cancel() })
            if let code {
              self?.finish(.success(code), id: id)
            } else {
              self?.finish(
                .failure(SandError("Gmail authorization was denied or expired.")), id: id)
            }
          }
        }
      }
      listener.stateUpdateHandler = { [weak self, weak listener] status in
        Task { @MainActor in
          guard let self, self.sessionID == id else { return }
          switch status {
          case .ready:
            guard let p = listener?.port?.rawValue else {
              self.finish(.failure(SandError("Missing local callback port.")), id: id)
              return
            }
            self.callbackPort = p
            var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            url.queryItems = [
              "client_id": client, "response_type": "code", "state": state,
              "redirect_uri": "http://127.0.0.1:\(p)/callback",
              "scope": "openid email https://www.googleapis.com/auth/gmail.send",
              "code_challenge": challenge, "code_challenge_method": "S256",
              "prompt": "select_account",
            ].map { .init(name: $0.key, value: $0.value) }
            guard let address = url.url, NSWorkspace.shared.open(address) else {
              self.finish(.failure(SandError("Couldn’t open Google sign-in.")), id: id)
              return
            }
          case .failed:
            self.finish(
              .failure(SandError("Couldn’t start the local Google sign-in callback.")), id: id)
          default: break
          }
        }
      }
      listener.start(queue: .main)
      Task { @MainActor [weak self, weak listener] in
        try? await Task.sleep(for: .seconds(180))
        if let listener, self?.server === listener {
          self?.finish(.failure(SandError("Google sign-in expired. Try again.")), id: id)
        }
      }
    }
    guard let p = callbackPort else {
      throw SandError("Google sign-in ended without a callback port.")
    }
    port = p
    return result
  }
  func connect() {
    let panel = NSOpenPanel()
    panel.title = "Select a Google OAuth desktop client JSON file"
    panel.allowedContentTypes = [.json]
    guard panel.runModal() == .OK, let file = panel.url else { return }
    guard let data = try? Data(contentsOf: file),
      let client = try? JSONDecoder().decode(ClientFile.self, from: data).installed,
      client.client_id.hasSuffix(".apps.googleusercontent.com")
    else {
      message = "Select the Desktop app OAuth client JSON downloaded from Google Cloud."
      return
    }
    disconnect()
    let id = sessionID
    connecting = true
    message = "Finish authorization in your browser."
    authTask = Task {
      defer { if id == sessionID { connecting = false } }
      do {
        let verifier = UUID().uuidString + UUID().uuidString
        var port: UInt16 = 0
        let code = try await authorize(client.client_id, id: id, verifier: verifier, port: &port)
        try Task.checkCancellation()
        var form = URLComponents()
        var values = [
          "client_id": client.client_id, "code": code, "code_verifier": verifier,
          "redirect_uri": "http://127.0.0.1:\(port)/callback", "grant_type": "authorization_code",
        ]
        values["client_secret"] = client.client_secret
        form.queryItems = values.map { .init(name: $0.key, value: $0.value) }
        var exchange = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        exchange.httpMethod = "POST"
        exchange.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        exchange.httpBody = Data(
          (form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (bytes, response) = try await session.data(for: exchange)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
          let info = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          let access = info["access_token"] as? String,
          (info["scope"] as? String)?.split(separator: " ").contains(
            "https://www.googleapis.com/auth/gmail.send") == true
        else {
          throw SandError(
            "Google didn’t grant Gmail sending access. Check the desktop client and permissions.")
        }
        var user = URLRequest(url: URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!)
        user.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
        let (details, res) = try await session.data(for: user)
        guard (res as? HTTPURLResponse)?.statusCode == 200,
          let profile = try JSONSerialization.jsonObject(with: details) as? [String: Any],
          let email = profile["email"] as? String, profile["email_verified"] as? Bool == true,
          Letter.validAddress(email)
        else { throw SandError("Couldn’t verify the Gmail sender.") }
        try Task.checkCancellation()
        guard id == sessionID else { return }
        account = email
        token = access
        expires = Date().addingTimeInterval((info["expires_in"] as? Double ?? 3600) - 30)
        message = "Ready to send after your confirmation."
      } catch { if id == sessionID { message = error.localizedDescription } }
    }
  }

  func send(_ letter: Letter, from: String) async throws -> String {
    guard let token, account == from, Date() < expires else {
      throw SandError("Reconnect Gmail in settings before sending.")
    }
    var request = URLRequest(
      url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/send")!)
    request.httpMethod = "POST"
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "raw": try letter.mime(from: from).web64
    ])
    let (bytes, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let result = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
      let id = result["id"] as? String, !id.isEmpty
    else { throw SandError("Google did not confirm sending. Check Sent before trying again.") }
    return id
  }
}
