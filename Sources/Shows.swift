import AVFoundation
import CoreAudio
import CryptoKit
import Foundation

/// A show saved in the library: its JSON as sent, the clip it builds, and an optional soundtrack.
struct SavedShow: Identifiable {
  let id: String
  var name: String
  let created: Date
  var music: URL?
  var react: Bool
  let json: [String: Any]
  let clip: Clip
}

/// Every show sent to the app is kept here so it can be picked again later.
enum ShowLibrary {
  static let folder: URL = {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let dir = base.appendingPathComponent("Divoom Control/Shows", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }()

  /// Reads a show body, following `path` to a JSON file. Keys outside the file (name, music) win over the file's.
  static func resolve(_ json: [String: Any]) throws -> [String: Any] {
    guard let path = json["path"] as? String else { return json }
    let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    guard let data = try? Data(contentsOf: url) else { throw Sequence.Failure(message: "cannot read \(path)") }
    guard var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Sequence.Failure(message: "\(path) is not a JSON object") }
    for (k, v) in json where k != "path" { obj[k] = v }
    return obj
  }

  static func musicURL(_ value: Any?, relativeTo dir: URL? = nil) -> URL? {
    guard let s = value as? String, !s.isEmpty else { return nil }
    if s.hasPrefix("/") || s.hasPrefix("~") { return URL(fileURLWithPath: (s as NSString).expandingTildeInPath) }
    return (dir ?? folder).appendingPathComponent(s)
  }

  /// Saves a resolved show, or updates the saved copy with the same pictures. Returns its id.
  @discardableResult
  static func save(_ json: [String: Any]) -> String? {
    var body = json
    let name = body.removeValue(forKey: "name") as? String
    let music = musicURL(body.removeValue(forKey: "music"))
    let react = body.removeValue(forKey: "react") as? Bool
    body.removeValue(forKey: "created")
    guard let content = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]) else { return nil }
    let id = SHA256.hash(data: content).prefix(6).map { String(format: "%02x", $0) }.joined()
    let file = folder.appendingPathComponent("\(id).json")
    var stored = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? body
    if stored["created"] == nil { stored["created"] = ISO8601DateFormatter().string(from: Date()) }
    if let name, !name.isEmpty { stored["name"] = name }
    if stored["name"] == nil { stored["name"] = defaultName(body) }
    if let react { stored["react"] = react }
    if let music { stored["music"] = copyMusic(music, id: id) ?? stored["music"] }
    write(stored, to: file)
    return id
  }

  static func load() -> [SavedShow] {
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    let iso = ISO8601DateFormatter()
    return files.filter { $0.pathExtension == "json" }.compactMap { url -> SavedShow? in
      guard let data = try? Data(contentsOf: url),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let clip = try? Sequence.build(json) else { return nil }
      let id = url.deletingPathExtension().lastPathComponent
      let created = (json["created"] as? String).flatMap(iso.date(from:)) ?? .distantPast
      return SavedShow(id: id, name: json["name"] as? String ?? id, created: created, music: musicURL(json["music"]), react: json["react"] as? Bool ?? true, json: json, clip: clip)
    }
    .sorted { $0.created > $1.created }
  }

  /// Writes a show under a fixed id, for shows that grow over time such as TV channels.
  static func put(_ id: String, _ json: [String: Any]) {
    var stored = json
    let file = folder.appendingPathComponent("\(id).json")
    let old = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    stored["created"] = old?["created"] ?? ISO8601DateFormatter().string(from: Date())
    if let name = old?["name"] { stored["name"] = name }
    write(stored, to: file)
  }

  static func update(_ id: String, _ change: (inout [String: Any]) -> Void) {
    let file = folder.appendingPathComponent("\(id).json")
    guard let data = try? Data(contentsOf: file), var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
    change(&json)
    write(json, to: file)
  }

  static func setMusic(_ id: String, from url: URL?) {
    update(id) { json in
      if let old = musicURL(json["music"]), old.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL {
        try? FileManager.default.removeItem(at: old)
      }
      json["music"] = url.flatMap { copyMusic($0, id: id) }
    }
  }

  static func delete(_ id: String) {
    let file = folder.appendingPathComponent("\(id).json")
    if let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let music = musicURL(json["music"]), music.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL {
      try? FileManager.default.removeItem(at: music)
    }
    try? FileManager.default.removeItem(at: file)
  }

  /// Copies a soundtrack next to the show so the library keeps working when the original file moves.
  private static func copyMusic(_ src: URL, id: String) -> String? {
    let name = "\(id)-music.\(src.pathExtension.isEmpty ? "m4a" : src.pathExtension)"
    let dst = folder.appendingPathComponent(name)
    if src.standardizedFileURL == dst.standardizedFileURL { return name }
    try? FileManager.default.removeItem(at: dst)
    guard (try? FileManager.default.copyItem(at: src, to: dst)) != nil else { return nil }
    return name
  }

  private static func defaultName(_ body: [String: Any]) -> String {
    let scenes = body["scenes"] as? [[String: Any]] ?? []
    if scenes.count == 1, let text = scenes[0]["text"] as? String { return text }
    let kind = scenes.count == 1 ? ((scenes[0]["type"] as? String) == "pixel_art" ? "Picture" : "Animation") : "Show"
    let f = DateFormatter()
    f.dateFormat = "d MMM HH:mm"
    return "\(kind) \(f.string(from: Date()))"
  }

  private static func write(_ json: [String: Any], to file: URL) {
    guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) else { return }
    try? data.write(to: file, options: .atomic)
  }
}

