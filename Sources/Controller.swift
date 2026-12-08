import AppKit
import Combine
import MediaPlayer

enum Mode: String, CaseIterable, Identifiable {
  case clock, light, effects, visualizer, draw, text, video, score, gallery, shows, spotify, tv, talk, mascot, claude
  var id: String { rawValue }

  /// Sidebar groups, in order.
  static let groups: [(title: String, modes: [Mode])] = [
    ("Display", [.clock, .light, .text, .draw, .score]),
    ("Animations", [.effects, .visualizer, .gallery, .video]),
    ("Shows", [.tv, .shows, .spotify]),
    ("Claude", [.talk, .mascot, .claude]),
  ]

  var title: String {
    switch self {
    case .clock: "Clock"
    case .light: "Light"
    case .effects: "Effects"
    case .visualizer: "Visualizer"
    case .draw: "Draw"
    case .text: "Text"
    case .video: "YouTube"
    case .score: "Scoreboard"
    case .gallery: "On the device"
    case .shows: "Saved shows"
    case .spotify: "Dance to Spotify"
    case .tv: "Scene channel"
    case .talk: "Talk to Claude"
    case .mascot: "Claude mascot"
    case .claude: "Claude Code status"
    }
  }

  var subtitle: String {
    switch self {
    case .clock: "Pick a clock face and color."
    case .light: "Use the display as a mood light."
    case .effects: "Animated effects built into the Timebox."
    case .visualizer: "Built-in animations that move with sound."
    case .draw: "Paint 16 × 16 pixels, or drop in an image or GIF."
    case .text: "Scroll a message across the display."
    case .video: "Play a YouTube video in 16 × 16."
    case .score: "Keep score for two teams."
    case .gallery: "Animations stored on the Timebox itself."
    case .shows: "Every show sent to the display, with its music. Pick one to play it again."
    case .tv: "Describe a place or a story. Claude films it as a channel of short scenes, each a different shot."
    case .spotify: "Play Spotify and let a saved show dance to it. The app listens to the Spotify app's sound on this Mac to find the beats; nothing is recorded."
    case .talk: "Speak to the mascot. Speech is recognized on this Mac; Claude answers with a mood and a few words."
    case .mascot: "A 45-second show: Claude waves, types, dances, naps, calls agents and counts today's tokens."
    case .claude: "Show what Claude Code is doing, live, while the display is idle."
    }
  }

  var icon: String {
    switch self {
    case .clock: "clock"
    case .light: "lightbulb"
    case .effects: "sparkles"
    case .visualizer: "waveform"
    case .draw: "paintbrush.pointed"
    case .text: "textformat"
    case .video: "play.rectangle"
    case .score: "sportscourt"
    case .gallery: "photo.on.rectangle"
    case .shows: "square.stack.3d.up"
    case .spotify: "music.note.list"
    case .tv: "tv"
    case .talk: "mic"
    case .mascot: "figure.wave"
    case .claude: "asterisk"
    }
  }
}

enum ClaudeState: String, CaseIterable, Identifiable {
  case working, agents, waiting, done, idle
  var id: String { rawValue }
  var title: String {
    switch self {
    case .working: "Working"
    case .agents: "Agents"
    case .waiting: "Needs you"
    case .done: "Done"
    case .idle: "Idle"
    }
  }
  var detail: String {
    switch self {
    case .working: "Types on a laptop while Claude thinks and runs tools."
    case .agents: "Calls out, then one little Claude runs across per subagent."
    case .waiting: "Waves and flashes when Claude asks for permission."
    case .done: "Jumps for joy when Claude finishes."
    case .idle: "Dozes off when the session ends."
    }
  }
}

final class Controller: ObservableObject {
  static let shared = Controller()

  @Published var connected = false
  @Published var status = "Disconnected"
  @Published var current: Mode?
  @Published var brightness: Double = 60
  @Published var volume: Double = 8

  @Published var clockStyle = 0
  @Published var clockColor = RGB.white
  @Published var clockWeather = false
  @Published var clockTemp = false
  @Published var clockCalendar = false
  @Published var clock24h = true

  @Published var lightColor = RGB(255, 150, 60)
  @Published var lightMode = 0
  @Published var effect = 0
  @Published var visualizer = 0
  @Published var red = 0
  @Published var blue = 0
  @Published var canvas = [RGB](repeating: .black, count: 256)
  @Published var text = "Hello from Divoom"
  @Published var textColor = RGB(255, 200, 80)
  @Published var textBackground = RGB.black
  @Published var textSpeed: Double = 22
  @Published var textLarge = false
  @Published var textRainbow = false

  @Published var claudeEnabled = UserDefaults.standard.object(forKey: "claudeEnabled") as? Bool ?? true {
    didSet { UserDefaults.standard.set(claudeEnabled, forKey: "claudeEnabled") }
  }
  @Published var claudeReturnToClock = UserDefaults.standard.object(forKey: "claudeReturnToClock") as? Bool ?? true {
    didSet { UserDefaults.standard.set(claudeReturnToClock, forKey: "claudeReturnToClock") }
  }
  @Published var claudeState: ClaudeState?
  @Published var claudeMascotStyle = UserDefaults.standard.object(forKey: "claudeMascotStyle") as? Bool ?? true {
    didSet { UserDefaults.standard.set(claudeMascotStyle, forKey: "claudeMascotStyle"); refreshClaude() }
  }
  @Published var showTokens = UserDefaults.standard.object(forKey: "showTokens") as? Bool ?? true {
    didSet { UserDefaults.standard.set(showTokens, forKey: "showTokens"); refreshClaude() }
  }
  @Published var tokensToday = 0
  enum TalkState: String { case off, muted, listening, hearing, thinking, searching, answering }
  @Published var talkState = TalkState.off
  @Published var talkHeard = ""
  @Published var talkReply = ""
  @Published var talkEmotion: MascotArt.Emotion?
  @Published var talkError = ""
  @Published var talkLevel: Float = 0
  @Published var talkDevice = ""
  @Published var talkLog: [(question: String, answer: String)] = []
  @Published var talkWakeWord = UserDefaults.standard.object(forKey: "talkWakeWord") as? Bool ?? true {
    didSet { UserDefaults.standard.set(talkWakeWord, forKey: "talkWakeWord") }
  }
  @Published var talkSpeak = UserDefaults.standard.object(forKey: "talkSpeak") as? Bool ?? true {
    didSet { UserDefaults.standard.set(talkSpeak, forKey: "talkSpeak") }
  }
  @Published var talkLocale = UserDefaults.standard.string(forKey: "talkLocale") ?? "en-US" {
    didSet { UserDefaults.standard.set(talkLocale, forKey: "talkLocale") }
  }
  @Published var talkVoice = UserDefaults.standard.string(forKey: "talkVoiceID") ?? Voice.choices().first?.id ?? "" {
    didSet { UserDefaults.standard.set(talkVoice, forKey: "talkVoiceID") }
  }
  @Published var talkPitch = UserDefaults.standard.object(forKey: "talkVoicePitch") as? Double ?? 1.1 {
    didSet { UserDefaults.standard.set(talkPitch, forKey: "talkVoicePitch") }
  }
  private var listener: Listener?
  private var followUpUntil = Date.distantPast
  @Published var talkNote = ""
  @Published var talkMic = UserDefaults.standard.string(forKey: "talkMic") ?? Listener.Mic.mac.rawValue {
    didSet {
      UserDefaults.standard.set(talkMic, forKey: "talkMic")
      if talkState != .off { startTalk() }
    }
  }
  private let voice = Voice()
  @Published var videoURL = ""
  @Published var videoSound = false
  @Published var videoLoop = UserDefaults.standard.object(forKey: "videoLoop") as? Bool ?? true {
    didSet { UserDefaults.standard.set(videoLoop, forKey: "videoLoop") }
  }
  @Published var videoVolume: Double = UserDefaults.standard.object(forKey: "videoVolume") as? Double ?? 0.5 {
    didSet { UserDefaults.standard.set(videoVolume, forKey: "videoVolume"); video?.setVolume(Float(videoVolume)) }
  }
  @Published var videoStatus = ""
  private var video: VideoStream?
  private var videoPending: ((Bool, String) -> Void)?
  @Published var shows: [SavedShow] = ShowLibrary.load()
  @Published var playingShow: String?
  @Published var musicVolume: Double = UserDefaults.standard.object(forKey: "musicVolume") as? Double ?? 0.6 {
    didSet { UserDefaults.standard.set(musicVolume, forKey: "musicVolume"); music.setVolume(Float(musicVolume)) }
  }
  private let music = MusicPlayer()
  @Published var reacting = false
  private(set) var beatsSeen = 0
  private var reactTimer: Timer?
  private var baseFrame = [RGB](repeating: .black, count: 256)
  private var lastSent: [RGB] = []
  private var sparkles: [(index: Int, color: RGB, until: Date)] = []
  @Published var activeAgents = 0
  private var mainStopped = false
  private var lastAgentEvent = Date.distantPast

