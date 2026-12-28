import Foundation

enum TaskPlanner {
  static func canSuggest(_ request: String) -> Bool {
    let input = Intent.clean(request).lowercased()
    let negative = #"\b(don['’]?t|do not|never|must not|shouldn['’]?t|should not)\b"#
    let question =
      #"^(?:how|why|where|whether|what|which|when|who|is|are|could i|should i|do i|do you|does|if|imagine|suppose|explain|tell me|describe|quote)\b"#
    return !input.hasPrefix("\"") && !input.hasPrefix("“") && !input.hasPrefix("'")
      && input.range(of: negative, options: .regularExpression) == nil
      && input.range(of: question, options: .regularExpression) == nil
  }
  static func wantsPlan(_ request: String) -> Bool {
    let input = Intent.clean(request).lowercased()
    return canSuggest(request)
      && [
        "do ", "task ", "open ", "launch ", "go to ", "bring ", "take ", "find ", "get ", "show ",
        "pull up ", "start ", "create ", "add ", "click ", "select ", "press ", "scroll ", "type ",
        "navigate ", "move ", "search ", "look up ", "switch ", "visit ",
      ].contains { input.hasPrefix($0) }
      && !input.contains("@")
  }
}

/// Explicitly named, user-installed Mac shortcuts extend SAND without executing model-generated shell code.
final class ShortcutRun: @unchecked Sendable {
  private let lock = NSLock()
  private var active: Process?
  private var cancelled = false
  private func stop() {
    lock.lock()
    defer { lock.unlock() }
    cancelled = true
    if let p = active, p.isRunning { p.terminate() }
  }
  private func execute(_ arguments: [String], capture: Bool) throws -> String {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
    proc.arguments = arguments
    let output = Pipe()
    if capture { proc.standardOutput = output } else { proc.standardOutput = FileHandle.nullDevice }
    proc.standardInput = FileHandle.nullDevice
    proc.standardError = FileHandle.nullDevice
    try lock.withLock {
      if cancelled { throw CancellationError() }
      try proc.run()
      active = proc
    }
    let bytes = capture ? output.fileHandleForReading.readDataToEndOfFile() : Data()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
      throw SandError(
        "Shortcuts didn’t finish. Check the shortcut and its permissions in Shortcuts.")
    }
    return String(decoding: bytes, as: UTF8.self)
  }
  func run(_ name: String) async throws {
    try await withTaskCancellationHandler {
      try await Task.detached {
        let names = try self.execute(["list"], capture: true).components(separatedBy: .newlines)
        guard let match = names.first(where: { $0.lowercased() == name.lowercased() }),
          names.filter({ $0.lowercased() == name.lowercased() }).count == 1,
          !match.hasPrefix("-"), !match.isEmpty
        else {
          throw SandError("I need the exact name of a unique shortcut in your Shortcuts library.")
        }
        _ = try self.execute(["run", match], capture: false)
      }.value
    } onCancel: {
      self.stop()
    }
  }
}
