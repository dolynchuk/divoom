import AVFoundation
import CoreAudio
import CoreMedia
import Speech

/// Conversation listener built on SpeechAnalyzer: one continuous on-device session for the whole conversation,
/// a transcriber for words and a speech detector for voice activity.
/// A turn starts once at least `minimumWords` are heard and ends after `silenceToEnd` seconds without new words or speech.
final class Listener {
  enum Mic: String, CaseIterable, Identifiable {
    case mac, timebox
    var id: String { rawValue }
    var title: String { self == .mac ? "Mac microphone (best quality)" : "Timebox microphone" }
  }

  var onPartial: (String) -> Void = { _ in }
  var onUtterance: (String) -> Void = { _ in }
  var onLevel: (Float) -> Void = { _ in }
  var onSpeech: () -> Void = {}
  var onStatus: (String) -> Void = { _ in }
  var onDevice: (String) -> Void = { _ in }
  var onError: (String) -> Void = { _ in }

  var silenceToEnd: TimeInterval = 2.0
  var minimumWords = 2

  private let engine = AVAudioEngine()
  private var analyzer: SpeechAnalyzer?
  private var input: AsyncStream<AnalyzerInput>.Continuation?
  private var analyzerFormat: AVAudioFormat?
  private var converter: AVAudioConverter?
  private var tasks: [Task<Void, Never>] = []
  private var mic = Mic.mac
  private var configObserver: NSObjectProtocol?
  private var endTimer: Timer?
  private let gate = NSLock()
  private var feeding = false

  private var finalized = ""
  private var volatile = ""
  private var shown = ""
  private var lastWords = Date.distantPast
  private var lastSpeech = Date.distantPast
  private var ignoreUntil = Date.distantPast
  private var ending = false
  private var suspended = false

  struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
  }

  /// Asks for microphone access. Calls back on the main queue with an error message, or nil.
  static func authorize(_ done: @escaping (String?) -> Void) {
    AVCaptureDevice.requestAccess(for: .audio) { granted in
      DispatchQueue.main.async { done(granted ? nil : "Microphone access is not allowed. Turn it on for Divoom Control in System Settings > Privacy & Security > Microphone.") }
    }
  }

  func start(locale: String, mic: Mic, vocabulary: [String]) {
    self.mic = mic
    Task { @MainActor in
      do {
        try await setUp(locale: locale, vocabulary: vocabulary)
      } catch {
        onError("\(error)")
      }
    }
  }

  @MainActor private func setUp(locale id: String, vocabulary: [String]) async throws {
    guard SpeechTranscriber.isAvailable else { throw Failure("On-device speech transcription is not available on this Mac.") }
    guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) else {
      throw Failure("There is no on-device speech model for \(id).")
    }
    let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
    let detector = SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: true)
    let modules: [any SpeechModule] = [transcriber, detector]
    if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
      onStatus("Downloading the on-device speech model…")
      try await request.downloadAndInstall()
    }
    onStatus("Starting…")
    let analyzer = SpeechAnalyzer(modules: modules)
    let context = AnalysisContext()
    context.contextualStrings = [.general: vocabulary]
    try await analyzer.setContext(context)
    analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules)
    try await analyzer.prepareToAnalyze(in: analyzerFormat)
    let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(64))
    input = continuation
    self.analyzer = analyzer

    tasks.append(Task { @MainActor [weak self] in
      do {
        for try await result in transcriber.results { self?.handle(String(result.text.characters), final: result.isFinal) }
      } catch {
        self?.onError("Speech recognition stopped: \(error.localizedDescription)")
      }
    })
    tasks.append(Task { @MainActor [weak self] in
      do {
        for try await result in detector.results where result.speechDetected { self?.speechDetected() }
      } catch {}
    })
    try await analyzer.start(inputSequence: stream)
    try startEngine()
    configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
      guard let self, !(self.suspended && self.mic == .timebox) else { return }
      try? self.startEngine()
    }
    endTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.checkEnd() }
    setFeeding(true)
    onStatus("")
  }

  private func startEngine() throws {
    if engine.isRunning { engine.stop() }
    engine.inputNode.removeTap(onBus: 0)
    var name = "Default input"
    let wanted = mic == .timebox ? Self.inputDevice(matching: "timebox") : (Self.inputDevice(matching: "macbook") ?? Self.inputDevice(matching: "built-in"))
    if let (id, deviceName) = wanted, let unit = engine.inputNode.audioUnit {
      var device = id
      if AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr {
        name = deviceName
      }
    }
    let node = engine.inputNode
    let format = node.inputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0, let target = analyzerFormat else { throw Failure("The microphone reports no audio format.") }
    converter = AVAudioConverter(from: format, to: target)
    node.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
      guard let self else { return }
      if let data = buffer.floatChannelData?[0] {
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(max(n, 1)))
        DispatchQueue.main.async { self.onLevel(rms) }
      }
      guard self.isFeeding, let converted = self.convert(buffer) else { return }
      self.input?.yield(AnalyzerInput(buffer: converted))
    }
    engine.prepare()
    try engine.start()
    onDevice(name)
  }

  private var isFeeding: Bool {
    gate.lock(); defer { gate.unlock() }
    return feeding
  }

  private func setFeeding(_ on: Bool) {
    gate.lock(); feeding = on; gate.unlock()
  }

  private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    guard let converter, let target = analyzerFormat else { return nil }
    if buffer.format == target { return buffer }
    let ratio = target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
    guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
    var supplied = false
    var error: NSError?
    converter.convert(to: out, error: &error) { _, status in
      if supplied { status.pointee = .noDataNow; return nil }
      supplied = true
      status.pointee = .haveData
      return buffer
    }
    return error == nil && out.frameLength > 0 ? out : nil
  }

  // MARK: Turns

  private var heard: String {
    [finalized, volatile].filter { !$0.isEmpty }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func words(_ text: String) -> Int {
    text.split { $0.isWhitespace || ($0.isPunctuation && $0 != "'") }.count
  }

  private func handle(_ text: String, final: Bool) {
    guard !suspended, Date() >= ignoreUntil else { return }
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if final {
      if !clean.isEmpty { finalized = finalized.isEmpty ? clean : finalized + " " + clean }
      volatile = ""
    } else {
      volatile = clean
    }
    let now = heard
    guard now != shown else { return }
    shown = now
    lastWords = Date()
    if !now.isEmpty { onPartial(now) }
  }

  private func speechDetected() {
    guard !suspended, Date() >= ignoreUntil else { return }
    lastSpeech = Date()
    onSpeech()
  }

  private func checkEnd() {
    guard !suspended, !ending, !heard.isEmpty else { return }
    let now = Date()
    let sinceWords = now.timeIntervalSince(lastWords)
    let detectorSilent = lastSpeech == .distantPast
    let quiet = detectorSilent || now.timeIntervalSince(lastSpeech) >= 1.0 || sinceWords >= silenceToEnd + 2
    guard sinceWords >= silenceToEnd, quiet else { return }
    guard words(heard) >= minimumWords else { resetTurn(); return }
    ending = true
    Task { @MainActor [weak self] in
      guard let self else { return }
      let before = self.heard
      try? await self.analyzer?.finalize(through: nil)
      try? await Task.sleep(nanoseconds: 600_000_000)
      let after = self.heard
      let text = after.count >= before.count ? after : before
      self.resetTurn()
      self.ending = false
      if !text.isEmpty, !self.suspended { self.onUtterance(text) }
    }
  }

  private func resetTurn() {
    finalized = ""
    volatile = ""
    shown = ""
    lastWords = .distantPast
  }

  /// Stops listening while Clawd answers. With the Timebox mic the input closes, so the speaker leaves hands-free mode.
  func suspend() {
    guard !suspended else { return }
    suspended = true
    setFeeding(false)
    resetTurn()
    if mic == .timebox, engine.isRunning { engine.stop() }
  }

  func resume() {
    guard suspended else { return }
    resetTurn()
    ignoreUntil = Date().addingTimeInterval(0.4)
    if mic == .timebox { try? startEngine() }
    suspended = false
    setFeeding(true)
  }

  func stop() {
    setFeeding(false)
    endTimer?.invalidate()
    tasks.forEach { $0.cancel() }
    tasks = []
    input?.finish()
    input = nil
    if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
    analyzer = nil
    if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
    configObserver = nil
    if engine.isRunning { engine.stop() }
    engine.inputNode.removeTap(onBus: 0)
  }

  var timing: String {
    String(format: "words %.1fs ago, speech %.1fs ago", Date().timeIntervalSince(lastWords), Date().timeIntervalSince(lastSpeech))
  }

  /// Finds an audio input device whose name contains `needle`, case-insensitively.
  static func inputDevice(matching needle: String) -> (AudioDeviceID, String)? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return nil }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return nil }
    for id in ids {
      var nameAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      var name: Unmanaged<CFString>?
      var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
      guard AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, &name) == noErr, let cf = name?.takeRetainedValue() else { continue }
      let deviceName = cf as String
      guard deviceName.lowercased().contains(needle) else { continue }
      var cfgAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
      var cfgSize: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(id, &cfgAddr, 0, nil, &cfgSize) == noErr, cfgSize > 0 else { continue }
      let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(cfgSize), alignment: 16)
      defer { raw.deallocate() }
      guard AudioObjectGetPropertyData(id, &cfgAddr, 0, nil, &cfgSize, raw) == noErr else { continue }
      let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
      if list.reduce(0, { $0 + Int($1.mNumberChannels) }) > 0 { return (id, deviceName) }
    }
    return nil
  }
}