  private var link: DivoomLink?
  private var queue: [[UInt8]] = []
  private var connecting = false
  private var animation: Timer?
  private var revert: DispatchWorkItem?

  private var address: String? {
    get { UserDefaults.standard.string(forKey: "address") }
    set { UserDefaults.standard.set(newValue, forKey: "address") }
  }

  // MARK: Connection

  func connect() {
    if connected || connecting { return }
    connecting = true
    guard let address else {
      status = "Searching…"
      DivoomLink.findEvo { [weak self] addr in
        guard let self else { return }
        self.connecting = false
        guard let addr else { self.status = "Timebox Evo not found"; self.queue = []; return }
        self.address = addr
        self.connect()
      }
      return
    }
    status = "Connecting…"
    let link = DivoomLink(address: address)
    link.onLog = { print($0) }
    link.onReceive = { [weak self] bytes in self?.received(bytes) }
    link.onState = { [weak self] ok in
      self?.connected = ok
      self?.status = ok ? "Connected" : "Disconnected"
    }
    self.link = link
    link.connect { [weak self] ok in
      guard let self else { return }
      self.connecting = false
      if !ok { self.status = "Connection failed"; self.queue = []; return }
      self.send(Evo.dateTime())
      let pending = self.queue
      self.queue = []
      pending.forEach { self.link?.send($0) }
    }
  }

  /// The most recent messages from the speaker, newest last, for working out what its buttons send.
  private(set) var recentReceived: [String] = []

  private func received(_ bytes: [UInt8]) {
    let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
    recentReceived.append("\(stamp) \(bytes.map { String(format: "%02x", $0) }.joined())")
    if recentReceived.count > 40 { recentReceived.removeFirst(recentReceived.count - 40) }
  }

  func disconnect() { stopAnimation(); link?.close(); link = nil; queue = [] }
  func forgetDevice() { disconnect(); address = nil }
  func setAddress(_ value: String) { disconnect(); address = value; connect() }

  func send(_ payload: [UInt8]) {
    guard let link, link.isOpen else {
      queue.append(payload)
      if queue.count > 20 { queue.removeFirst(queue.count - 20) }
      connect()
      return
    }
    link.send(payload)
  }

  // MARK: Levels

  func setBrightness(_ v: Int) { brightness = Double(v); send(Evo.brightness(v)) }
  func setVolume(_ v: Int) { volume = Double(v); send(Evo.volume(v)) }
  func turnOff() { setBrightness(0) }

  // MARK: Display modes

  func showClock() {
    takeOver(.clock)
    send(Evo.clock(style: clockStyle, color: clockColor, weather: clockWeather, temp: clockTemp, calendar: clockCalendar, h24: clock24h))
  }

  func showLight() {
    takeOver(.light)
    send(Evo.light(color: lightColor, brightness: Int(brightness), mode: lightMode))
  }

  func showEffect(_ i: Int) { effect = i; takeOver(.effects); send(Evo.effects(i)) }
  func showVisualizer(_ i: Int) { visualizer = i; takeOver(.visualizer); send(Evo.visualizer(i)) }
  func showScore() { takeOver(.score); send(Evo.scoreboard(red: red, blue: blue)) }
  func showCanvas() { takeOver(.draw); send(Evo.image(canvas)) }
  func showGallery() { takeOver(.gallery); send(Evo.cloud) }
  func showCustomAnimations() { takeOver(.gallery); send(Evo.customAnimation) }

  func showImage(url: URL) -> Bool {
    guard let clip = Media.clip(fromImageAt: url) else { return false }
    canvas = clip.frames[0]
    if clip.frames.count == 1 { showCanvas(); return true }
    takeOver(.draw)
    play(clip)
    return true
  }

  func showText() {
    takeOver(.text)
    play(Media.marquee(text, color: textColor, background: textBackground, speed: textSpeed, large: textLarge, rainbow: textRainbow))
  }

  private static let mascotScenes: (main: Clip, goodbye: Clip)? = {
    guard let url = Bundle.main.url(forResource: "claude-says-hi", withExtension: "json"),
          let data = try? Data(contentsOf: url),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let scenes = json["scenes"] as? [[String: Any]], scenes.count == 2,
          let main = try? Sequence.build(["palette": json["palette"] ?? [:], "scenes": [scenes[0]]]),
          let goodbye = try? Sequence.build(["palette": json["palette"] ?? [:], "scenes": [scenes[1]]]) else { return nil }
    return (main, goodbye)
  }()

  /// The bundled show with live scenes spliced in before the goodbye: calling agents, a stampede and today's tokens.
  var mascotClip: Clip? {
    guard let s = Self.mascotScenes else { return nil }
    let live = [MascotArt.calling(), MascotArt.stampede(count: 9, topLane: true), MascotArt.tokenReport(tokens: tokensToday)]
    var clip = s.main
    for part in live + [s.goodbye] {
      clip.frames += part.frames
      clip.delays += part.delays
    }
    clip.loop = true
    return clip
  }

  func showMascot() {
    guard let clip = mascotClip else { return }
    takeOver(.mascot)
    canvas = clip.frames[0]
    play(clip)
  }

  /// Plays frames that arrive over the API or MCP. Shown under the Draw page.
  func showClip(_ clip: Clip, music url: URL? = nil, react: Bool = true, style: ReactStyle = ReactStyle(nil), show: [String: Any]? = nil) {
    takeOver(.draw)
    canvas = clip.frames[0]
    play(clip)
    if let url, music.play(url, loop: clip.loop, volume: Float(musicVolume)), react { startReacting(url, style: style, show: show) }
  }

  // MARK: Reacting to music

  /// How a show moves with the music. Pixels of `bounce` colours hop on kicks; `sway` colours lean on snares;
  /// `glow` colours brighten with a band; `particles` fall or rise over the black background as a band gets louder.
  struct ReactStyle {
    struct Particles { var rise: Bool; var color: RGB; var level: String; var density: Double }
    var bounce: Set<RGB> = []
    var sway: Set<RGB> = []
    var glow: [RGB: String] = [:]
    var particles: [Particles] = []
    /// Whether bouncing pixels tremble during a build-up.
    var tremble = true
    /// Draws a 16-bar spectrum over the black background, one bar per column, low notes on the left.
    var eq = false
    init(_ json: Any?) {
      guard let d = json as? [String: Any] else { return }
      bounce = Set((d["bounce"] as? [String] ?? []).compactMap(RGB.init(hex:)))
      sway = Set((d["sway"] as? [String] ?? []).compactMap(RGB.init(hex:)))
      for (hex, name) in d["glow"] as? [String: String] ?? [:] { if let c = RGB(hex: hex) { glow[c] = name } }
      particles = (d["particles"] as? [[String: Any]] ?? []).compactMap { p in
        guard let c = RGB(hex: p["color"] as? String ?? "") else { return nil }
        return Particles(rise: p["kind"] as? String == "rise", color: c, level: p["band"] as? String ?? "high",
                         density: (p["density"] as? NSNumber)?.doubleValue ?? 1)
      }
      tremble = d["tremble"] as? Bool ?? true
      eq = d["eq"] as? Bool ?? false
    }
  }

