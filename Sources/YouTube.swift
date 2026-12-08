import AVFoundation
import Foundation

/// Streams a YouTube video to the display. yt-dlp downloads the stream and the app passes it to ffmpeg,
/// which scales it to 16 × 16 in real time; YouTube refuses stream URLs fetched by other clients.
/// The first pass keeps a copy of the small stream so repeats play from disk without a gap.
final class VideoStream {
  struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
  }

  private var processes: [Process] = []
  private var player: AVPlayer?
  private var stopped = false
  private let lock = NSLock()
  private var inFlight = false
  private let work = FileManager.default.temporaryDirectory.appendingPathComponent("divoom-video-\(UUID().uuidString)")

  static func tool(_ name: String) -> String? {
    let dirs = ["/opt/homebrew/bin", "/usr/local/bin"] + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
    return dirs.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  private static let videoFormat = "bv*[height<=240][vcodec!=none]/wv*/w"

  /// Starts playback. `onStart` gets the title when the first frame shows; `onEnd` gets an error if it never started.
  func start(url: String, sound: Bool, volume: Float, fps: Int, loop: @escaping () -> Bool,
             onStart: @escaping (String) -> Void, onFrame: @escaping ([RGB]) -> Void, onEnd: @escaping (Failure?) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      do {
        guard let ytdlp = Self.tool("yt-dlp") else { throw Failure("yt-dlp is not installed. Run: brew install yt-dlp") }
        guard let ffmpeg = Self.tool("ffmpeg") else { throw Failure("ffmpeg is not installed. Run: brew install ffmpeg") }
        if isStopped { return }
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let titleFile = work.appendingPathComponent("title.txt")
        let cache = work.appendingPathComponent("video.bin")
        let audioFile = sound ? try downloadAudio(ytdlp, url) : nil

        let source = Process()
        source.executableURL = URL(fileURLWithPath: ytdlp)
        source.arguments = ["--no-playlist", "--no-warnings", "-q", "--no-part", "-f", Self.videoFormat,
                            "--print-to-file", "%(title)s", titleFile.path, "-o", "-", url]
        let sourceOut = Pipe(), sourceErr = Pipe()
        source.standardOutput = sourceOut
        source.standardError = sourceErr
        let (decoder, decoderIn, decoderOut, decoderErr) = makeDecoder(ffmpeg, input: nil, fps: fps)
        try source.run()
        try decoder.run()
        track([source, decoder])
        if isStopped { return }

        FileManager.default.createFile(atPath: cache.path, contents: nil)
        let cacheHandle = try FileHandle(forWritingTo: cache)
        DispatchQueue.global(qos: .userInitiated).async {
          let reader = sourceOut.fileHandleForReading
          let writer = decoderIn!.fileHandleForWriting
          while true {
            let chunk = reader.availableData
            if chunk.isEmpty { break }
            cacheHandle.write(chunk)
            try? writer.write(contentsOf: chunk)
          }
          try? cacheHandle.close()
          try? writer.close()
        }

        var announced = false
        let startAudio = { [weak self] in
          guard let self, let audioFile else { return }
          DispatchQueue.main.async {
            if let p = self.player {
              p.seek(to: .zero)
              p.play()
            } else {
              let p = AVPlayer(url: audioFile)
              p.volume = volume
              p.play()
              self.player = p
            }
          }
        }
        let announce = { [weak self] in
          guard let self, !announced else { return }
          announced = true
          startAudio()
          let title = (try? String(contentsOf: titleFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          DispatchQueue.main.async { if !self.stopped { onStart(title.isEmpty ? url : title) } }
        }

        let frames = pump(decoderOut, onFirst: announce, onFrame: onFrame)
        decoder.waitUntilExit()
        source.waitUntilExit()
        if frames == 0 {
          let err = [sourceErr, decoderErr].map { String(decoding: $0.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }
            .joined(separator: "\n").split(separator: "\n").last.map(String.init)
          throw Failure(err ?? "the video produced no frames")
        }

        while !isStopped, source.terminationStatus == 0, DispatchQueue.main.sync(execute: loop) {
          let (again, _, out, _) = makeDecoder(ffmpeg, input: cache, fps: fps)
          try again.run()
          track([again])
          startAudio()
          if pump(out, onFirst: {}, onFrame: onFrame) == 0 { break }
          again.waitUntilExit()
        }
        DispatchQueue.main.async { if !self.stopped { onEnd(nil) } }
      } catch let f as Failure {
        DispatchQueue.main.async { if !self.stopped { onEnd(f) } }
      } catch {
        DispatchQueue.main.async { if !self.stopped { onEnd(Failure("\(error)")) } }
      }
    }
  }

  private var isStopped: Bool {
    lock.lock(); defer { lock.unlock() }
    return stopped
  }

  private func track(_ list: [Process]) {
    lock.lock()
    processes = list
    let cancelled = stopped
    lock.unlock()
    if cancelled { list.forEach { if $0.isRunning { $0.terminate() } } }
  }

  private func makeDecoder(_ ffmpeg: String, input: URL?, fps: Int) -> (Process, Pipe?, Pipe, Pipe) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: ffmpeg)
    p.arguments = ["-loglevel", "error", "-re", "-i", input?.path ?? "pipe:0", "-an",
                   "-vf", "fps=\(fps),scale=w='if(gt(a,1),-2,16)':h='if(gt(a,1),16,-2)':flags=area,crop=16:16:(iw-16)/2:(ih-16)/2,eq=saturation=1.5:contrast=1.15",
                   "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    let inPipe = input == nil ? Pipe() : nil
    let out = Pipe(), err = Pipe()
    if let inPipe { p.standardInput = inPipe }
    p.standardOutput = out
    p.standardError = err
    return (p, inPipe, out, err)
  }

  /// Reads raw frames until the decoder ends, dropping frames while Bluetooth is still busy with the last one.
  private func pump(_ out: Pipe, onFirst: () -> Void, onFrame: @escaping ([RGB]) -> Void) -> Int {
    var frames = 0
    var buffer = Data()
    let handle = out.fileHandleForReading
    while true {
      let chunk = handle.availableData
      if chunk.isEmpty { break }
      buffer.append(chunk)
      var latest: [RGB]?
      while buffer.count >= 768 {
        latest = Self.quantize(buffer.prefix(768))
        buffer.removeFirst(768)
        frames += 1
      }
      guard let frame = latest else { continue }
      onFirst()
      lock.lock()
      let busy = inFlight
      inFlight = true
      lock.unlock()
      if busy { continue }
      DispatchQueue.main.async {
        if !self.stopped { onFrame(frame) }
        self.lock.lock(); self.inFlight = false; self.lock.unlock()
      }
    }
    return frames
  }

  private func downloadAudio(_ ytdlp: String, _ url: String) throws -> URL {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: ytdlp)
    p.arguments = ["--no-playlist", "--no-warnings", "-q", "-f", "ba[ext=m4a]/ba", "-o", work.appendingPathComponent("audio.%(ext)s").path,
                   "--print", "after_move:filepath", url]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    try p.run()
    track([p])
    let path = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    p.waitUntilExit()
    guard p.terminationStatus == 0, !path.isEmpty else { throw Failure("could not download the audio") }
    return URL(fileURLWithPath: path)
  }

  func setVolume(_ v: Float) { player?.volume = v }

  func stop() {
    lock.lock()
    stopped = true
    let running = processes
    lock.unlock()
    running.forEach { if $0.isRunning { $0.terminate() } }
    player?.pause()
    player = nil
    try? FileManager.default.removeItem(at: work)
  }

  /// Reduces colors to 8 levels per channel so each Bluetooth frame stays small.
  private static func quantize(_ raw: Data) -> [RGB] {
    let bytes = [UInt8](raw)
    func q(_ v: UInt8) -> UInt8 {
      let level: Int = (Int(v) * 7 + 127) / 255
      return UInt8(level * 255 / 7)
    }
    return (0..<256).map { i in RGB(q(bytes[i * 3]), q(bytes[i * 3 + 1]), q(bytes[i * 3 + 2])) }
  }
}
