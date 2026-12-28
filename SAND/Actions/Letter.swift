import Foundation

struct Letter: Equatable {
  var to: String
  var subject: String
  var body: String
  static let addressPattern = #"[A-Za-z0-9_+.'%-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+"#
  static func validAddress(_ address: String) -> Bool {
    address.count <= 254 && !address.contains("..")
      && address.range(of: "^" + addressPattern + "$", options: .regularExpression) != nil
      && !address.contains(where: \.isWhitespace)
  }
  var valid: Bool {
    Self.validAddress(to) && !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && subject.count <= 120 && subject.rangeOfCharacter(from: .controlCharacters) == nil
      && !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && body.count <= 12000
  }
  static func parse(_ request: String) -> Letter? {
    let command = Intent.clean(request)
    let pattern =
      #"(?i)^(?:(?:open|launch|go to)\s+gmail(?:,?\s+(?:and|then|and then))?\s+)?(?:(?:send|write|compose|draft)(?:\s+(?:an?|the))?\s+(?:e-?mail|mail|message)|(?:e-?mail|mail))\s+(?:to\s+)?("#
      + addressPattern + #")(?:\s+(?:about|regarding|saying|that|asking|to|re)|\s*[:,-])?\s*(.*)$"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: command, range: NSRange(command.startIndex..., in: command)),
      let address = Range(match.range(at: 1), in: command),
      let topicRange = Range(match.range(at: 2), in: command)
    else { return nil }
    let to = String(command[address])
    let topic = String(command[topicRange]).trimmingCharacters(
      in: CharacterSet(charactersIn: " .?"))
    guard validAddress(to), !topic.contains("@") else { return nil }
    let normalized = topic.lowercased().replacingOccurrences(of: "reshedul", with: "reschedul")
    if normalized.contains("meeting") && normalized.contains("reschedul") {
      let basic = [
        "reschedule our meeting", "rescheduling our meeting", "rescheduling the meeting",
        "reschedule the meeting", "rescheduling a meeting", "reschedule a meeting",
      ]
      if basic.contains(normalized) {
        return Letter(
          to: to, subject: "Rescheduling our meeting",
          body:
            "Hi,\n\nCould we reschedule our meeting? Please let me know a couple of times that work for you, and I’ll confirm one.\n\nThanks!"
        )
      }
    }
    if topic.isEmpty { return Letter(to: to, subject: "", body: "") }
    let title = (topic.prefix(1).uppercased() + topic.dropFirst()).prefix(90)
    return Letter(to: to, subject: String(title), body: "Hi,\n\n\(topic)\n\nThanks!")
  }
  func composeURL() throws -> URL {
    guard valid else { throw SandError("Check the recipient, subject and message.") }
    var c = URLComponents(string: "https://mail.google.com/mail/")!
    c.queryItems = [
      .init(name: "view", value: "cm"), .init(name: "fs", value: "1"), .init(name: "to", value: to),
      .init(name: "su", value: subject), .init(name: "body", value: body),
    ]
    c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let url = c.url, url.absoluteString.count < 8000 else {
      throw SandError("Shorten your message for Gmail in the browser.")
    }
    return url
  }
  func mime(from: String) throws -> Data {
    guard valid, Self.validAddress(from) else {
      throw SandError("Check your sender, recipient, subject and body.")
    }
    // Keep each encoded word under RFC 2047's 75-character limit.
    var words = [String]()
    var segment = Data()
    for scalar in subject.unicodeScalars {
      let bytes = Data(String(scalar).utf8)
      if segment.count + bytes.count > 42 {
        words.append("=?UTF-8?B?" + segment.base64EncodedString() + "?=")
        segment.removeAll()
      }
      segment.append(bytes)
    }
    if !segment.isEmpty { words.append("=?UTF-8?B?" + segment.base64EncodedString() + "?=") }
    let message = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(
      of: "\n", with: "\r\n")
    let encoded = Data(message.utf8).base64EncodedString(options: [
      .lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed,
    ])
    return Data(
      [
        "From: " + from, "To: " + to, "Subject: " + words.joined(separator: "\r\n "),
        "MIME-Version: 1.0",
        "Content-Type: text/plain; charset=utf-8", "Content-Transfer-Encoding: base64", "", encoded,
        "",
      ].joined(separator: "\r\n").utf8)
  }
}