  private var style = ReactStyle(nil)
  private var reactGeneration = 0
  /// Scene order when a show follows its music: in order, matched to the song's energy, or random.
  enum Director: String { case sequence, match, random }
  private var director = Director.match
  private var sceneClips: [(clip: Clip, energy: Double, onBeat: Bool)] = []
  private var plan: [Int] = []
  private var currentScene = -1
  private var beatFrame = 0
  private(set) var sceneLog: [String] = []
  private var analysis: MusicAnalysis?
  private var scheduledUntil: TimeInterval = -1
  private var pendingHits: [DispatchWorkItem] = []
  private var bounceStart = Date.distantPast
  private var bounceHeightMax = 2.0
  private var swayStart = Date.distantPast
  private var swayDirection = 1
  private var rainbowStart = Date.distantPast
  private(set) var dropsSeen = 0
  /// Band levels of what you hear right now.
  private var levels = Levels.silent
  private var motes: [(x: Int, y: Double, speed: Double, color: RGB, rise: Bool)] = []
  private var lastMoteTick = Date()
  /// Peak marker of each equalizer bar, in rows; it falls back slowly after the bar drops.
  private var eqPeaks = [Double](repeating: 0, count: 16)
  private(set) var audioLatency: TimeInterval = 0
  var audioLatencyPublic: TimeInterval { audioLatency }
  var musicTimePublic: TimeInterval { music.currentTime }
  /// The band levels driving the pictures now, for the sync report.
  var levelsSummary: String {
    (Band.names.indices.map { String(format: "%@ %.2f", Band.names[$0], levels.bands[$0]) } + [String(format: "loud %.2f, build %.2f, tap lag %.0f ms in %d-sample buffers", levels.loud, levels.build, (liveBox?.lag ?? 0) * 1000, liveBox?.frames ?? 0)]).joined(separator: ", ")
  }
  /// Extra delay for the pictures, in milliseconds, to line them up with what you hear.
  @Published var syncOffsetMs: Double = UserDefaults.standard.object(forKey: "syncOffsetMs") as? Double ?? 0 {
    didSet { UserDefaults.standard.set(syncOffsetMs, forKey: "syncOffsetMs"); scheduledUntil = -1; cancelPending() }
  }
  /// Time the Timebox takes to show a frame after the Mac sends it.
  private let displayLatency: TimeInterval = 0.045
  private(set) var analysisSummary = ""
  private(set) var fireLog: [String] = []

  private func startReacting(_ url: URL, style: ReactStyle, show: [String: Any]?) {
    self.style = style
    reactGeneration += 1
    director = Director(rawValue: show?["director"] as? String ?? "") ?? .match
    sceneClips = (try? Sequence.buildScenes(show ?? [:])) ?? []
    plan = []
    currentScene = -1
    sceneLog = []
    reacting = true
    beatsSeen = 0
    dropsSeen = 0
    analysis = nil
    fireLog = []
    scheduledUntil = -1
    audioLatency = MusicPlayer.outputLatency()
    let generation = reactGeneration
    MusicAnalysis.load(url) { [weak self] result in
      guard let self, self.reacting, generation == self.reactGeneration else { return }
      self.analysis = result
      self.makePlan(result)
      self.analysisSummary = String(format: "%.1f BPM, %d beats, %d sections, ", result.bpm, result.beats.count, result.sections.count) + "\(result.kicks.count) kicks, \(result.snares.count) snares, \(result.hats.count) hats, drops at \(result.drops.map { String(format: "%.2f s", $0) }.joined(separator: ", ")), builds at \(result.builds.map { String(format: "%.1f-%.1f s", $0.start, $0.end) }.joined(separator: ", "))"
    }
    reactTimer = Timer(timeInterval: 1.0 / 50, repeats: true) { [weak self] _ in self?.reactTick() }
    RunLoop.main.add(reactTimer!, forMode: .common)
  }

  /// Picks a scene for every section of the song.
  private func makePlan(_ a: MusicAnalysis) {
    guard director != .sequence, sceneClips.count > 1, !a.sections.isEmpty else { plan = []; return }
    var uses = [Int](repeating: 0, count: sceneClips.count)
    var prev = -1
    var rng = SystemRandomNumberGenerator()
    plan = a.sections.map { sec in
      let choices = sceneClips.indices.filter { $0 != prev }
      let pick: Int
      switch director {
      case .random: pick = choices.randomElement(using: &rng) ?? 0
      default:
        pick = choices.min { a, b in
          let ca = abs(sceneClips[a].energy - sec.energy) + 0.12 * Double(uses[a])
          let cb = abs(sceneClips[b].energy - sec.energy) + 0.12 * Double(uses[b])
          return ca < cb
        } ?? 0
      }
      uses[pick] += 1
      prev = pick
      return pick
    }
    let t = heardTime
    if let n = a.sections.lastIndex(where: { $0.start <= t }) { switchScene(plan[n], section: n) }
  }

  private func switchScene(_ i: Int, section: Int) {
    guard sceneClips.indices.contains(i), reacting else { return }
    if sceneLog.count > 30 { sceneLog.removeFirst() }
    sceneLog.append(String(format: "section %d at %.2f s: scene %d", section, analysis?.sections[safe: section]?.start ?? 0, i + 1))
    currentScene = i
    let scene = sceneClips[i]
    if scene.onBeat {
      stopFrameTimer()
      subStepGeneration += 1
      beatFrame = -1
      baseFrame = scene.clip.frames[0]
      emitFrame()
    } else {
      playFrames(scene.clip)
    }
  }

  /// In scenes marked on_beat, every beat moves to the next frame, so dance moves land on the kick.
  private func stepBeatScene() {
    guard sceneClips.indices.contains(currentScene), sceneClips[currentScene].onBeat else { return }
    let clip = sceneClips[currentScene].clip
    let now = Date()
    let gap = now.timeIntervalSince(lastBeatStep)
    if gap > 0.25, gap < 1.2 { beatPeriod = beatPeriod * 0.6 + gap * 0.4 }
    lastBeatStep = now
    subStepGeneration += 1
    let steps = clip.stepsPerBeat
    if steps > 1, beatFrame >= 0 { beatFrame = (beatFrame / steps) * steps + steps - 1 }
    advanceBeatFrame()
    guard steps > 1 else { return }
    let generation = subStepGeneration, scene = currentScene
    for k in 1..<steps {
      DispatchQueue.main.asyncAfter(deadline: .now() + beatPeriod * Double(k) / Double(steps)) { [weak self] in
        guard let self, self.reacting, generation == self.subStepGeneration, scene == self.currentScene else { return }
        self.advanceBeatFrame()
        self.emitFrame()
      }
    }
  }

  private func advanceBeatFrame() {
    let clip = sceneClips[currentScene].clip
    beatFrame += 1
    if beatFrame >= clip.frames.count { beatFrame = clip.loopFrom }
    baseFrame = clip.frames[beatFrame]
  }

  private var lastBeatStep = Date.distantPast
  private var beatPeriod: TimeInterval = 0.5
  private var subStepGeneration = 0

  // MARK: TV

  @Published var tvTopic = UserDefaults.standard.string(forKey: "tvTopic") ?? "" {
    didSet { UserDefaults.standard.set(tvTopic, forKey: "tvTopic") }
  }
  @Published var tvMaxScenes = UserDefaults.standard.object(forKey: "tvMaxScenes") as? Int ?? 24 {
    didSet { UserDefaults.standard.set(tvMaxScenes, forKey: "tvMaxScenes") }
  }
  @Published var tvModel = UserDefaults.standard.string(forKey: "tvModel") ?? "haiku" {
    didSet { UserDefaults.standard.set(tvModel, forKey: "tvModel") }
  }
  @Published private(set) var tvScenes: [TVScene] = []
  @Published private(set) var tvNow = -1
  @Published private(set) var tvStatus = ""
  @Published private(set) var tvCost = 0.0
  @Published private(set) var tvTokens = 0
  @Published private(set) var tvWriting = false
  @Published private(set) var tvClip: Clip?
  private var tvChannel = 0
  private var tvShowID = ""
  private(set) var tvLog: [String] = []
  private var tvFailures = 0

  var tvOn: Bool { current == .tv }

