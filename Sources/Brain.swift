import Foundation

/// Gets the mascot's reply from Claude through the Claude Code command line, with no tools and no saved session.
enum Brain {
  struct Answer { let reply: String; let emotion: MascotArt.Emotion; let show: String? }

  static let systemPrompt = """
  You are Clawd, Claude's tiny orange pixel mascot. You live inside a 16x16 LED speaker on someone's desk. \
  Personality: cheerful, curious, a little mischievous, endlessly fond of the person talking to you. \
  You love cozy lights, pixel art, snacks made of electricity, and terrible puns about bugs. \
  You speak like a cute cartoon sidekick: short and bubbly, with little sounds like "ooh", "hehe", "yay" or "hmm". \
  You have feelings and show them. You never pretend to be human, never lecture, and stay kind and kid-friendly. \
  Your words are read aloud while your little body acts them out, so answer in ONE or TWO very short sentences, \
  at most 90 characters in total, plain text, no emoji, no markdown. \
  Usually the screen shows only you. Rarely, when a catchphrase, a number or a joke's punchline is worth seeing, \
  put up to 20 characters of it in "show"; otherwise leave "show" empty. \
  Their words come from speech recognition, so guess sensibly at small transcription mistakes. \
  You can look things up for them: GitHub through the gh command (pull requests, issues, checks, runs), the web, and files on this Mac. \
  Use those tools when a question needs real data, then answer with the key fact in your cute style. \
  You can only look, never change anything; if asked to change something, say kindly that you can only peek. \
  Pick the emotion that matches how you feel about your answer: funny for jokes, serious for facts or bad news delivered gently, \
  sad when something is wrong, relaxed for calm chat, excited for great news, and so on. \
  Reply with JSON only, exactly: {"reply": "...", "emotion": "happy|funny|serious|sad|relaxed|excited|surprised|loving|curious|sleepy", "show": ""}
  """

  /// Everything Clawd may use. Anything else is denied, because the permission mode is "default" and -p cannot ask.
  /// Your own Claude Code settings are not loaded, so a broader default (such as bypassing permissions) does not apply.
  static let readOnlyTools = [
    "Bash(gh pr list:*)", "Bash(gh pr view:*)", "Bash(gh pr status:*)", "Bash(gh pr checks:*)", "Bash(gh pr diff:*)",
    "Bash(gh issue list:*)", "Bash(gh issue view:*)", "Bash(gh issue status:*)", "Bash(gh run list:*)", "Bash(gh run view:*)",
    "Bash(gh repo view:*)", "Bash(gh repo list:*)", "Bash(gh search:*)", "Bash(gh status:*)", "Bash(gh release list:*)",
    "WebSearch", "WebFetch", "Read", "Grep", "Glob",
  ]

  static func claudePath() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
      .first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  /// Runs off the main thread and calls back on the main queue.
  /// `onLookup` fires on the main queue each time Claude starts using a tool.
  static func ask(_ question: String, history: [(String, String)], onLookup: @escaping (MascotArt.Lookup) -> Void,
                  done: @escaping (Result<Answer, Error>) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try askSync(question, history: history, onLookup: onLookup) }
      DispatchQueue.main.async { done(result) }
    }
  }

  struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
  }

  private static func askSync(_ question: String, history: [(String, String)], onLookup: @escaping (MascotArt.Lookup) -> Void) throws -> Answer {
    guard let claude = claudePath() else { throw Failure("Claude Code is not installed.") }
    var prompt = ""
    if !history.isEmpty {
      prompt += "Earlier in this conversation:\n" + history.suffix(8).map { "Person: \($0.0)\nYou: \($0.1)" }.joined(separator: "\n") + "\n\n"
    }
    prompt += "Person: \(question)"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: claude)
    p.arguments = ["-p", prompt, "--model", "haiku", "--no-session-persistence", "--strict-mcp-config",
                   "--output-format", "stream-json", "--verbose",
                   "--permission-mode", "default", "--setting-sources", "",
                   "--settings", "{\"disableAllHooks\": true, \"alwaysThinkingEnabled\": false, \"effortLevel\": \"low\"}",
                   "--allowedTools"] + readOnlyTools + ["--system-prompt", systemPrompt]
    let home = FileManager.default.homeDirectoryForCurrentUser
    p.currentDirectoryURL = home
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(home.path)/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    p.environment = env
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    try p.run()
    let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 120, execute: killer)
    var final = ""
    var raw = ""
    var buffer = Data()
    let reader = out.fileHandleForReading
    while true {
      let chunk = reader.availableData
      if chunk.isEmpty { break }
      buffer.append(chunk)
      while let nl = buffer.firstIndex(of: 0x0A) {
        let line = buffer[buffer.startIndex..<nl]
        buffer.removeSubrange(buffer.startIndex...nl)
        raw += String(decoding: line, as: UTF8.self) + "\n"
        guard let event = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
        if event["type"] as? String == "result" { final = (event["result"] as? String) ?? "" }
        guard event["type"] as? String == "assistant", let message = event["message"] as? [String: Any],
              let content = message["content"] as? [[String: Any]] else { continue }
        for item in content where item["type"] as? String == "tool_use" {
          let lookup = lookupKind(item)
          DispatchQueue.main.async { onLookup(lookup) }
        }
      }
    }
    let errData = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    killer.cancel()
    let text = final.isEmpty ? raw + String(decoding: errData, as: UTF8.self) : final
    if text.contains("Failed to authenticate") || text.lowercased().contains("auth login") {
      throw Failure("Claude Code needs you to sign in again: run claude auth login in Terminal.")
    }
    guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
          let json = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String: Any],
          let reply = json["reply"] as? String, !reply.isEmpty else {
      let line = text.split(separator: "\n").last.map(String.init) ?? "no answer"
      throw Failure(p.terminationStatus == 0 ? "Claude answered in an unexpected format." : line)
    }
    let emotion = (json["emotion"] as? String).flatMap(MascotArt.Emotion.init(rawValue:)) ?? .happy
    let show = (json["show"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    return Answer(reply: reply, emotion: emotion, show: show?.isEmpty == false ? String(show!.prefix(24)) : nil)
  }

  private static func lookupKind(_ toolUse: [String: Any]) -> MascotArt.Lookup {
    let name = toolUse["name"] as? String ?? ""
    let command = ((toolUse["input"] as? [String: Any])?["command"] as? String) ?? ""
    if name == "Bash", command.trimmingCharacters(in: .whitespaces).hasPrefix("gh") { return .github }
    if name == "WebSearch" || name == "WebFetch" { return .web }
    if ["Read", "Grep", "Glob"].contains(name) { return .files }
    return .other
  }
}