/// Loops a soundtrack on the Mac's current audio output while a show plays.
final class MusicPlayer {
  private var player: AVAudioPlayer?
  private var average: Float = 0
  private var lastBeat = Date.distantPast

  func play(_ url: URL, loop: Bool, volume: Float) -> Bool {
    stop()
    guard let p = try? AVAudioPlayer(contentsOf: url) else { return false }
    p.numberOfLoops = loop ? -1 : 0
    p.volume = volume
    p.isMeteringEnabled = true
    average = 0
    p.play()
    player = p
    return true
  }

  var currentTime: TimeInterval { player?.currentTime ?? 0 }

  /// How long sound takes from the player to the speaker on the current output device, as Core Audio reports it.
  static func outputLatency() -> TimeInterval {
    var device = AudioObjectID(0)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return 0 }
    func u32(_ selector: AudioObjectPropertySelector, _ object: AudioObjectID, scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> UInt32 {
      var v: UInt32 = 0, sz = UInt32(MemoryLayout<UInt32>.size)
      var a = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
      return AudioObjectGetPropertyData(object, &a, 0, nil, &sz, &v) == noErr ? v : 0
    }
    var rate: Float64 = 0
    var rsz = UInt32(MemoryLayout<Float64>.size)
    var raddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(device, &raddr, 0, nil, &rsz, &rate) == noErr, rate > 0 else { return 0 }
    var frames = u32(kAudioDevicePropertyLatency, device) + u32(kAudioDevicePropertySafetyOffset, device) + u32(kAudioDevicePropertyBufferFrameSize, device)
    var ssz: UInt32 = 0
    var saddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    if AudioObjectGetPropertyDataSize(device, &saddr, 0, nil, &ssz) == noErr, ssz >= UInt32(MemoryLayout<AudioStreamID>.size) {
      var streams = [AudioStreamID](repeating: 0, count: Int(ssz) / MemoryLayout<AudioStreamID>.size)
      if AudioObjectGetPropertyData(device, &saddr, 0, nil, &ssz, &streams) == noErr, let first = streams.first {
        frames += u32(kAudioStreamPropertyLatency, first, scope: kAudioObjectPropertyScopeGlobal)
      }
    }
    return Double(frames) / rate
  }

  static func outputDeviceName() -> String {
    var device = AudioObjectID(0)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return "" }
    var name: Unmanaged<CFString>?
    var nsz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    var naddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(device, &naddr, 0, nil, &nsz, &name) == noErr, let n = name?.takeRetainedValue() else { return "" }
    return n as String
  }
  var duration: TimeInterval { player?.duration ?? 0 }

  func setVolume(_ v: Float) { player?.volume = v }
  func stop() { player?.stop(); player = nil }
  var isPlaying: Bool { player?.isPlaying ?? false }

  /// Loudness from 0 to 1, and whether this moment is a beat: a jump well above the recent average.
  func sample() -> (level: Float, beat: Bool) {
    guard let p = player, p.isPlaying else { return (0, false) }
    p.updateMeters()
    let db = max(p.averagePower(forChannel: 0), p.peakPower(forChannel: 0) - 6)
    let level = max(0, min(1, (db + 40) / 40))
    let now = Date()
    let beat = level > 0.3 && level > average * 1.15 + 0.04 && now.timeIntervalSince(lastBeat) > 0.22
    if beat { lastBeat = now }
    average = average * 0.85 + level * 0.15
    return (level, beat)
  }
}