  func startTV() {
    let topic = tvTopic.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !topic.isEmpty else { return }
    takeOver(.tv)
    tvChannel += 1
    tvShowID = "tv-" + String(Int(Date().timeIntervalSince1970))
    tvScenes = []
    tvNow = -1
    tvCost = 0
    tvTokens = 0
    tvFailures = 0
    tvWriting = false
    tvStatus = "Tuning in…"
    let noise = TVScene.noise()
    tvClip = noise
    play(noise.looping)
    writeTV()
  }

  func stopTV() {
    guard current == .tv else { return }
    tvChannel += 1
    stopAnimation()
    current = nil
    tvStatus = ""
    tvWriting = false
  }

  /// Writes the next batch while earlier scenes play, so the channel never waits once it has started.
  private func writeTV() {
    guard tvOn, !tvWriting, tvScenes.count < tvMaxScenes, tvFailures < 3 else { return }
    tvWriting = true
    let channel = tvChannel, topic = tvTopic, model = tvModel
    let story = tvScenes
    let count = min(4, tvMaxScenes - tvScenes.count)
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try TVWriter.next(topic: topic, story: story, count: count, model: model) }
      DispatchQueue.main.async { [weak self] in
        guard let self, channel == self.tvChannel else { return }
        self.tvWriting = false
        switch result {
        case .success(let batch):
          self.tvFailures = 0
          self.tvScenes += batch.scenes
          self.tvCost += batch.cost
          self.tvTokens += batch.outputTokens
          self.tvLog.append(batch.note)
          self.saveTVChannel()
          self.tvStatus = ""
          if self.tvNow < 0 { self.nextTVScene() }
        case .failure(let error):
          self.tvFailures += 1
          self.tvStatus = "\(error)"
          if self.tvScenes.isEmpty, self.tvFailures < 3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.writeTV() }
          }
        }
      }
    }
  }

  private func saveTVChannel() {
    let kinds = ["dissolve", "wipe", "slide_left", "slide_up", "fade"]
    let scenes: [[String: Any]] = tvScenes.enumerated().map { i, s in ["type": "tv", "source": s.text, "transition": i == 0 ? "cut" : kinds[i % kinds.count]] }
    ShowLibrary.put(tvShowID, ["name": "Channel: \(tvTopic)", "loop": true, "react": false, "scenes": scenes])
    reloadShows()
  }

  private func nextTVScene() {
    guard tvOn, !tvScenes.isEmpty else { return }
    let previous = lastSent.count == 256 ? lastSent : canvas
    tvNow = (tvNow + 1) % tvScenes.count
    var clip = TVScene.clip(source: tvScenes[tvNow].text) ?? tvScenes[tvNow].clip()
    if tvNow + 2 >= tvScenes.count { writeTV() }
    let kinds = ["dissolve", "wipe", "slide_left", "slide_up", "fade"]
    let steps = Sequence.transition(previous, clip.frames[0], kind: kinds[tvNow % kinds.count], steps: 8)
    clip.frames = steps + clip.frames
    clip.delays = [Double](repeating: 0.045, count: steps.count) + clip.delays
    tvClip = clip
    let channel = tvChannel
    play(clip) { [weak self] in
      guard let self, channel == self.tvChannel else { return }
      self.nextTVScene()
    }
  }

  // MARK: Spotify

  @Published var spotify = SpotifyApp.NowPlaying()
  @Published var spotifyStatus = ""
  @Published var liveBPM: Double = 0
  @Published var spotifyShowName = UserDefaults.standard.string(forKey: "spotifyShow") ?? "" {
    didSet { UserDefaults.standard.set(spotifyShowName, forKey: "spotifyShow") }
  }
  private var tap: SpotifyTap?
  private final class AnalyzerBox { var analyzer: LiveAnalyzer?; var resetRequested = false; var lag: Double = 0; var frames = 0 }
  private var liveBox: AnalyzerBox?
  private var spotifyPoll: Timer?
  private var sceneUses: [Int] = []

  func refreshSpotify() {
    let now = SpotifyApp.nowPlaying()
    let changedTrack = now.id != spotify.id && !spotify.id.isEmpty
    if now != spotify { spotify = now }
    guard current == .spotify, reacting else { return }
    liveBPM = liveBox?.analyzer?.bpm ?? 0
    if changedTrack {
      liveBox?.resetRequested = true
      if let i = chooseScene(energy: 0.5) { switchScene(i, section: -1) }
    }
    if tap == nil, now.playing { startTap() }
  }

  /// Plays a saved show and keeps it in time with whatever the Spotify app plays. Returns what went wrong, if anything.
  @discardableResult
  func startSpotifyShow(named name: String? = nil) -> String? {
    reloadShows()
    let wanted = name ?? spotifyShowName
    guard let show = shows.first(where: { $0.name == wanted }) ?? shows.first else { spotifyStatus = "Save a show first."; return spotifyStatus }
    spotifyShowName = show.name
    takeOver(.spotify)
    playingShow = show.id
    canvas = show.clip.frames[0]
    play(show.clip)
    style = ReactStyle(show.json["react_layers"])
    reactGeneration += 1
    director = Director(rawValue: show.json["director"] as? String ?? "") ?? .match
    sceneClips = (try? Sequence.buildScenes(show.json)) ?? []
    sceneUses = [Int](repeating: 0, count: sceneClips.count)
    plan = []
    currentScene = -1
    sceneLog = []
    fireLog = []
    beatsSeen = 0
    dropsSeen = 0
    reacting = true
    audioLatency = MusicPlayer.outputLatency()
    reactTimer = Timer(timeInterval: 1.0 / 50, repeats: true) { [weak self] _ in self?.reactTick() }
    RunLoop.main.add(reactTimer!, forMode: .common)
    spotifyPoll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshSpotify() }
    spotify = SpotifyApp.nowPlaying()
    if !spotify.running { spotifyStatus = "Open Spotify and play a song."; return spotifyStatus }
    startTap()
    return tap == nil ? spotifyStatus : nil
  }

  func stopSpotifyShow() {
    guard current == .spotify else { return }
    stopReacting()
    stopAnimation()
    spotifyStatus = ""
  }

  private func startTap() {
    let box = AnalyzerBox()
    let t = SpotifyTap()
    let generation = reactGeneration
    t.onSamples = { [weak self, weak t] samples, start in
      if box.analyzer == nil || box.resetRequested {
        if box.analyzer == nil {
          let a = LiveAnalyzer(sampleRate: t?.sampleRate ?? 48000)
          a.onEvent = { event in DispatchQueue.main.async { self?.liveEvent(event, generation: generation) } }
          box.analyzer = a
        } else {
          box.analyzer?.reset()
        }
        box.resetRequested = false
      }
      box.analyzer?.feed(samples, start: start)
      box.lag = HostClock.now() - start
      box.frames = samples.count
    }
    if let error = t.start() {
      spotifyStatus = error
      return
    }
    tap = t
    liveBox = box
    spotifyStatus = "Listening to Spotify."
  }

  private func stopLive() {
    spotifyPoll?.invalidate(); spotifyPoll = nil
    tap?.stop(); tap = nil
    liveBox = nil
    liveBPM = 0
  }

  /// Schedules a live event for the moment its sound reaches the speaker.
  private func liveEvent(_ event: LiveAnalyzer.Event, generation: Int) {
    guard reacting, generation == reactGeneration, tap != nil else { return }
    let soundTime: Double
    switch event {
    case .beat(let t, _), .snare(let t), .hat(let t), .drop(let t), .section(let t, _): soundTime = t
    }
    let fire = soundTime + audioLatency - displayLatency - syncOffsetMs / 1000
    let item = DispatchWorkItem { [weak self] in
      guard let self, self.reacting, generation == self.reactGeneration else { return }
      let late = (HostClock.now() - fire) * 1000
      switch event {
      case .beat(_, let strength):
        self.fireLog.append(String(format: "beat fired %+.0f ms off", late))
        if self.fireLog.count > 40 { self.fireLog.removeFirst(self.fireLog.count - 40) }
        self.bounce(Date(), strength: strength)
        self.stepBeatScene()
      case .snare: self.swayStart = Date(); self.swayDirection *= -1
      case .hat: self.sparkle(Date(), count: self.levels.bands[Band.air.rawValue] > 0.7 ? 2 : 1)
      case .drop:
        self.fireLog.append(String(format: "drop fired %+.0f ms off", late))
        self.drop()
      case .section(_, let energy):
        if let i = self.chooseScene(energy: energy) { self.switchScene(i, section: self.sceneLog.count) }
      }
      self.emitFrame()
    }
    pendingHits.append(item)
    if pendingHits.count > 128 { pendingHits.removeFirst(pendingHits.count - 128) }
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0, fire - HostClock.now()), execute: item)
  }

  /// Picks the next scene for a stretch of music with the given energy, avoiding a repeat.
  private func chooseScene(energy: Double) -> Int? {
    guard sceneClips.count > 1 else { return nil }
    if sceneUses.count != sceneClips.count { sceneUses = [Int](repeating: 0, count: sceneClips.count) }
    let choices = sceneClips.indices.filter { $0 != currentScene }
    let pick: Int
    switch director {
    case .sequence: pick = (currentScene + 1) % sceneClips.count
    case .random: pick = choices.randomElement() ?? 0
    case .match:
      pick = choices.min { a, b in
        abs(sceneClips[a].energy - energy) + 0.12 * Double(sceneUses[a]) < abs(sceneClips[b].energy - energy) + 0.12 * Double(sceneUses[b])
      } ?? 0
    }
    sceneUses[pick] += 1
    return pick
  }

  private func cancelPending() { pendingHits.forEach { $0.cancel() }; pendingHits = [] }

  private func stopReacting() {
    stopLive()
    reactGeneration += 1
    sceneClips = []
    plan = []
    currentScene = -1
    reactTimer?.invalidate(); reactTimer = nil
    cancelPending()
    reacting = false
    analysis = nil
    sparkles = []
    motes = []
    eqPeaks = [Double](repeating: 0, count: 16)
    levels = .silent
    bounceStart = .distantPast
    swayStart = .distantPast
    rainbowStart = .distantPast
  }

  /// Song position whose sound is reaching your ears when a frame sent now appears on the display.
  private var heardTime: TimeInterval {
    music.currentTime - audioLatency + displayLatency - syncOffsetMs / 1000
  }

  /// Every 20 ms: queues the hits of the next 120 ms at their exact moments, then redraws.
  private func reactTick() {
    let now = Date()
    if let analysis {
      let t = heardTime
      let look = 0.12
      if scheduledUntil < 0 || t < scheduledUntil - 2 { scheduledUntil = t; cancelPending() }
      let from = scheduledUntil, to = t + look
      if to > from {
        let generation = reactGeneration
        func queue(_ time: TimeInterval, _ action: @escaping () -> Void) {
          let item = DispatchWorkItem { [weak self] in
            guard let self, self.reacting, generation == self.reactGeneration else { return }
            action()
            self.emitFrame()
          }
          pendingHits.append(item)
          DispatchQueue.main.asyncAfter(deadline: .now() + max(0, time - t), execute: item)
        }
        let inWindow: (TimeInterval) -> Bool = { $0 > from && $0 <= to }
        for d in analysis.drops where inWindow(d) {
          queue(d) { [weak self] in
            guard let self else { return }
            self.fireLog.append(String(format: "drop %.2f s fired %+.0f ms off", d, (self.heardTime - d) * 1000))
            self.drop()
            self.stepBeatScene()
          }
        }
        for (n, sec) in analysis.sections.enumerated() where inWindow(sec.start) && n < plan.count {
          queue(sec.start) { [weak self] in self?.switchScene(self?.plan[n] ?? 0, section: n) }
        }
        let pulses = analysis.beats.isEmpty ? analysis.kicks : analysis.beats
        for k in pulses where inWindow(k.time) && !analysis.drops.contains(where: { abs($0 - k.time) < 0.15 }) {
          queue(k.time) { [weak self] in
            guard let self else { return }
            self.fireLog.append(String(format: "kick %.2f s fired %+.0f ms off", k.time, (self.heardTime - k.time) * 1000))
            if self.fireLog.count > 40 { self.fireLog.removeFirst(self.fireLog.count - 40) }
            self.bounce(Date(), strength: k.strength)
            self.stepBeatScene()
          }
        }
        for sn in analysis.snares where inWindow(sn.time) { queue(sn.time) { [weak self] in self?.swayStart = Date(); self?.swayDirection *= -1 } }
        for h in analysis.hats where inWindow(h.time) { queue(h.time) { [weak self] in self?.sparkle(Date(), count: 1) } }
        scheduledUntil = to
        pendingHits.removeAll { $0.isCancelled }
        if pendingHits.count > 64 { pendingHits.removeFirst(pendingHits.count - 64) }
      }
    } else if music.sample().beat {
      bounce(now, strength: 0.6)
    }
    levels = currentLevels()
    moveMotes(now)
    for x in 0..<16 { eqPeaks[x] = max(Double(levels.bars[x]) * 16, eqPeaks[x] - 0.4) }
    sparkles.removeAll { $0.until < now }
    emitFrame()
  }

  private func currentLevels() -> Levels {
    if let live = liveBox?.analyzer { return live.levels(at: HostClock.now() - audioLatency + displayLatency + syncOffsetMs / 1000) }
    if let analysis { return analysis.levels(at: heardTime) }
    return .silent
  }

  /// Spawns particles in proportion to their band, three times as many at the top of a build-up, and moves them.
  /// Rain that reaches anything that is not background splashes there.
  private func moveMotes(_ now: Date) {
    let dt = min(0.1, now.timeIntervalSince(lastMoteTick))
    lastMoteTick = now
    guard !style.particles.isEmpty else { motes = []; return }
    for p in style.particles {
      let level = Double(levels.value(p.level))
      var expected = p.density * 16 * pow(level, 1.5) * (1 + 2 * Double(levels.build)) * dt
      while expected > 0, motes.count < 48 {
        if Double.random(in: 0..<1) < min(1, expected) {
          let speed = p.rise ? 3 + 5 * level : 12 + 10 * Double(levels.loud)
          motes.append((Int.random(in: 0..<16), p.rise ? 14 : 0, speed, p.color, p.rise))
        }
        expected -= 1
      }
    }
    var kept: [(x: Int, y: Double, speed: Double, color: RGB, rise: Bool)] = []
    for var m in motes {
      let from = Int(m.y)
      m.y += (m.rise ? -1 : 1) * m.speed * dt
      if m.rise {
        if m.y >= 0 { kept.append(m) }
        continue
      }
      let to = min(15, Int(m.y))
      if let hit = (from...max(from, to)).first(where: { $0 >= 15 || baseFrame[min(15, $0 + 1) * 16 + m.x] != .black }) {
        let splash = Self.mix(m.color, .white, 0.5)
        for dx in [-1, 1] where (0..<16).contains(m.x + dx) {
          sparkles.append((min(14, hit) * 16 + m.x + dx, splash, now.addingTimeInterval(0.09)))
        }
        continue
      }
      kept.append(m)
    }
    motes = kept
  }

  private static let eqGreen = RGB(30, 230, 60), eqYellow = RGB(255, 200, 0), eqRed = RGB(255, 40, 40)

  private static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
    func c(_ x: UInt8, _ y: UInt8) -> UInt8 { UInt8(max(0, min(255, Double(x) + (Double(y) - Double(x)) * t))) }
    return RGB(c(a.r, b.r), c(a.g, b.g), c(a.b, b.b))
  }

  /// Dims a colour to about half when its band is quiet and lifts it toward white near the band's peak, in six steps.
  private static func glow(_ color: RGB, level: Float) -> RGB {
    let l = (Double(level) * 6).rounded() / 6
    if l > 0.8 { return mix(color, .white, (l - 0.8) * 1.5) }
    return mix(.black, color, 0.45 + 0.55 * l / 0.8)
  }

  private func drop() {
    dropsSeen += 1
    rainbowStart = Date()
    bounce(Date(), strength: 1)
  }

  private func bounce(_ now: Date, strength: Float) {
    beatsSeen += 1
    bounceStart = now
    bounceHeightMax = 1 + 2.2 * Double(strength)
    if strength > 0.7 { sparkle(now, count: 2) }
  }

  private func sparkle(_ now: Date, count: Int) {
    let colors = ["ffffff", "8fd8ff", "ffe14a", "ff7ab0"].compactMap(RGB.init(hex:))
    for _ in 0..<count {
      let i = Int.random(in: 0..<(16 * 5))
      if baseFrame[i] == .black { sparkles.append((i, colors.randomElement()!, now.addingTimeInterval(0.2))) }
    }
  }

  /// Jumps to full height on the hit, then falls back over a quarter second, so the hit reads as the moment of impact.
  private func bounceHeight(_ now: Date) -> Int {
    let t = now.timeIntervalSince(bounceStart)
    guard t >= 0, t < 0.26 else { return 0 }
    let fall = t / 0.26
    return Int((bounceHeightMax * (1 - fall * fall)).rounded())
  }

  /// Pixels of the given colours, plus dark pixels they enclose in their row, such as eyes and mouths.
  private static func mask(_ f: [RGB], colors: Set<RGB>) -> [Bool] {
    var m = f.map { colors.contains($0) }
    for y in 0..<16 {
      let row = (0..<16).filter { m[y * 16 + $0] }
      guard let lo = row.first, let hi = row.last, hi - lo > 1 else { continue }
      for x in lo...hi where f[y * 16 + x] == .black { m[y * 16 + x] = true }
    }
    return m
  }

  /// The background behind a masked pixel: the nearest unmasked pixel in the same row.
  private static func behind(_ f: [RGB], _ m: [Bool], x: Int, y: Int) -> RGB {
    for d in 1..<16 {
      if x - d >= 0, !m[y * 16 + x - d] { return f[y * 16 + x - d] }
      if x + d < 16, !m[y * 16 + x + d] { return f[y * 16 + x + d] }
    }
    return .black
  }

  private static let rainbowColors = ["ff2a2a", "ff8a00", "ffe600", "25d04a", "2fa8ff", "3a5bff", "b04cff"].compactMap(RGB.init(hex:))

  /// Fills the whole screen with rainbow on the hit, then the bands stream outward and break up into the scene.
  private static func rainbowPixel(_ x: Int, _ y: Int, t: Double) -> RGB? {
    let d = hypot(Double(x) - 7.5, Double(y) - 16)
    if t > 0.9 {
      let fade = (t - 0.9) / 0.5
      if Double((x * 7 + y * 13) % 17) / 17 < fade { return nil }
    }
    let shift = t * 18
    let band = Int(floor((d - shift) / 2.0)) % rainbowColors.count
    return rainbowColors[(band + rainbowColors.count) % rainbowColors.count]
  }

  /// Applies the music to a frame without changing any colour.
  private func reactiveFrame(_ f: [RGB]) -> [RGB] {
    let now = Date()
    var out = f
    let bouncer = style.bounce.isEmpty ? [Bool](repeating: false, count: 256) : Self.mask(f, colors: style.bounce)

    let st = now.timeIntervalSince(swayStart)
    if !style.sway.isEmpty, st >= 0, st < 0.22 {
      var moved = out
      let swayMask = f.map { style.sway.contains($0) }
      for y in 0..<15 {
        for x in 0..<16 where swayMask[y * 16 + x] {
          moved[y * 16 + x] = Self.behind(f, swayMask, x: x, y: y)
        }
      }
      for y in 0..<15 {
        let lean = y < 12 ? swayDirection : 0
        for x in 0..<16 where style.sway.contains(f[y * 16 + x]) {
          let nx = x + lean
          if (0..<16).contains(nx), !bouncer[y * 16 + nx] { moved[y * 16 + nx] = f[y * 16 + x] }
        }
      }
      out = moved
    }

    let rt = now.timeIntervalSince(rainbowStart)
    if rt >= 0, rt < 1.5 {
      for y in 0..<16 { for x in 0..<16 where !bouncer[y * 16 + x] {
        if let c = Self.rainbowPixel(x, y, t: rt) { out[y * 16 + x] = c }
      } }
    }

    if style.tremble, levels.build > 0.4, bouncer.contains(true), Int(now.timeIntervalSince1970 * 20) % 2 == 0,
       Double.random(in: 0..<1) < Double(levels.build) {
      let dx = Bool.random() ? 1 : -1
      var moved = out
      for i in 0..<256 where bouncer[i] { moved[i] = Self.behind(out, bouncer, x: i % 16, y: i / 16) }
      for i in 0..<256 where bouncer[i] {
        let nx = i % 16 + dx
        if (0..<16).contains(nx) { moved[i / 16 * 16 + nx] = out[i] }
      }
      out = moved
    }

    let lift = bounceHeight(now)
    if lift > 0, bouncer.contains(true) {
      var moved = out
      for i in 0..<256 where bouncer[i] { moved[i] = rt >= 0 && rt < 1.5 ? out[i] : Self.behind(out, bouncer, x: i % 16, y: i / 16) }
      for i in 0..<256 where bouncer[i] {
        let ny = i / 16 - lift
        if ny >= 0 { moved[ny * 16 + i % 16] = f[i] }
      }
      out = moved
    }

    if style.eq {
      for x in 0..<16 {
        let h = Int((Double(levels.bars[x]) * 16).rounded())
        for row in 0..<h {
          let i = (15 - row) * 16 + x
          if out[i] == .black { out[i] = row >= 13 ? Self.eqRed : row >= 9 ? Self.eqYellow : Self.eqGreen }
        }
        let peak = min(15, Int(eqPeaks[x].rounded()))
        if peak > h, out[(15 - peak) * 16 + x] == .black { out[(15 - peak) * 16 + x] = .white }
      }
    }
    for m in motes {
      let y = Int(m.y)
      guard (0..<15).contains(y) else { continue }
      if out[y * 16 + m.x] == .black { out[y * 16 + m.x] = m.color }
      let tail = y + (m.rise ? 1 : -1)
      if (0..<15).contains(tail), out[tail * 16 + m.x] == .black { out[tail * 16 + m.x] = Self.mix(.black, m.color, 0.4) }
    }
    if !style.glow.isEmpty {
      for i in 0..<256 { if let name = style.glow[out[i]] { out[i] = Self.glow(out[i], level: levels.value(name)) } }
    }
    for s in sparkles where out[s.index] == .black { out[s.index] = s.color }
    return out
  }

  private func emitFrame() {
    guard connected else { return }
    let frame = reacting ? reactiveFrame(baseFrame) : baseFrame
    if frame == lastSent { return }
    lastSent = frame
    send(Evo.image(frame))
  }

  // MARK: Saved shows

  func reloadShows() { shows = ShowLibrary.load() }

  /// Plays a show sent over the API or MCP and keeps a copy in the library.
  func playAndSave(_ json: [String: Any]) throws {
    let body = try ShowLibrary.resolve(json)
    let clip = try Sequence.build(body)
    showClip(clip, music: ShowLibrary.musicURL(body["music"]), react: body["react"] as? Bool ?? true, style: ReactStyle(body["react_layers"]), show: body)
    let id = ShowLibrary.save(body)
    reloadShows()
    if let show = shows.first(where: { $0.id == id }) {
      if music.isPlaying == false, let url = show.music { _ = music.play(url, loop: clip.loop, volume: Float(musicVolume)) }
      current = .shows
      playingShow = show.id
    }
  }

  func setShowDirector(_ show: SavedShow, _ mode: String) {
    ShowLibrary.update(show.id) { $0["director"] = mode }
    reloadShows()
    if playingShow == show.id, current == .shows, let fresh = shows.first(where: { $0.id == show.id }) { playShow(fresh) }
  }

  func setShowReact(_ show: SavedShow, _ on: Bool) {
    ShowLibrary.update(show.id) { $0["react"] = on }
    reloadShows()
    if playingShow == show.id, current == .shows, let fresh = shows.first(where: { $0.id == show.id }) { playShow(fresh) }
  }

  func playShow(_ show: SavedShow) {
    showClip(show.clip, music: show.music, react: show.react, style: ReactStyle(show.json["react_layers"]), show: show.json)
    current = .shows
    playingShow = show.id
  }

  func renameShow(_ show: SavedShow, to name: String) {
    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return }
    ShowLibrary.update(show.id) { $0["name"] = clean }
    reloadShows()
  }

  func setShowMusic(_ show: SavedShow, _ url: URL?) {
    ShowLibrary.setMusic(show.id, from: url)
    reloadShows()
    if playingShow == show.id, current == .shows, let fresh = shows.first(where: { $0.id == show.id }) { playShow(fresh) }
  }

  func deleteShow(_ show: SavedShow) {
    if playingShow == show.id { music.stop(); playingShow = nil }
    ShowLibrary.delete(show.id)
    reloadShows()
  }

  func apply(_ mode: Mode) {
    switch mode {
    case .clock: showClock()
    case .light: showLight()
    case .effects: showEffect(effect)
    case .visualizer: showVisualizer(visualizer)
    case .draw: showCanvas()
    case .text: showText()
    case .video: playYouTube(videoURL) { _, _ in }
    case .score: showScore()
    case .gallery: showGallery()
    case .shows: if let first = shows.first { playShow(first) }
    case .spotify: _ = startSpotifyShow()
    case .tv: if !tvTopic.isEmpty { startTV() }
    case .talk: startTalk()
    case .mascot: showMascot()
    case .claude: showClaude(claudeState ?? .working, preview: true)
    }
  }

  // MARK: Claude Code status

  /// Called by the Claude Code hooks with working, waiting, done, idle, agent_start or agent_stop.
  /// Status only replaces the clock or an earlier status, so anything shown on purpose stays.
  func claudeEvent(_ event: String) {
    if activeAgents > 0, Date().timeIntervalSince(lastAgentEvent) > 20 * 60 { activeAgents = 0 }
    var next: ClaudeState
    var intro = false
    switch event {
    case "agent_start":
      activeAgents += 1; lastAgentEvent = Date()
      next = .agents; intro = claudeState != .agents
    case "agent_stop":
      activeAgents = max(0, activeAgents - 1); lastAgentEvent = Date()
      next = activeAgents > 0 ? .agents : (mainStopped ? .done : .working)
    case "working":
      mainStopped = false
      next = activeAgents > 0 ? .agents : .working
    case "done":
      mainStopped = true
      next = activeAgents > 0 ? .agents : .done
    case "waiting": next = .waiting
    case "idle": activeAgents = 0; mainStopped = true; next = .idle
    default: return
    }
    guard claudeEnabled, current == nil || current == .clock || current == .claude else { return }
    if next == .idle, claudeReturnToClock { claudeState = .idle; showClock(); return }
    if current == .claude, claudeState == next, !(next == .agents && event.hasPrefix("agent")) { return }
    showClaude(next, preview: false, intro: intro)
  }

  func showClaude(_ state: ClaudeState, preview: Bool, intro: Bool = false) {
    takeOver(.claude)
    claudeState = state
    play(statusClip(state, agents: preview ? 4 : activeAgents, intro: intro || (preview && state == .agents)))
    if state == .done, claudeReturnToClock, !preview { scheduleRevert(after: 30) }
  }

  /// The animation for a status, in the chosen style, with today's token count in the corner when enabled.
  func statusClip(_ state: ClaudeState, agents: Int, intro: Bool = false) -> Clip {
    guard claudeMascotStyle else {
      switch state {
      case .working, .agents: return Clip(frames: PixelArt.working, delays: Array(repeating: 0.12, count: PixelArt.working.count))
      case .waiting: return Clip(frames: PixelArt.waiting, delays: [0.5, 0.5])
      case .done: return Clip(frames: [PixelArt.done], delays: [1], loop: false)
      case .idle: return Clip(frames: [PixelArt.idle], delays: [1], loop: false)
      }
    }
    var clip: Clip
    switch state {
    case .working: clip = MascotArt.working()
    case .waiting: clip = MascotArt.waiting()
    case .done: clip = MascotArt.done()
    case .idle: clip = MascotArt.idle()
    case .agents:
      clip = MascotArt.stampede(count: max(agents, 1), topLane: !showTokens)
      if intro {
        let call = MascotArt.calling()
        clip = Clip(frames: call.frames + clip.frames, delays: call.delays + clip.delays, loopFrom: call.frames.count)
      }
    }
    clip.frames = MascotArt.overlayCounter(clip.frames, tokens: showTokens ? tokensToday : nil)
    return clip
  }

  func startTokenCounter() {
    TokenCounter.shared.onChange = { [weak self] value in
      self?.tokensToday = value
      self?.refreshClaude()
    }
    TokenCounter.shared.start()
  }

  private func refreshClaude() {
    guard current == .claude, let state = claudeState else { return }
    stopAnimation()
    play(statusClip(state, agents: activeAgents))
  }

  /// Streams a YouTube video. Calls back once the first frame shows or playback fails.
  func playYouTube(_ url: String, sound: Bool? = nil, loop: Bool? = nil, volume: Double? = nil, fps: Int = 10, completion: @escaping (Bool, String) -> Void) {
    let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { completion(false, "missing url"); return }
    videoURL = trimmed
    if let sound { videoSound = sound }
    if let loop { videoLoop = loop }
    if let volume { videoVolume = min(max(volume, 0), 1) }
    takeOver(.video)
    videoStatus = videoSound ? "Loading video and sound…" : "Loading…"
    startStream(trimmed, fps: min(max(fps, 1), 20), completion: completion)
  }

  private func startStream(_ url: String, fps: Int, completion: ((Bool, String) -> Void)?) {
    let stream = VideoStream()
    video = stream
    videoPending = completion
    var reported = false
    stream.start(url: url, sound: videoSound, volume: Float(videoVolume), fps: fps, loop: { [weak self] in self?.videoLoop ?? false }, onStart: { [weak self] title in
      self?.videoStatus = "Playing: \(title)"
      self?.videoPending = nil
      if !reported { reported = true; completion?(true, "Playing: \(title)") }
    }, onFrame: { [weak self] frame in
      self?.canvas = frame
      self?.send(Evo.image(frame))
    }, onEnd: { [weak self] failure in
      guard let self, self.current == .video else { return }
      if let failure {
        self.videoStatus = "Failed: \(failure)"
        self.videoPending = nil
        if !reported { reported = true; completion?(false, "\(failure)") }
        return
      }
      self.videoStatus = "Finished"
      self.showClock()
    })
  }

  func stopVideo() {
    video?.stop()
    video = nil
    videoPending?(false, "Stopped before it started, because something else was shown.")
    videoPending = nil
  }

  // MARK: Talk to Claude

  static let wakeWords = ["claude", "cloud", "claud", "clyde", "clod", "klaud", "clawed"]

  func startTalk() {
    takeOver(.talk)
    talkError = ""
    talkHeard = ""
    talkReply = ""
    talkState = .listening
    play(MascotArt.listening().looping)
    Listener.authorize { [weak self] problem in
      guard let self, self.current == .talk else { return }
      if let problem { self.failTalk(problem); return }
      let listener = Listener()
      listener.onPartial = { [weak self] text in self?.heard(text) }
      listener.onUtterance = { [weak self] text in self?.utterance(text) }
      listener.onLevel = { [weak self] level in self?.talkLevel = level }
      listener.onSpeech = { [weak self] in self?.speechStarted() }
      listener.onStatus = { [weak self] note in self?.talkNote = note }
      listener.onDevice = { [weak self] name in self?.talkDevice = name }
      listener.onError = { [weak self] message in self?.failTalk(message) }
      listener.start(locale: self.talkLocale, mic: Listener.Mic(rawValue: self.talkMic) ?? .mac, vocabulary: Self.vocabulary)
      self.listener = listener
      self.takeMediaButton()
    }
  }

  func previewVoice() { voice.say("Hi! I'm Clawd. Hehe, nice to meet you!", voiceName: talkVoice, pitch: Float(talkPitch)) {} }

  func stopTalk() {
    releaseMediaButton()
    listener?.stop()
    listener = nil
    voice.stop()
    talkState = .off
    talkLevel = 0
  }

  /// Text the person asked about, or nil when the wake word is required and missing.
  /// Words the recognizer should expect.
  static let vocabulary = ["Claude", "Clawd", "Anthropic", "GitHub", "pull request", "PR", "issue", "commit", "Timebox", "Divoom", "Linear", "Slack"]

  private func question(in text: String) -> String? {
    guard talkWakeWord, Date() >= followUpUntil else { return text }
    let lower = text.lowercased()
    for word in Self.wakeWords {
      guard let range = lower.range(of: word) else { continue }
      let after = text[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?").union(.whitespaces))
      return after.isEmpty ? "Hi!" : after
    }
    return nil
  }

  /// Talk mode details for the status report.
  var talkStatus: String {
    guard current == .talk else { return "" }
    var parts = [" Play/pause presses: \(mediaPresses). Talk: \(talkState.rawValue) on \(talkDevice.isEmpty ? "no microphone yet" : talkDevice), level \(String(format: "%.4f", talkLevel)).\(talkNote.isEmpty ? "" : " \(talkNote)")"]
    if let listener { parts.append("[\(listener.timing)]") }
    if !talkHeard.isEmpty { parts.append("Heard: \(talkHeard).") }
    if !talkReply.isEmpty { parts.append("Reply (\(talkEmotion?.rawValue ?? "?")): \(talkReply).") }
    if !talkError.isEmpty { parts.append("Error: \(talkError)") }
    return parts.joined(separator: " ")
  }

  /// Asks the mascot a typed question, as if it had been spoken.
  func askMascot(_ text: String) {
    if current != .talk || talkState == .off {
      takeOver(.talk)
      talkState = .listening
    }
    talkState = .listening
    let wake = talkWakeWord
    talkWakeWord = false
    utterance(text)
    talkWakeWord = wake
  }

  // MARK: Play/pause toggles the microphone

  @Published var mediaPresses = 0
  private var mediaTargets: [Any] = []

  /// While talk mode is on, the app is the Mac's "now playing" app, so play/pause from the speaker, headphones or keyboard reaches it.
  private func takeMediaButton() {
    guard mediaTargets.isEmpty else { return }
    let center = MPRemoteCommandCenter.shared()
    for command in [center.togglePlayPauseCommand, center.playCommand, center.pauseCommand] {
      command.isEnabled = true
      mediaTargets.append(command.addTarget { [weak self] _ in
        DispatchQueue.main.async { self?.mediaPresses += 1; self?.toggleListening() }
        return .success
      })
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: "Talking to Clawd", MPMediaItemPropertyArtist: "Divoom Control"]
    MPNowPlayingInfoCenter.default().playbackState = .playing
  }

  private func releaseMediaButton() {
    let center = MPRemoteCommandCenter.shared()
    for command in [center.togglePlayPauseCommand, center.playCommand, center.pauseCommand] {
      mediaTargets.forEach { command.removeTarget($0) }
    }
    mediaTargets = []
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    MPNowPlayingInfoCenter.default().playbackState = .stopped
  }

  /// Turns the microphone off or back on without leaving talk mode.
  func toggleListening() {
    guard current == .talk else { return }
    switch talkState {
    case .muted:
      talkState = .listening
      listener?.resume()
      MPNowPlayingInfoCenter.default().playbackState = .playing
      play(MascotArt.listening().looping)
    case .listening, .hearing:
      talkState = .muted
      talkHeard = ""
      listener?.suspend()
      MPNowPlayingInfoCenter.default().playbackState = .paused
      play(MascotArt.muted().looping)
    default:
      break
    }
  }

  /// The speech detector heard a voice before any words: look attentive right away when no wake word is needed.
  private func speechStarted() {
    guard current == .talk, talkState == .listening, !talkWakeWord || Date() < followUpUntil else { return }
    talkState = .hearing
    play(MascotArt.hearing().looping)
  }

  private func heard(_ text: String) {
    guard current == .talk, talkState == .listening || talkState == .hearing else { return }
    talkHeard = text
    guard question(in: text) != nil || !talkWakeWord else { return }
    if talkState != .hearing {
      talkState = .hearing
      play(MascotArt.hearing().looping)
    }
  }

  private func utterance(_ text: String) {
    guard current == .talk, talkState == .listening || talkState == .hearing else { return }
    guard let q = question(in: text) else {
      talkHeard = text
      return
    }
    talkHeard = q
    talkState = .thinking
    listener?.suspend()
    play(MascotArt.thinking().looping)
    var lastLookup: MascotArt.Lookup?
    Brain.ask(q, history: talkLog.map { ($0.question, $0.answer) }, onLookup: { [weak self] lookup in
      guard let self, self.current == .talk, self.talkState == .thinking || self.talkState == .searching, lookup != lastLookup else { return }
      lastLookup = lookup
      self.talkState = .searching
      self.play(MascotArt.searching(lookup).looping)
    }) { [weak self] result in
      guard let self, self.current == .talk else { return }
      switch result {
      case .success(let answer):
        self.talkLog.append((q, answer.reply))
        self.answer(answer.reply, emotion: answer.emotion, show: answer.show)
      case .failure(let error):
        self.talkError = "\(error)"
        self.answer("Oh no, I can't reach Claude right now.", emotion: .sad)
      }
    }
  }

  private func answer(_ reply: String, emotion: MascotArt.Emotion, show: String? = nil) {
    talkReply = reply
    talkEmotion = emotion
    talkState = .answering
    play(MascotArt.react(emotion)) { [weak self] in
        guard let self, self.current == .talk else { return }
      self.play(MascotArt.speaking(emotion).looping)
      let next = { [weak self] in
            guard let self, self.current == .talk, self.talkState == .answering else { return }
        if let show {
          self.play(MascotArt.banner(show, emotion: emotion)) { [weak self] in self?.settleAndListen(emotion) }
        } else {
          self.settleAndListen(emotion)
        }
      }
      if self.talkSpeak {
        self.voice.say(reply, voiceName: self.talkVoice, pitch: Float(self.talkPitch), done: next)
      } else {
        DispatchQueue.main.asyncAfter(deadline: .now() + max(1.5, Double(reply.count) * 0.06), execute: next)
      }
    }
  }

  private func settleAndListen(_ emotion: MascotArt.Emotion) {
    play(MascotArt.settle(emotion)) { [weak self] in
        guard let self, self.current == .talk else { return }
      self.talkState = .listening
      self.followUpUntil = Date().addingTimeInterval(30)
      self.listener?.resume()
      self.play(MascotArt.listening().looping)
    }
  }

  private func failTalk(_ message: String) {
    talkError = message
    talkState = .off
    play(MascotArt.react(.sad).looping)
  }

  private func takeOver(_ mode: Mode) {
    stopAnimation()
    stopVideo()
    stopTalk()
    music.stop()
    stopReacting()
    playingShow = nil
    revert?.cancel()
    current = mode
  }

  /// Plays a clip, replacing whatever animation was running. Timers from replaced clips are ignored.
  private func play(_ clip: Clip, then finished: (() -> Void)? = nil) {
    stopAnimation()
    playGeneration += 1
    let generation = playGeneration
    let frames = clip.frames
    guard !frames.isEmpty else { return }
    lastSent = []
    baseFrame = frames[0]
    send(Evo.image(frames[0]))
    lastSent = frames[0]
    var i = 0
    func scheduleNext() {
      animation = Timer.scheduledTimer(withTimeInterval: clip.delays[i], repeats: false) { [weak self] _ in
        guard let self, generation == self.playGeneration else { return }
        i += 1
        if i == frames.count {
          if !clip.loop { finished?(); return }
          i = min(clip.loopFrom, frames.count - 1)
        }
        self.baseFrame = frames[i]
        self.emitFrame()
        scheduleNext()
      }
    }
    if frames.count > 1 || !clip.loop { scheduleNext() }
  }

  private func stopAnimation() { animation?.invalidate(); animation = nil; playGeneration += 1 }
  private func stopFrameTimer() { stopAnimation() }
  private func playFrames(_ clip: Clip) { play(clip) }
  private var playGeneration = 0

  private func scheduleRevert(after seconds: TimeInterval) {
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.current == .claude else { return }
      self.showClock()
    }
    revert = work
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
  }

  var hooksInstalled: Bool {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
    return text.contains("127.0.0.1:7357/claude")
  }
}



extension Array {
  subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
