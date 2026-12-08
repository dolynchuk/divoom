import Foundation

/// Builds a playable clip from a JSON scene list: pixel art, frame animations and text, joined by transitions.
enum Sequence {
  struct Failure: Error { let message: String }

  static let transitions = ["cut", "fade", "dissolve", "wipe", "slide_left", "slide_right", "slide_up", "slide_down"]

  /// Each scene as its own looping clip with its energy tag (0 calm to 1 lively, default 0.5) and whether it steps one frame per beat.
  static func buildScenes(_ json: [String: Any]) throws -> [(clip: Clip, energy: Double, onBeat: Bool)] {
    guard let scenes = json["scenes"] as? [[String: Any]], !scenes.isEmpty else { throw Failure(message: "scenes must be a non-empty array") }
    let basePalette = try palette(json["palette"], base: [".": .black, " ": .black])
    return try scenes.map { scene in
      var clip = try build(scene: scene, palette: basePalette)
      clip.loop = true
      clip.loopFrom = min(max(0, (scene["loop_from"] as? NSNumber)?.intValue ?? 0), max(0, clip.frames.count - 1))
      clip.stepsPerBeat = min(max((scene["steps_per_beat"] as? NSNumber)?.intValue ?? 1, 1), 4)
      return (clip, (scene["energy"] as? NSNumber)?.doubleValue ?? 0.5, scene["on_beat"] as? Bool ?? false)
    }
  }

