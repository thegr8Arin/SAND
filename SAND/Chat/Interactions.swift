import Foundation

extension Profile {
  var usesInteractions: Bool {
    guard let url = URL(string: base) else { return false }
    return url.scheme == "https" && url.host?.lowercased() == "generativelanguage.googleapis.com"
      && url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == "v1beta/interactions"
  }
}

/// Google's native SSE stream has thought, tool and answer steps. Show only answer text.
struct InteractionStream {
  private var output = Set<Int>()
  private(set) var done = false
  mutating func read(_ data: Data) throws -> String? {
    guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return nil
    }
    let index = obj["index"] as? Int ?? -1
    switch obj["event_type"] as? String {
    case "step.start":
      if (obj["step"] as? [String: Any])?["type"] as? String == "model_output" {
        output.insert(index)
      }
    case "step.delta":
      guard output.contains(index), let delta = obj["delta"] as? [String: Any],
        delta["type"] as? String == "text"
      else { return nil }
      return delta["text"] as? String
    case "interaction.completed":
      guard (obj["interaction"] as? [String: Any])?["status"] as? String == "completed"
      else { throw SandError("Gemini stopped before it finished the reply.") }
      done = true
    case "error", "interaction.failed":
      throw SandError(
        "Gemini couldn’t complete the request. Check your model, quota and key in AI settings.")
    default: break
    }
    return nil
  }
}

extension Provider {
  static func request(_ profile: Profile, key: String, lines: [Line], instruction: String) throws
    -> URLRequest
  {
    let url = try profile.validate()
    let local = ["localhost", "127.0.0.1", "[::1]"].contains(url.host ?? "")
    let secret = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if secret.isEmpty && !local {
      throw SandError("Add an API key in Settings → AI, then try again.")
    }
    var request = URLRequest(url: url, timeoutInterval: 75)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    let turns = lines.filter(\.context).suffix(13).drop(while: { $0.role != "user" })
    var payload: [String: Any] = [
      "model": profile.model.trimmingCharacters(in: .whitespacesAndNewlines), "stream": true,
    ]
    if profile.usesInteractions {
      request.setValue(secret, forHTTPHeaderField: "x-goog-api-key")
      request.setValue("2026-05-20", forHTTPHeaderField: "Api-Revision")
      payload["store"] = false
      payload["system_instruction"] = instruction
      if turns.count == 1 {
        payload["input"] = turns.first?.text
      } else {
        payload["input"] = turns.map { line -> [String: Any] in
          [
            "type": line.role == "user" ? "user_input" : "model_output",
            "content": [["type": "text", "text": line.text]],
          ]
        }
      }
    } else {
      if !secret.isEmpty {
        request.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization")
      }
      payload["messages"] =
        [["role": "system", "content": instruction]]
        + turns.map { ["role": $0.role, "content": $0.text] }
      if url.host == "api.anthropic.com" { payload["max_tokens"] = 2048 }
    }
    request.httpBody = try JSONSerialization.data(withJSONObject: payload)
    return request
  }
}
