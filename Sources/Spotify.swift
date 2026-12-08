import AppKit
import AudioToolbox
import CoreAudio
import Foundation

/// Seconds on the host clock that Core Audio timestamps use.
enum HostClock {
  static let ticksToSeconds: Double = {
    var tb = mach_timebase_info()
    mach_timebase_info(&tb)
    return Double(tb.numer) / Double(tb.denom) / 1e9
  }()
  static func now() -> Double { Double(mach_absolute_time()) * ticksToSeconds }
  static func seconds(_ hostTime: UInt64) -> Double { Double(hostTime) * ticksToSeconds }
}

/// Drives the Spotify desktop app through Apple events.
enum SpotifyApp {
  struct NowPlaying: Equatable { var running = false; var playing = false; var track = ""; var artist = ""; var id = ""; var position: Double = 0 }

  @discardableResult
  private static func run(_ source: String) -> String? {
    var error: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
    return error == nil ? (result?.stringValue ?? "") : nil
  }

  static func nowPlaying() -> NowPlaying {
    let script = """
    if application "Spotify" is running then
      tell application "Spotify"
        try
          return (player state as string) & "\t" & (name of current track) & "\t" & (artist of current track) & "\t" & (id of current track) & "\t" & (player position as string)
        on error
          return (player state as string) & "\t\t\t\t0"
        end try
      end tell
    end if
    return ""
    """
    guard let out = run(script), !out.isEmpty else { return NowPlaying() }
    let p = out.components(separatedBy: "\t")
    return NowPlaying(running: true, playing: p[0] == "playing", track: p[safe: 1] ?? "", artist: p[safe: 2] ?? "", id: p[safe: 3] ?? "",
                      position: Double((p[safe: 4] ?? "0").replacingOccurrences(of: ",", with: ".")) ?? 0)
  }

  static func playPause() { run("tell application \"Spotify\" to playpause") }
  static func next() { run("tell application \"Spotify\" to next track") }
  static func previous() { run("tell application \"Spotify\" to previous track") }

  /// Accepts a spotify: URI or an open.spotify.com link.
  static func play(_ link: String) -> Bool {
    let uri = toURI(link)
    guard !uri.isEmpty else { return false }
    return run("tell application \"Spotify\" to play track \"\(uri)\"") != nil
  }

  static func toURI(_ link: String) -> String {
    let s = link.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("spotify:") { return s }
    guard let url = URL(string: s), url.host?.contains("spotify.com") == true else { return "" }
    let parts = url.pathComponents.filter { $0 != "/" && !$0.hasPrefix("intl-") }
    guard parts.count >= 2 else { return "" }
    return "spotify:\(parts[0]):\(parts[1])"
  }
}

/// Listens to the Spotify app's sound through a Core Audio process tap. Audio is analysed in memory and never stored.
final class SpotifyTap {
  private var tapID = AudioObjectID(kAudioObjectUnknown)
  private var aggregateID = AudioObjectID(kAudioObjectUnknown)
  private var procID: AudioDeviceIOProcID?
  private let queue = DispatchQueue(label: "divoom.spotify.tap", qos: .userInteractive)
  private(set) var sampleRate: Double = 48000

  /// Called on the tap queue with mono samples and the host time of the first one.
  var onSamples: (UnsafeBufferPointer<Float>, Double) -> Void = { _, _ in }

  private static func spotifyProcesses() -> [AudioObjectID] {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
    var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &list) == noErr else { return [] }
    return list.filter { obj in
      var a = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      var name: Unmanaged<CFString>?
      var sz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
      guard AudioObjectGetPropertyData(obj, &a, 0, nil, &sz, &name) == noErr, let id = name?.takeRetainedValue() as String? else { return false }
      return id.hasPrefix("com.spotify.client")
    }
  }

  private static func defaultOutputUID() -> String? {
    var device = AudioObjectID(0)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return nil }
    var uid: Unmanaged<CFString>?
    var usz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    var uaddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(device, &uaddr, 0, nil, &usz, &uid) == noErr else { return nil }
    return uid?.takeRetainedValue() as String?
  }

  /// Starts listening. Returns nil on success, or what went wrong.
  func start() -> String? {
    stop()
    let processes = Self.spotifyProcesses()
    guard !processes.isEmpty else { return "Spotify isn't making sound yet. Start a song in Spotify." }
    let desc = CATapDescription(stereoMixdownOfProcesses: processes)
    desc.uuid = UUID()
    desc.muteBehavior = .unmuted
    desc.isPrivate = true
    guard AudioHardwareCreateProcessTap(desc, &tapID) == noErr else { return "Could not listen to Spotify. Allow Divoom Control in System Settings > Privacy & Security > Screen & System Audio Recording." }

    var format = AudioStreamBasicDescription()
    var fsz = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    var faddr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    if AudioObjectGetPropertyData(tapID, &faddr, 0, nil, &fsz, &format) == noErr, format.mSampleRate > 0 { sampleRate = format.mSampleRate }

    guard let outputUID = Self.defaultOutputUID() else { stop(); return "No sound output device." }
    let aggregate: [String: Any] = [
      kAudioAggregateDeviceNameKey: "Divoom Spotify listener",
      kAudioAggregateDeviceUIDKey: UUID().uuidString,
      kAudioAggregateDeviceMainSubDeviceKey: outputUID,
      kAudioAggregateDeviceIsPrivateKey: true,
      kAudioAggregateDeviceIsStackedKey: false,
      kAudioAggregateDeviceTapAutoStartKey: true,
      kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
      kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
    ]
    guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID) == noErr else { stop(); return "Could not set up the Spotify listener." }

    let rate = sampleRate
    var mono: [Float] = []
    let status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [weak self] _, input, inputTime, _, _ in
      guard let self else { return }
      let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
      guard let first = list.first, let data = first.mData else { return }
      let channels = Int(first.mNumberChannels)
      let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size / max(1, channels)
      guard frames > 0 else { return }
      if mono.count < frames { mono = [Float](repeating: 0, count: frames) }
      let samples = data.assumingMemoryBound(to: Float.self)
      if list.count > 1 {
        for i in 0..<frames {
          var sum: Float = 0
          for b in list { if let d = b.mData { sum += d.assumingMemoryBound(to: Float.self)[i] } }
          mono[i] = sum / Float(list.count)
        }
      } else {
        for i in 0..<frames {
          var sum: Float = 0
          for c in 0..<channels { sum += samples[i * channels + c] }
          mono[i] = sum / Float(max(1, channels))
        }
      }
      let host = inputTime.pointee.mFlags.contains(.hostTimeValid) ? HostClock.seconds(inputTime.pointee.mHostTime) : HostClock.now() - Double(frames) / rate
      mono.withUnsafeBufferPointer { self.onSamples(UnsafeBufferPointer(rebasing: $0[0..<frames]), host) }
    }
    guard status == noErr, AudioDeviceStart(aggregateID, procID) == noErr else { stop(); return "Could not start listening to Spotify. Allow Divoom Control in System Settings > Privacy & Security > Screen & System Audio Recording." }
    return nil
  }

  func stop() {
    if aggregateID != kAudioObjectUnknown {
      if let procID { AudioDeviceStop(aggregateID, procID); AudioDeviceDestroyIOProcID(aggregateID, procID) }
      AudioHardwareDestroyAggregateDevice(aggregateID)
    }
    if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
    procID = nil
    aggregateID = AudioObjectID(kAudioObjectUnknown)
    tapID = AudioObjectID(kAudioObjectUnknown)
  }

  deinit { stop() }
}