  static func build(_ json: [String: Any]) throws -> Clip {
    if let path = json["path"] as? String {
      let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
      guard let data = try? Data(contentsOf: url) else { throw Failure(message: "cannot read \(path)") }
      guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure(message: "\(path) is not a JSON object") }
      return try build(obj)
    }
    guard let scenes = json["scenes"] as? [[String: Any]], !scenes.isEmpty else { throw Failure(message: "scenes must be a non-empty array") }
    let basePalette = try palette(json["palette"], base: [".": .black, " ": .black])
    var clip = Clip(frames: [], delays: [], loop: (json["loop"] as? Bool) ?? true)
    for (i, scene) in scenes.enumerated() {
      do {
        let part = try build(scene: scene, palette: basePalette)
        let kind = (scene["transition"] as? String) ?? "cut"
        guard transitions.contains(kind) else { throw Failure(message: "transition must be one of \(transitions.joined(separator: ", "))") }
        if kind != "cut", let first = part.frames.first {
          let from = clip.frames.last ?? [RGB](repeating: .black, count: 256)
          let steps = min(max((scene["transition_frames"] as? NSNumber)?.intValue ?? 8, 2), 32)
          let tween = transition(from, first, kind: kind, steps: steps)
          clip.frames += tween
          clip.delays += Array(repeating: 0.045, count: tween.count)
        }
        clip.frames += part.frames
        clip.delays += part.delays
      } catch let f as Failure {
        throw Failure(message: "scene \(i): \(f.message)")
      }
    }
    if clip.frames.count == 1 { clip.loop = false }
    return clip
  }

  private static func build(scene: [String: Any], palette base: [Character: RGB]) throws -> Clip {
    let pal = try palette(scene["palette"], base: base)
    let number = { (k: String) in (scene[k] as? NSNumber)?.doubleValue }
    switch scene["type"] as? String {
    case "tv":
      guard let source = scene["source"] as? String, let clip = TVScene.clip(source: source) else { throw Failure(message: "tv scene could not be read") }
      return clip
    case "pixel_art":
      return Clip(frames: [try frame(rows: scene["rows"], palette: pal)], delays: [max(0.05, number("duration") ?? 2)])
    case "animation":
      guard let raw = scene["frames"] as? [Any], !raw.isEmpty else { throw Failure(message: "frames is required") }
      let frames = try raw.enumerated().map { i, f in
        do { return try frame(rows: f, palette: pal) } catch let e as Failure { throw Failure(message: "frame \(i): \(e.message)") }
      }
      let fps = min(max(number("fps") ?? 8, 1), 30)
      var delays = Array(repeating: 1 / fps, count: frames.count)
      if let ms = scene["durations"] as? [NSNumber] {
        for (i, d) in ms.prefix(frames.count).enumerated() { delays[i] = max(0.03, d.doubleValue / 1000) }
      }
      let times = min(max(Int(number("repeat") ?? 1), 1), 50)
      return Clip(frames: Array([[[RGB]]](repeating: frames, count: times).joined()), delays: Array([[Double]](repeating: delays, count: times).joined()))
    case "text":
      guard let text = scene["text"] as? String, !text.isEmpty else { throw Failure(message: "text is required") }
      let colorName = (scene["color"] as? String) ?? "ffffff"
      let rainbow = colorName == "rainbow"
      guard rainbow || RGB(hex: colorName) != nil else { throw Failure(message: "color must be hex or rainbow") }
      let bg = (scene["background"] as? String).flatMap(RGB.init(hex:)) ?? .black
      var clip = Media.marquee(text, color: RGB(hex: colorName) ?? .white, background: bg, speed: number("speed") ?? 22,
                               large: (scene["size"] as? String) == "large", loop: false, rainbow: rainbow)
      if clip.frames.count == 1 { clip.delays = [max(0.05, number("duration") ?? 2)] }
      let times = min(max(Int(number("repeat") ?? 1), 1), 20)
      clip.frames = Array([[[RGB]]](repeating: clip.frames, count: times).joined())
      clip.delays = Array([[Double]](repeating: clip.delays, count: times).joined())
      return clip
    default:
      throw Failure(message: "type must be pixel_art, animation or text")
    }
  }

  static func palette(_ any: Any?, base: [Character: RGB]) throws -> [Character: RGB] {
    var out = base
    guard let any else { return out }
    guard let dict = any as? [String: String] else { throw Failure(message: "palette must map single characters to hex colors") }
    for (k, v) in dict {
      guard k.count == 1, let ch = k.first, let c = RGB(hex: v) else { throw Failure(message: "bad palette entry \"\(k)\": \"\(v)\"") }
      out[ch] = c
    }
    return out
  }

  static func frame(rows any: Any?, palette: [Character: RGB]) throws -> [RGB] {
    guard let rows = any as? [String] else { throw Failure(message: "rows must be an array of 16 strings") }
    guard rows.count == 16 else { throw Failure(message: "needs 16 rows, got \(rows.count)") }
    var out: [RGB] = []
    for (y, row) in rows.enumerated() {
      let chars = Array(row)
      guard chars.count == 16 else { throw Failure(message: "row \(y) has \(chars.count) characters, needs 16") }
      for ch in chars {
        guard let c = palette[ch] else { throw Failure(message: "character '\(ch)' in row \(y) is not in palette") }
        out.append(c)
      }
    }
    return out
  }

  static func transition(_ a: [RGB], _ b: [RGB], kind: String, steps: Int) -> [[RGB]] {
    (1..<steps).map { k in
      let t = Double(k) / Double(steps)
      switch kind {
      case "fade":
        let (src, f) = t < 0.5 ? (a, 1 - t * 2) : (b, t * 2 - 1)
        return src.map { RGB(UInt8(Double($0.r) * f), UInt8(Double($0.g) * f), UInt8(Double($0.b) * f)) }
      case "dissolve":
        let shown = Int(t * 256)
        let reveal = Set(order.prefix(shown))
        return (0..<256).map { reveal.contains($0) ? b[$0] : a[$0] }
      case "wipe":
        let edge = Int(t * 16)
        return (0..<256).map { $0 % 16 < edge ? b[$0] : a[$0] }
      default:
        let off = Int(t * 16)
        return (0..<256).map { i in
          let x = i % 16, y = i / 16
          switch kind {
          case "slide_left": return x + off < 16 ? a[y * 16 + x + off] : b[y * 16 + x + off - 16]
          case "slide_right": return x - off >= 0 ? a[y * 16 + x - off] : b[y * 16 + x - off + 16]
          case "slide_up": return y + off < 16 ? a[(y + off) * 16 + x] : b[(y + off - 16) * 16 + x]
          default: return y - off >= 0 ? a[(y - off) * 16 + x] : b[(y - off + 16) * 16 + x]
          }
        }
      }
    }
  }

  private static let order: [Int] = {
    var seed: UInt64 = 0x9E3779B97F4A7C15
    return (0..<256).map { i -> (Int, UInt64) in
      seed = seed &* 6364136223846793005 &+ 1442695040888963407
      return (i, seed)
    }.sorted { $0.1 < $1.1 }.map(\.0)
  }()
}
