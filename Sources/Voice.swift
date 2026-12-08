import AVFoundation

/// Speaks replies aloud on the Mac's audio output, and reports when it has finished.
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
  private let synth = AVSpeechSynthesizer()

  override init() {
    super.init()
    synth.delegate = self
  }

  struct Choice: Hashable { let id: String; let label: String }

  /// Installed English voices, best quality first. Novelty and older Eloquence voices are left out because they sound robotic.
  static func choices() -> [Choice] {
    AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language.hasPrefix("en") && !$0.identifier.contains("eloquence") && !$0.identifier.contains("speech.synthesis.voice") }
      .sorted { ($0.quality.rawValue, $0.language == "en-US" ? 1 : 0) > ($1.quality.rawValue, $1.language == "en-US" ? 1 : 0) }
      .map { v in
        let quality = v.quality == .premium ? " (Premium)" : v.quality == .enhanced ? " (Enhanced)" : ""
        return Choice(id: v.identifier, label: "\(v.name)\(quality), \(v.language)")
      }
  }

  static func voice(_ id: String) -> AVSpeechSynthesisVoice? {
    AVSpeechSynthesisVoice(identifier: id) ?? choices().first.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) }
  }

  private var onDone: (() -> Void)?
  private var doneToken = 0

  /// Speaks and calls `done` once, when speech ends or after a fallback based on the text length.
  func say(_ text: String, voiceName: String, pitch: Float, done: @escaping () -> Void) {
    onDone = nil
    synth.stopSpeaking(at: .immediate)
    doneToken += 1
    let token = doneToken
    onDone = done
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(text.count) * 0.09 + 3) { [weak self] in
      guard let self, self.doneToken == token else { return }
      self.finish()
    }
    let u = AVSpeechUtterance(string: text)
    u.voice = Self.voice(voiceName) ?? AVSpeechSynthesisVoice(language: "en-US")
    u.rate = AVSpeechUtteranceDefaultSpeechRate
    u.pitchMultiplier = min(max(pitch, 0.8), 1.6)
    u.preUtteranceDelay = 0.15
    synth.speak(u)
  }

  func stop() {
    onDone = nil
    doneToken += 1
    synth.stopSpeaking(at: .immediate)
  }

  private func finish() {
    doneToken += 1
    let done = onDone
    onDone = nil
    done?()
  }

  func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.finish() }
  }
}
