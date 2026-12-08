import Foundation
import simd

/// A TV channel scene in a compact scene language. Claude writes a few lines; this Mac renders depth, light and motion.
struct TVScene {
  var caption = ""
  var seconds = 6.0
  var top = RGB.black
  var bottom = RGB.black
  var horizon = 10.0
  var zoom: [Double] = []
  var shake = 0.0
  var items: [Item] = []
  var source: [String] = []

  /// The scene in Claude's scene language, as saved in the library.
  var text: String { (["# \(caption)"] + source).joined(separator: "\n") }

  private static var cache: [String: Clip] = [:]
  private static let cacheLock = NSLock()

  /// Renders saved scene text, reusing earlier renders.
  static func clip(source: String) -> Clip? {
    cacheLock.lock(); defer { cacheLock.unlock() }
    if let c = cache[source] { return c }
    guard let scene = parse(source).first else { return nil }
    let c = scene.clip()
    cache[source] = c
    return c
  }

  struct Item {
    var op: String
    var n: [Double] = []
    var c: [RGB] = []
    var word = ""
    var sprite: [[RGB?]] = []
    var dx = 0.0, dy = 0.0
    var spinY = 0.0, spinX = 0.0
    var bob = false, blink = false
    func num(_ i: Int, _ d: Double) -> Double { i < n.count ? n[i] : d }
    func col(_ i: Int, _ d: RGB) -> RGB { i < c.count ? c[i] : d }
  }

  static let fps = 12.0

  /// Argument shapes per layer: n number, c color, w word, T the rest as text. Arguments after | are optional.
  static let signatures: [String: String] = [
    "r": "nnnnc", "o": "nnnc", "l": "nnnnc", "p": "nnc", "t": "ncT", "f": "c|n", "w": "c",
    "sun": "nnnc|c", "retrosun": "nnnc|c", "grid": "c|n", "ground": "c|c", "mtn": "c|nn", "city": "c|nnc", "warp": "c|n",
    "tunnel": "c|cn", "water": "c", "fog": "c|n", "glow": "|n", "cloud": "nnnc", "fire": "nnn",
    "aurora": "c|c", "obj": "wnnnc|c", "road": "c|cnn", "lamps": "c|n",
  ]

  /// Parses Claude's reply into scenes, skipping any line it cannot read.
  static func parse(_ text: String) -> [TVScene] {
    var scenes: [TVScene] = []
    var cur: TVScene?
    for raw in text.split(separator: "\n") {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("#") {
        if let c = cur, !c.items.isEmpty { scenes.append(c) }
        cur = TVScene(caption: String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces))
        continue
      }
      guard cur != nil else { continue }
      var w = line.split(separator: " ").map(String.init)
      if let label = w.first?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":")), categoryLabels.contains(label) { w.removeFirst() }
      guard !w.isEmpty else { continue }
      cur!.source.append(line)
      let op = w.removeFirst().lowercased()
      switch op {
      case "s":
        if let s = w.first.flatMap(Double.init) { cur!.seconds = min(max(s, 3), 10) }
        if w.count > 1, let c = color(w[1]) { cur!.top = c; cur!.bottom = c }
        if w.count > 2, let c = color(w[2]) { cur!.bottom = c }
      case "hz": if let y = w.first.flatMap(Double.init) { cur!.horizon = min(max(y, 2), 15) }
      case "zoom": cur!.zoom = w.compactMap(Double.init)
      case "shake": cur!.shake = w.first.flatMap(Double.init) ?? 0.5
      case "m", "b", "k", "spin":
        guard !cur!.items.isEmpty else { continue }
        applyMods([op] + w, to: &cur!.items[cur!.items.count - 1])
      case "g":
        guard w.count >= 4, let x = Double(w[0]), let y = Double(w[1]) else { continue }
        var pal: [Character: RGB] = [:]
        for entry in w[2].split(separator: ",") {
          let kv = entry.split(separator: "=")
          if kv.count == 2, let ch = kv[0].first, let c = color(String(kv[1])) { pal[ch] = c }
        }
        var item = Item(op: "g", n: [x, y])
        item.sprite = w[3].split(separator: "/").prefix(12).map { row in row.prefix(12).map { pal[$0] } }
        applyMods(Array(w.dropFirst(4)), to: &item)
        cur!.items.append(item)
      default:
        if let item = parseItem(op, w) { cur!.items.append(item) }
      }
    }
    if let c = cur, !c.items.isEmpty { scenes.append(c) }
    return scenes
  }

  private static let modWords: Set<String> = ["m", "b", "k", "spin"]

  /// Group names from the system prompt that a model sometimes copies in front of a layer, as in "sky sun 5 6 2 fff".
  private static let categoryLabels: Set<String> = ["sky", "land", "3d", "2d", "weather", "finish", "stylized", "motion"]

  private static func parseItem(_ op: String, _ w: [String]) -> Item? {
    guard let sig = signatures[op] else { return nil }
    var item = Item(op: op)
    var i = 0
    var optional = false
    for kind in sig {
      if kind == "|" { optional = true; continue }
      guard i < w.count, !modWords.contains(w[i]) else {
        if optional { break }
        return nil
      }
      switch kind {
      case "n":
        guard let v = Double(w[i]) else { if optional { break } else { return nil } }
        item.n.append(v)
      case "c":
        guard let c = color(w[i]) else { if optional { break } else { return nil } }
        item.c.append(c)
      case "w": item.word = w[i].lowercased()
      case "T":
        item.word = w[i...].joined(separator: " ").uppercased()
        return item
      default: break
      }
      i += 1
    }
    applyMods(Array(w[min(i, w.count)...]), to: &item)
    return item
  }

  private static func applyMods(_ mods: [String], to item: inout Item) {
    var i = 0
    func num(_ k: Int) -> Double { k < mods.count ? Double(mods[k]) ?? 0 : 0 }
    while i < mods.count {
      switch mods[i] {
      case "m": item.dx = num(i + 1); item.dy = num(i + 2); i += 2
      case "spin": item.spinY = num(i + 1); item.spinX = num(i + 2); i += 2
      case "b": item.bob = true
      case "k": item.blink = true
      default: break
      }
      i += 1
    }
  }

  static func color(_ s: String) -> RGB? {
    var h = s.trimmingCharacters(in: CharacterSet(charactersIn: "#,"))
    if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
    return RGB(hex: h)
  }

  // MARK: Rendering

  func clip() -> Clip {
    let count = Int(seconds * Self.fps)
    let frames = (0..<count).map { frame(at: Double($0) / Self.fps) }
    return Clip(frames: frames, delays: [Double](repeating: 1 / Self.fps, count: count), loop: false)
  }

  func frame(at t: Double) -> [RGB] {
    let c = TVCanvas(scene: self, t: t)
    c.render()
    return c.downsample()
  }

  /// TV static shown while the first scenes are on their way.
  static func noise(frames: Int = 12) -> Clip {
    var rng = Seeded(42)
    let f = (0..<frames).map { _ in (0..<256).map { _ -> RGB in let v = UInt8(rng.next(120)); return RGB(v, v, v) } }
    return Clip(frames: f, delays: [Double](repeating: 0.08, count: frames))
  }
}

typealias V3 = SIMD3<Float>

/// Draws one frame at 4× resolution so shapes, 3D edges and light come out smooth on the 16 × 16 grid.
final class TVCanvas {
  static let s = 4
  static let w = 64
  let scene: TVScene
  let t: Float
  let hz: Float
  var buf = [V3](repeating: .zero, count: 64 * 64)
  private var roadCurve: Float = 0
  private var roadSpeed: Float = 1
  private let light = simd_normalize(V3(-0.45, 0.75, -0.55))

  init(scene: TVScene, t: Double) {
    self.scene = scene
    self.t = Float(t)
    hz = Float(scene.horizon) * 4
  }

  static func v(_ c: RGB) -> V3 { V3(Float(c.r), Float(c.g), Float(c.b)) / 255 }

  func render() {
    let top = Self.v(scene.top), bottom = Self.v(scene.bottom)
    for y in 0..<64 {
      let c = simd_mix(top, bottom, V3(repeating: Float(y) / 63))
      for x in 0..<64 { buf[y * 64 + x] = c }
    }
    for (index, item) in scene.items.enumerated() {
      if item.blink, Int(t * 2) % 2 == 1 { continue }
      draw(item, index: index)
    }
    applyCamera()
  }

  // MARK: Pixels

  @inline(__always) func put(_ x: Int, _ y: Int, _ c: V3, _ a: Float = 1) {
    guard x >= 0, x < 64, y >= 0, y < 64 else { return }
    let i = y * 64 + x
    buf[i] = a >= 1 ? c : buf[i] + (c - buf[i]) * a
  }

  @inline(__always) func add(_ x: Int, _ y: Int, _ c: V3) {
    guard x >= 0, x < 64, y >= 0, y < 64 else { return }
    buf[y * 64 + x] += c
  }

  @inline(__always) func get(_ x: Int, _ y: Int) -> V3 {
    buf[min(max(y, 0), 63) * 64 + min(max(x, 0), 63)]
  }

  /// One LED pixel, crisp.
  func block(_ lx: Float, _ ly: Float, _ c: V3, _ a: Float = 1) {
    let x0 = Int((lx * 4).rounded()), y0 = Int((ly * 4).rounded())
    for y in y0..<(y0 + 4) { for x in x0..<(x0 + 4) { put(x, y, c, a) } }
  }

  func disc(_ cx: Float, _ cy: Float, _ r: Float, _ c: V3, _ a: Float = 1) {
    let x0 = Int(cx - r - 1), x1 = Int(cx + r + 1), y0 = Int(cy - r - 1), y1 = Int(cy + r + 1)
    guard x1 >= 0, x0 < 64, y1 >= 0, y0 < 64 else { return }
    for y in max(y0, 0)...min(y1, 63) {
      for x in max(x0, 0)...min(x1, 63) {
        let dx = Float(x) + 0.5 - cx, dy = Float(y) + 0.5 - cy
        if dx * dx + dy * dy <= r * r { put(x, y, c, a) }
      }
    }
  }

  func line(_ x1: Float, _ y1: Float, _ x2: Float, _ y2: Float, _ c: V3, width: Float = 2, _ a: Float = 1) {
    let steps = max(Int(max(abs(x2 - x1), abs(y2 - y1))), 1)
    for i in 0...steps {
      let f = Float(i) / Float(steps)
      disc(x1 + (x2 - x1) * f, y1 + (y2 - y1) * f, width / 2, c, a)
    }
  }

  // MARK: Layers

  private func draw(_ it: TVScene.Item, index: Int) {
    let c0 = Self.v(it.col(0, .white)), c1 = Self.v(it.col(1, .white))
    let scroll = Float(it.dx) * t
    let bob: Float = it.bob ? sin(t * .pi * 2) * 0.8 : 0
    let seedBase = UInt64(index &* 7919 &+ 13)

    /// Draws a movable 2D shape, wrapping around the edges when it moves.
    func movable(_ body: (Float, Float) -> Void) {
      let moving = it.dx != 0 || it.dy != 0
      var ox = Float(it.dx) * t, oy = Float(it.dy) * t
      guard moving else { body(0, bob); return }
      ox = ox.truncatingRemainder(dividingBy: 16); oy = oy.truncatingRemainder(dividingBy: 16)
      if ox > 0 { ox -= 16 }
      if oy > 0 { oy -= 16 }
      for wx in [ox, ox + 16, ox + 32] where it.dx != 0 || wx == ox + 16 {
        for wy in [oy, oy + 16, oy + 32] where it.dy != 0 || wy == oy + 16 {
          body(it.dx != 0 ? wx : 0, (it.dy != 0 ? wy : 0) + bob)
        }
      }
    }

    switch it.op {
    case "r":
      movable { ox, oy in
        let x0 = Int(((Float(it.num(0, 0)) + ox) * 4).rounded()), y0 = Int(((Float(it.num(1, 0)) + oy) * 4).rounded())
        let w = Int(Float(it.num(2, 1)) * 4), h = Int(Float(it.num(3, 1)) * 4)
        for y in y0..<(y0 + max(h, 0)) { for x in x0..<(x0 + max(w, 0)) { put(x, y, c0) } }
      }
    case "o":
      movable { ox, oy in disc((Float(it.num(0, 8)) + 0.5 + ox) * 4, (Float(it.num(1, 8)) + 0.5 + oy) * 4, Float(it.num(2, 2)) * 4 + 1.5, c0) }
    case "l":
      movable { ox, oy in
        line((Float(it.num(0, 0)) + 0.5 + ox) * 4, (Float(it.num(1, 0)) + 0.5 + oy) * 4,
             (Float(it.num(2, 15)) + 0.5 + ox) * 4, (Float(it.num(3, 15)) + 0.5 + oy) * 4, c0, width: 3.5)
      }
    case "p": movable { ox, oy in block(Float(it.num(0, 0)) + ox, Float(it.num(1, 0)) + oy, c0) }
    case "g":
      movable { ox, oy in
        for (ry, row) in it.sprite.enumerated() {
          for (rx, c) in row.enumerated() { if let c { block(Float(it.num(0, 0)) + Float(rx) + ox, Float(it.num(1, 0)) + Float(ry) + oy, Self.v(c)) } }
        }
      }
    case "t": text(it, c0)
    case "f": stars(Int(it.num(0, 10)), c0, seed: seedBase)
    case "w": rain(c0, seed: seedBase)
    case "sun": sun(it, c0, it.c.count > 1 ? c1 : c0 * 0.85, striped: false)
    case "retrosun": sun(it, c0, it.c.count > 1 ? c1 : c0 * 0.5, striped: true)
    case "ground":
      let far = c0, near = it.c.count > 1 ? c1 : c0 * 0.4
      for y in Int(hz)..<64 {
        let f = Float(y) - hz
        let c = simd_mix(far, near, V3(repeating: min(f / max(64 - hz, 1), 1)))
        for x in 0..<64 { put(x, y, c) }
      }
    case "grid": grid(c0, speed: Float(it.num(0, 1)))
    case "road": road(c0, it.c.count > 1 ? c1 : V3(1, 1, 1), curve: Float(it.num(0, 0)), speed: Float(it.num(1, 1)))
    case "lamps": lamps(c0, speed: Float(it.num(0, 1)))
    case "mtn": ridge(c0, height: Float(it.num(0, 4)), seed: Float(it.num(1, 1)), scroll: scroll)
    case "city": city(c0, height: Float(it.num(0, 6)), seed: UInt64(max(it.num(1, 1), 0)), scroll: scroll, signs: it.c.count > 1 ? c1 : nil)
    case "warp": warp(c0, speed: Float(it.num(0, 1)), seed: seedBase)
    case "tunnel": tunnel(c0, it.c.count > 1 ? c1 : c0 * 0.3, speed: Float(it.num(0, 1)))
    case "water": water(c0)
    case "fog":
      let amount = Float(it.num(0, 0.5))
      for y in 0..<64 {
        let f = amount * exp(-abs(Float(y) - hz) / 9)
        for x in 0..<64 { put(x, y, c0, f) }
      }
    case "glow": glow(Float(it.num(0, 0.6)))
    case "cloud":
      movable { ox, oy in cloud(Float(it.num(0, 4)) + ox, Float(it.num(1, 3)) + oy, Float(it.num(2, 6)), c0) }
    case "fire": fire(Float(it.num(0, 6)), Float(it.num(1, 14)), Float(it.num(2, 4)))
    case "aurora": aurora(c0, it.c.count > 1 ? c1 : c0)
    case "obj":
      let x = (Float(it.num(0, 8)) + Float(it.dx) * t) * 4 + 2
      let size = Float(it.num(2, 6))
      let lowest: Float = it.word == "car" ? 15.6 - size * 0.32 : 15.6 - size * 0.5
      let y = (min(Float(it.num(1, 8)), lowest) + Float(it.dy) * t + bob) * 4 + 2
      object(it.word, x: x, y: y, size: Float(it.num(2, 6)) * 4, c0, it.c.count > 1 ? c1 : c0 * 0.5,
             spinY: Float(it.spinY), spinX: Float(it.spinX))
    default: break
    }
  }

  private func text(_ it: TVScene.Item, _ c: V3) {
    let width = it.word.count * 6 - 1
    let y = Float(it.num(0, 4))
    let start: Float = width <= 16 ? Float(16 - width) / 2 : 16 - (t * 8).truncatingRemainder(dividingBy: Float(width + 16))
    for (i, ch) in it.word.enumerated() {
      for (gy, row) in PixelFont.glyph(ch).prefix(7).enumerated() {
        for (gx, on) in row.enumerated() where on { block(start + Float(i * 6 + gx), y + Float(gy), c) }
      }
    }
  }

  private func stars(_ n: Int, _ c: V3, seed: UInt64) {
    var rng = Seeded(seed)
    for _ in 0..<min(n, 60) {
      let x = rng.next(64), y = rng.next(max(Int(hz), 8)), phase = Float(rng.next(100)) / 100
      let lit = 0.25 + 0.75 * (0.5 + 0.5 * sin((t * 1.3 + phase) * .pi * 2))
      put(x, y, c, lit); put(x + 1, y, c, lit); put(x, y + 1, c, lit); put(x + 1, y + 1, c, lit)
      if lit > 0.8 { put(x - 1, y, c, 0.3); put(x + 2, y, c, 0.3) }
    }
  }

  private func rain(_ c: V3, seed: UInt64) {
    var rng = Seeded(seed)
    for _ in 0..<16 {
      let x = Float(rng.next(64)), speed = Float(40 + rng.next(24)), offset = Float(rng.next(64))
      let y = (offset + t * speed).truncatingRemainder(dividingBy: 72) - 8
      line(x, y, x - 1.5, y - 6, c, width: 1.5, 0.8)
    }
  }

  private func sun(_ it: TVScene.Item, _ top: V3, _ bottom: V3, striped: Bool) {
    let cx = Float(it.num(0, 8)) * 4 + 2, cy = Float(it.num(1, 7)) * 4 + 2, r = Float(it.num(2, 4)) * 4
    for y in Int(cy - r)...Int(cy + r) {
      let fy = (Float(y) - (cy - r)) / (2 * r)
      let rel = (Float(y) - cy) / r
      if striped, rel > 0 {
        let band = (rel * 4 - t * 0.6).truncatingRemainder(dividingBy: 1)
        if (band < 0 ? band + 1 : band) < rel * 0.55 { continue }
      }
      for x in Int(cx - r)...Int(cx + r) {
        let dx = Float(x) - cx, dy = Float(y) - cy
        if dx * dx + dy * dy <= r * r { put(x, y, simd_mix(top, bottom, V3(repeating: fy))) }
      }
    }
    for y in 0..<64 {
      for x in 0..<64 {
        let d = simd_length(SIMD2<Float>(Float(x) - cx, Float(y) - cy))
        if d > r, d < r * 2.2 { add(x, y, top * (striped ? 0.18 : 0.1) * (1 - (d - r) / (r * 1.2))) }
      }
    }
  }

  /// Depth of a ground row, 1 at the bottom edge and growing toward the horizon.
  private func depth(_ y: Float) -> Float { max(64 - hz, 1) / max(y - hz, 0.5) }

  private func grid(_ c: V3, speed: Float) {
    for k in 0..<8 {
      let z = (Float(k) + 1 - (t * speed * 2).truncatingRemainder(dividingBy: 1)) * 1.6
      let y = hz + (64 - hz) / z
      let a = min(1, 1.3 / z) * min(1, (y - hz) / 3)
      for x in 0..<64 { put(x, Int(y), c, a); put(x, Int(y) + 1, c, a * (z < 2 ? 1 : 0.3)) }
    }
    for i in -6...6 {
      let xb = 32 + Float(i) * 13
      line(32 + Float(i) * 2, hz + 2, xb, 64, c, width: 1.8, 0.6)
    }
    for x in 0..<64 { add(x, Int(hz), c * 0.5) }
  }

  private func roadCenter(_ y: Float) -> Float {
    let p = (y - hz) / max(64 - hz, 1)
    return 32 + roadCurve * 9 * (1 - p) * (1 - p) * sin(t * 0.4 + 1)
  }

  private func road(_ asphalt: V3, _ paint: V3, curve: Float, speed: Float) {
    roadCurve = curve
    roadSpeed = speed
    for y in Int(hz)..<64 {
      let p = (Float(y) - hz) / max(64 - hz, 1)
      let z = depth(Float(y))
      let stripe = Int(floor(z * 1.5 + t * speed * 6)) & 1
      let half = 3 + p * 30
      let cx = roadCenter(Float(y))
      let shade = 0.45 + 0.55 * p
      for x in Int(cx - half - 4)...Int(cx + half + 4) {
        let d = abs(Float(x) - cx)
        if d <= half {
          var c = asphalt * (stripe == 1 ? 1.0 : 0.85) * shade
          if d < 0.6 + p * 1.2, stripe == 1 { c = paint * shade }
          put(x, y, c)
        } else if d <= half + 1 + p * 3 {
          put(x, y, (stripe == 1 ? V3(0.85, 0.1, 0.15) : paint) * shade)
        }
      }
    }
  }

  private func lamps(_ c: V3, speed: Float) {
    let s = speed * (roadSpeed > 0 ? roadSpeed : 1)
    for k in 0..<6 {
      let z = Float(k) * 2 + 2 - (t * s * 2.4).truncatingRemainder(dividingBy: 2)
      guard z > 0.6 else { continue }
      let y = hz + (64 - hz) / z
      let p = (y - hz) / max(64 - hz, 1)
      let half = 3 + p * 30
      let pole = 26 * p + 2
      for side: Float in [-1, 1] {
        let x = roadCenter(y) + side * (half + 4 + p * 8)
        line(x, y, x, y - pole, V3(0.25, 0.25, 0.3) * (0.4 + p), width: max(1, p * 2.5))
        let lx = x - side * p * 5, ly = y - pole
        line(x, ly, lx, ly, V3(0.3, 0.3, 0.35) * (0.4 + p), width: max(1, p * 2))
        disc(lx, ly + 1, 1 + p * 2.5, c)
        for gy in -8...8 { for gx in -8...8 {
          let d = Float(gx * gx + gy * gy).squareRoot()
          if d < 8 * (0.4 + p) { add(Int(lx) + gx, Int(ly) + gy, c * 0.08 * (1 - d / (8 * (0.4 + p)))) }
        } }
      }
    }
  }

  private func ridge(_ c: V3, height: Float, seed: Float, scroll: Float) {
    for x in 0..<64 {
      let wx = Float(x) - scroll * 4
      let h = height * 4 * (0.55 + 0.25 * sin(wx * 0.07 + seed * 1.7) + 0.15 * sin(wx * 0.19 + seed * 3.1) + 0.08 * sin(wx * 0.43 + seed))
      let top = hz - h
      for y in max(Int(top), 0)..<Int(hz) {
        let rim = Float(y) - top < 1.5 ? 0.35 : 0
        put(x, y, simd_mix(c, V3(1, 1, 1), V3(repeating: Float(rim))))
      }
    }
  }

  /// Draws a skyline with warm and cool lit windows; `signs` adds shop signs in that one color.
  private func city(_ c: V3, height: Float, seed: UInt64, scroll: Float, signs: V3?) {
    let warm = V3(1, 0.8, 0.45), cool = V3(0.78, 0.84, 0.95)
    let shift = (scroll * 4 / 4).rounded(.down) * 4
    var bx = -Int(shift.truncatingRemainder(dividingBy: 1024)) - 1024
    var n = 0
    var rng = Seeded(seed)
    while bx < 64 {
      let w = 4 * (2 + rng.next(3)), h = (Float(rng.next(100)) / 100 * height + height * 0.4).rounded() * 4
      let lit = rng.next(100)
      if bx + w >= 0 {
        let top = Int(hz - h)
        for y in max(top, 0)..<Int(hz) {
          for x in max(bx, 0)..<min(bx + w, 64) {
            var col = c
            let lx = x - bx, ly = y - top
            let wx = lx / 4, wy = ly / 4
            if wy >= 1, wx % 2 == 0, wy % 2 == 1 {
              var wr = Seeded(UInt64(n * 977 + wx * 31 + wy * 7) ^ seed)
              if wr.next(100) < 40 { col = simd_mix(c, lit < 70 ? warm : cool, V3(repeating: 0.7)) }
            }
            if let signs, lit > 88, lx < 4, wy >= 1, Float(ly) > h * 0.4 { col = signs * (0.85 + 0.15 * sin(t * 3 + Float(n))) }
            put(x, y, col)
          }
        }
      }
      bx += w + rng.next(3)
      n += 1
    }
  }

  private func warp(_ c: V3, speed: Float, seed: UInt64) {
    var rng = Seeded(seed)
    for _ in 0..<70 {
      let sx = Float(rng.next(2000)) / 1000 - 1, sy = Float(rng.next(2000)) / 1000 - 1
      let z0 = Float(rng.next(1000)) / 1000
      var z = (z0 - t * speed * 0.35).truncatingRemainder(dividingBy: 1)
      if z < 0 { z += 1 }
      z = z * 2 + 0.08
      let x1 = 32 + sx / z * 16, y1 = 32 + sy / z * 16
      let x2 = 32 + sx / (z + 0.12) * 16, y2 = 32 + sy / (z + 0.12) * 16
      let a = min(1, 0.6 / z)
      line(x2, y2, x1, y1, c, width: min(3, 1 + 0.4 / z), a)
    }
  }

  private func tunnel(_ a: V3, _ b: V3, speed: Float) {
    let cx = 32 + sin(t * 0.9) * 7, cy = 32 + cos(t * 0.7) * 5
    for y in 0..<64 {
      for x in 0..<64 {
        let dx = Float(x) - cx, dy = Float(y) - cy
        let d = (dx * dx + dy * dy).squareRoot() + 0.5
        let depth = 40 / d
        let ang = atan2(dy, dx) / (2 * .pi) + 0.5
        let check = (Int(floor(depth + t * speed * 3)) + Int(floor(ang * 10 + t * 0.4))) & 1
        let fade = min(1, d / 26)
        put(x, y, (check == 1 ? a : b) * fade)
      }
    }
  }

  private func water(_ tint: V3) {
    let h = Int(hz)
    guard h < 64 else { return }
    let src = buf
    for y in h..<64 {
      let dist = Float(y) - hz
      let off = sin(Float(y) * 0.9 + t * 5) * (0.6 + dist * 0.08)
      let sy = h - 1 - (y - h)
      for x in 0..<64 {
        let sx = min(max(Int(Float(x) + off), 0), 63)
        let reflected = src[max(sy, 0) * 64 + sx]
        buf[y * 64 + x] = reflected * 0.55 + tint * 0.45 * (0.6 + 0.4 * dist / max(64 - hz, 1))
      }
    }
  }

  private func glow(_ amount: Float) {
    var bright = buf.map { c -> V3 in
      let l = simd_dot(c, V3(0.3, 0.55, 0.15))
      return l > 0.45 ? c * (l - 0.35) : .zero
    }
    for _ in 0..<2 {
      var tmp = bright
      for y in 0..<64 { for x in 0..<64 {
        var s = V3.zero
        for k in -3...3 { s += bright[y * 64 + min(max(x + k, 0), 63)] }
        tmp[y * 64 + x] = s / 7
      } }
      for y in 0..<64 { for x in 0..<64 {
        var s = V3.zero
        for k in -3...3 { s += tmp[min(max(y + k, 0), 63) * 64 + x] }
        bright[y * 64 + x] = s / 7
      } }
    }
    for i in 0..<buf.count { buf[i] += bright[i] * amount * 2.2 }
  }

  private func cloud(_ x: Float, _ y: Float, _ w: Float, _ c: V3) {
    let puffs: [(Float, Float, Float)] = [(0.15, 0.1, 0.22), (0.4, -0.15, 0.3), (0.68, 0, 0.25), (0.88, 0.12, 0.16)]
    for (px, py, pr) in puffs {
      let cx = (x + px * w) * 4, cy = (y + py * w * 0.6) * 4 + 4, r = pr * w * 4
      for yy in Int(cy - r)...Int(cy + r) { for xx in Int(cx - r)...Int(cx + r) {
        let dx = Float(xx) - cx, dy = Float(yy) - cy
        guard dx * dx + dy * dy <= r * r else { continue }
        let shade: Float = 0.75 + 0.35 * (-dy / r)
        put(xx, yy, c * shade, 0.92)
      } }
    }
  }

  private func fire(_ x: Float, _ base: Float, _ w: Float) {
    let x0 = x * 4, x1 = (x + w) * 4, by = base * 4 + 4, h = w * 5
    for yy in Int(by - h)..<Int(by) {
      for xx in Int(x0)..<Int(x1) {
        let u = (Float(xx) - x0) / (x1 - x0), v = (by - Float(yy)) / h
        let n = noise(Float(xx) * 0.22, Float(yy) * 0.18 + t * 5) * 0.6 + noise(Float(xx) * 0.5, Float(yy) * 0.4 + t * 9) * 0.4
        let shape = (1 - v) * (1 - abs(u - 0.5) * 2) * 1.8
        let f = n * shape
        guard f > 0.3 else { continue }
        let c = f > 0.8 ? V3(1, 0.95, 0.6) : f > 0.55 ? V3(1, 0.6, 0.1) : V3(0.85, 0.15, 0.05)
        put(xx, yy, c)
      }
    }
  }

  private func aurora(_ a: V3, _ b: V3) {
    for x in 0..<64 {
      let fx = Float(x)
      let center = 14 + sin(fx * 0.09 + t * 0.8) * 6 + sin(fx * 0.23 - t * 1.3) * 3
      let strength = 0.5 + 0.5 * sin(fx * 0.15 + t * 1.7)
      for y in 0..<min(Int(hz), 64) {
        let d = Float(y) - center
        let f = exp(-d * d / 40) * strength
        add(x, y, simd_mix(a, b, V3(repeating: min(max(d / 16 + 0.5, 0), 1))) * f * 0.7)
      }
    }
  }

  private func noise(_ x: Float, _ y: Float) -> Float {
    func h(_ i: Int, _ j: Int) -> Float {
      var n = UInt32(truncatingIfNeeded: i &* 374761393 &+ j &* 668265263)
      n = (n ^ (n >> 13)) &* 1274126177
      return Float(n & 0xffff) / 65535
    }
    let xi = Int(floor(x)), yi = Int(floor(y))
    let fx = x - floor(x), fy = y - floor(y)
    let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
    let a = h(xi, yi) + (h(xi + 1, yi) - h(xi, yi)) * sx
    let b = h(xi, yi + 1) + (h(xi + 1, yi + 1) - h(xi, yi + 1)) * sx
    return a + (b - a) * sy
  }

  // MARK: 3D

  private struct Tri { var a: V3, b: V3, c: V3, n: V3, color: V3, glow: Bool }

  private static func quad(_ p: [V3], _ n: V3, _ c: V3, glow: Bool = false) -> [Tri] {
    [Tri(a: p[0], b: p[1], c: p[2], n: n, color: c, glow: glow), Tri(a: p[0], b: p[2], c: p[3], n: n, color: c, glow: glow)]
  }

  private static func box(_ center: V3, _ size: V3, _ c: V3, faces: [Int: (V3, Bool)] = [:]) -> [Tri] {
    let h = size / 2
    func p(_ x: Float, _ y: Float, _ z: Float) -> V3 { center + V3(x * h.x, y * h.y, z * h.z) }
    let sides: [([V3], V3)] = [
      ([p(-1, -1, -1), p(1, -1, -1), p(1, 1, -1), p(-1, 1, -1)], V3(0, 0, -1)),
      ([p(1, -1, 1), p(-1, -1, 1), p(-1, 1, 1), p(1, 1, 1)], V3(0, 0, 1)),
      ([p(-1, -1, 1), p(-1, -1, -1), p(-1, 1, -1), p(-1, 1, 1)], V3(-1, 0, 0)),
      ([p(1, -1, -1), p(1, -1, 1), p(1, 1, 1), p(1, 1, -1)], V3(1, 0, 0)),
      ([p(-1, 1, -1), p(1, 1, -1), p(1, 1, 1), p(-1, 1, 1)], V3(0, 1, 0)),
      ([p(-1, -1, 1), p(1, -1, 1), p(1, -1, -1), p(-1, -1, -1)], V3(0, -1, 0)),
    ]
    return sides.enumerated().flatMap { i, s in
      let face = faces[i]
      return quad(s.0, s.1, face?.0 ?? c, glow: face?.1 ?? false)
    }
  }

  private static func mesh(_ type: String, _ c: V3, _ c2: V3) -> [Tri] {
    switch type {
    case "car":
      let red = V3(1, 0.08, 0.12)
      var tris = box(V3(0, -0.12, 0), V3(1, 0.3, 2), c, faces: [0: (c * 0.8, false)])
      tris += box(V3(0, 0.13, 0.15), V3(0.78, 0.22, 0.95), c2, faces: [4: (c, false)])
      tris += box(V3(-0.3, -0.07, -1.005), V3(0.36, 0.13, 0.01), red, faces: [0: (red, true)])
      tris += box(V3(0.3, -0.07, -1.005), V3(0.36, 0.13, 0.01), red, faces: [0: (red, true)])
      tris += box(V3(-0.32, 0, 1.005), V3(0.2, 0.07, 0.01), V3(1, 1, 0.8), faces: [1: (V3(1, 1, 0.85), true)])
      tris += box(V3(0.32, 0, 1.005), V3(0.2, 0.07, 0.01), V3(1, 1, 0.8), faces: [1: (V3(1, 1, 0.85), true)])
      tris += box(V3(0, 0.08, -1.0), V3(1.05, 0.04, 0.12), c * 0.6)
      return tris
    case "pyr":
      let a = V3(-0.5, -0.4, -0.5), b = V3(0.5, -0.4, -0.5), cc = V3(0.5, -0.4, 0.5), d = V3(-0.5, -0.4, 0.5), top = V3(0, 0.5, 0)
      return [(a, b, top), (b, cc, top), (cc, d, top), (d, a, top)].map { x, y, z in
        Tri(a: x, b: y, c: z, n: simd_normalize(simd_cross(y - x, z - x)) * -1, color: c, glow: false)
      } + quad([a, d, cc, b], V3(0, -1, 0), c)
    case "gem":
      let pts = [V3(0.5, 0, 0), V3(0, 0, 0.5), V3(-0.5, 0, 0), V3(0, 0, -0.5)]
      var tris: [Tri] = []
      for i in 0..<4 {
        let p = pts[i], q = pts[(i + 1) % 4]
        for tip in [V3(0, 0.6, 0), V3(0, -0.6, 0)] {
          let n = simd_normalize(p + q + tip)
          tris.append(Tri(a: p, b: q, c: tip, n: n, color: i % 2 == 0 ? c : simd_mix(c, c2, V3(repeating: 0.5)), glow: false))
        }
      }
      return tris
    case "torus":
      var tris: [Tri] = []
      let R: Float = 0.35, r: Float = 0.15, nu = 16, nv = 8
      func pt(_ i: Int, _ j: Int) -> V3 {
        let u = Float(i) / Float(nu) * 2 * .pi, v = Float(j) / Float(nv) * 2 * .pi
        return V3((R + r * cos(v)) * cos(u), r * sin(v), (R + r * cos(v)) * sin(u))
      }
      for i in 0..<nu { for j in 0..<nv {
        let p = [pt(i, j), pt(i + 1, j), pt(i + 1, j + 1), pt(i, j + 1)]
        let u = (Float(i) + 0.5) / Float(nu) * 2 * .pi
        let ring = V3(R * cos(u), 0, R * sin(u))
        let n = simd_normalize((p[0] + p[2]) / 2 - ring)
        tris += quad(p, n, (i + j) % 2 == 0 ? c : simd_mix(c, c2, V3(repeating: 0.4)))
      } }
      return tris
    default:
      return box(.zero, V3(0.6, 0.6, 0.6), c)
    }
  }

  private func rotate(_ p: V3, yaw: Float, pitch: Float) -> V3 {
    let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch)
    let x = p.x * cy + p.z * sy, z = -p.x * sy + p.z * cy
    return V3(x, p.y * cp - z * sp, p.y * sp + z * cp)
  }

  private func object(_ type: String, x: Float, y: Float, size: Float, _ c: V3, _ c2: V3, spinY: Float, spinX: Float) {
    let deg = Float.pi / 180
    if ["ball", "planet", "ringed", "sphere", "moon"].contains(type) {
      sphere(type, x: x, y: y, r: size / 2, c, c2, spin: spinY * deg * t, tilt: spinX * deg * t)
      return
    }
    let baseYaw: Float = type == "car" ? 0 : 35 * deg
    let basePitch: Float = type == "car" ? -10 * deg : -22 * deg
    let yaw = baseYaw + spinY * deg * t, pitch = basePitch + spinX * deg * t
    let scale = size / (type == "car" ? 1.1 : 1)
    var zbuf = [Float](repeating: .infinity, count: 64 * 64)
    for tri in Self.mesh(type, c, c2) {
      let n = rotate(tri.n, yaw: yaw, pitch: pitch)
      let pts = [tri.a, tri.b, tri.c].map { p -> V3 in
        let r = rotate(p, yaw: yaw, pitch: pitch)
        let persp = 3.2 / (3.2 + r.z)
        return V3(x + r.x * scale * persp, y - r.y * scale * persp, r.z)
      }
      let area = (pts[1].x - pts[0].x) * (pts[2].y - pts[0].y) - (pts[2].x - pts[0].x) * (pts[1].y - pts[0].y)
      guard abs(area) > 0.01 else { continue }
      if n.z > 0.2 && !tri.glow { continue }
      let diffuse = max(0, simd_dot(n, light))
      let spec = pow(max(0, simd_dot(simd_normalize(light + V3(0, 0, -1)), n)), 24)
      let color = tri.glow ? tri.color * 1.4 : tri.color * (0.22 + 0.78 * diffuse) + V3(repeating: spec * 0.5)
      let minX = max(Int(min(pts[0].x, pts[1].x, pts[2].x)), 0), maxX = min(Int(max(pts[0].x, pts[1].x, pts[2].x)) + 1, 63)
      let minY = max(Int(min(pts[0].y, pts[1].y, pts[2].y)), 0), maxY = min(Int(max(pts[0].y, pts[1].y, pts[2].y)) + 1, 63)
      guard minX <= maxX, minY <= maxY else { continue }
      for py in minY...maxY { for px in minX...maxX {
        let fx = Float(px) + 0.5, fy = Float(py) + 0.5
        let w0 = ((pts[1].x - fx) * (pts[2].y - fy) - (pts[2].x - fx) * (pts[1].y - fy)) / area
        let w1 = ((pts[2].x - fx) * (pts[0].y - fy) - (pts[0].x - fx) * (pts[2].y - fy)) / area
        let w2 = 1 - w0 - w1
        guard w0 >= 0, w1 >= 0, w2 >= 0 else { continue }
        let z = w0 * pts[0].z + w1 * pts[1].z + w2 * pts[2].z
        let i = py * 64 + px
        if z < zbuf[i] { zbuf[i] = z; buf[i] = color }
      } }
    }
  }

  private func sphere(_ type: String, x: Float, y: Float, r: Float, _ c: V3, _ c2: V3, spin: Float, tilt: Float) {
    let ringed = type == "ringed"
    func ring(front: Bool) {
      guard ringed else { return }
      for py in Int(y - r * 0.8)...Int(y + r * 0.8) { for px in Int(x - r * 2.3)...Int(x + r * 2.3) {
        let dx = (Float(px) + 0.5 - x) / (r * 2.2), dy = (Float(py) + 0.5 - y) / (r * 0.55)
        let d = dx * dx + dy * dy
        guard d < 1, d > 0.45, (Float(py) + 0.5 > y) == front else { continue }
        put(px, py, simd_mix(c2, c, V3(repeating: d)) * 0.9)
      } }
    }
    ring(front: false)
    for py in Int(y - r - 1)...Int(y + r + 1) { for px in Int(x - r - 1)...Int(x + r + 1) {
      let dx = (Float(px) + 0.5 - x) / r, dy = (Float(py) + 0.5 - y) / r
      let d2 = dx * dx + dy * dy
      guard d2 <= 1 else { continue }
      let n = V3(dx, -dy, -(1 - d2).squareRoot())
      var albedo = c
      if type != "ball" {
        let tn = rotate(n, yaw: spin, pitch: tilt)
        let lat = asin(max(-1, min(1, tn.y))), lon = atan2(tn.x, tn.z)
        let bands = sin(lat * 7 + sin(lon * 2) * 0.8)
        albedo = simd_mix(c, c2, V3(repeating: 0.5 + 0.5 * bands))
        if type == "moon" { albedo = c * (0.8 + 0.2 * noise(lon * 3 + 10, lat * 3)) }
      }
      let diffuse = max(0, simd_dot(n, light))
      let spec = pow(max(0, simd_dot(simd_normalize(light + V3(0, 0, -1)), n)), 30)
      var col = albedo * (0.12 + 0.88 * diffuse) + V3(repeating: spec * (type == "ball" ? 0.8 : 0.3))
      if type == "planet" || ringed { col += c * 0.35 * pow(d2, 3) }
      put(px, py, col)
    } }
    ring(front: true)
  }

  // MARK: Camera and output

  private func applyCamera() {
    let total = Float(scene.seconds)
    var zoom: Float = 1, zx: Float = 32, zy: Float = 32
    if scene.zoom.count >= 2 {
      let f = min(t / total, 1), e = f * f * (3 - 2 * f)
      zoom = Float(scene.zoom[0]) + (Float(scene.zoom[1]) - Float(scene.zoom[0])) * e
      if scene.zoom.count >= 4 { zx = Float(scene.zoom[2]) * 4 + 2; zy = Float(scene.zoom[3]) * 4 + 2 }
    }
    var sx: Float = 0, sy: Float = 0
    if scene.shake > 0 {
      var rng = Seeded(UInt64(t * 50))
      sx = (Float(rng.next(100)) / 50 - 1) * Float(scene.shake) * 4
      sy = (Float(rng.next(100)) / 50 - 1) * Float(scene.shake) * 4
    }
    guard zoom > 0.05, abs(zoom - 1) > 0.001 || sx != 0 || sy != 0 else { return }
    let src = buf
    for y in 0..<64 { for x in 0..<64 {
      let fx = zx + (Float(x) - 32) / zoom + sx, fy = zy + (Float(y) - 32) / zoom + sy
      let x0 = min(max(Int(floor(fx)), 0), 63), y0 = min(max(Int(floor(fy)), 0), 63)
      let x1 = min(x0 + 1, 63), y1 = min(y0 + 1, 63)
      let ax = fx - floor(fx), ay = fy - floor(fy)
      let top = src[y0 * 64 + x0] * (1 - ax) + src[y0 * 64 + x1] * ax
      let bot = src[y1 * 64 + x0] * (1 - ax) + src[y1 * 64 + x1] * ax
      buf[y * 64 + x] = top * (1 - ay) + bot * ay
    } }
  }

  /// Averages each 4 × 4 block, then sharpens and saturates at LED scale so small shapes stay readable.
  func downsample() -> [RGB] {
    var avg = [V3](repeating: .zero, count: 256)
    for ly in 0..<16 { for lx in 0..<16 {
      var s = V3.zero
      for y in 0..<4 { for x in 0..<4 { s += buf[(ly * 4 + y) * 64 + lx * 4 + x] } }
      avg[ly * 16 + lx] = s / 16
    } }
    var out = [RGB](repeating: .black, count: 256)
    for ly in 0..<16 { for lx in 0..<16 {
      var blur = V3.zero
      for dy in -1...1 { for dx in -1...1 { blur += avg[min(max(ly + dy, 0), 15) * 16 + min(max(lx + dx, 0), 15)] } }
      var c = avg[ly * 16 + lx]
      c += (c - blur / 9) * 0.7
      let l = simd_dot(c, V3(0.3, 0.55, 0.15))
      c = V3(repeating: l) + (c - V3(repeating: l)) * 1.15
      c = simd_clamp(c, V3(repeating: 0), V3(repeating: 1))
      c = V3(pow(c.x, 1.1), pow(c.y, 1.1), pow(c.z, 1.1)) * 255
      out[ly * 16 + lx] = RGB(UInt8(c.x), UInt8(c.y), UInt8(c.z))
    } }
    return out
  }
}

struct Seeded {
  var state: UInt64
  init(_ seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
  mutating func next(_ n: Int) -> Int {
    state = state &* 6364136223846793005 &+ 1442695040888963407
    return Int((state >> 33) % UInt64(max(n, 1)))
  }
}

/// Asks the cheapest Claude model for the next few scenes of a channel.
enum TVWriter {
  struct Batch { let scenes: [TVScene]; let cost: Double; let outputTokens: Int; var note = "" }

  static let system = """
  You direct a tiny 16x16 LED TV. You write scenes in a compact scene language. The TV renders them at 4x resolution with shading, light and smooth motion, so think like a film cinematographer: subject, depth, light, mood and camera, not pixel detail.

  Coordinates: x 0-15 left to right, y 0-15 top to bottom, fractions allowed. Colors: hex, 3 or 6 digits.
  Output only scenes, no other text, no code fences. Each scene:
  # caption, max 6 words
  s SECONDS SKY_TOP SKY_BOTTOM   (4-8; for an indoor scene these are the far wall)
  hz Y   horizon row, default 10
  then layers, back to front:
  sky: sun X Y R C C2 (sun or full moon, C2 its lower edge) | f C N (twinkling stars) | cloud X Y W C | aurora C C2 (northern lights)
  land: mtn C HEIGHT SEED (ridge or hills on the horizon) | city C HEIGHT SEED [C2] (skyline with lit windows; C2 adds shop signs in that color) | ground C C2 (below horizon) | road C C2 CURVE SPEED (C asphalt, C2 paint, CURVE -3..3) | lamps C SPEED (street lights passing along the road) | water C (reflects everything above the horizon)
  3D: obj TYPE X Y SIZE C C2   TYPE is car (seen from behind), ball, planet, ringed, moon, cube (a crate, box or house) or pyr (a roof, tent or pyramid). X Y center, SIZE width in pixels, C2 accent.
  2D: o X Y R C | r X Y W H C | l X1 Y1 X2 Y2 C | p X Y C | fire X Y W | t Y C WORD | g X Y a=C,b=C ROWS (sprite, rows joined by /, . transparent)
  weather: w C (rain or snow)
  finish: fog C AMOUNT | glow AMOUNT (bloom on real light sources, 0.2-0.5) | zoom FROM TO [X Y] (camera push or pull over the scene) | shake AMOUNT (0.2-1)
  stylized, only when the channel words ask for that style: retrosun X Y R C C2 (striped 80s sun) | grid C SPEED (glowing perspective floor) | warp C SPEED (flying through stars) | tunnel C C2 SPEED | obj gem or obj torus
  motion, appended to a layer line: m DX DY (pixels per second; parallax-scrolls mtn and city, moves shapes and 3D objects) | spin DEG_Y DEG_X (3D rotation, degrees per second) | b (bob) | k (blink)

  Truth to the subject:
  - Show the channel's subject literally, the way a person pictures it. Every layer stands for a real thing in that place: a cube is a crate or a house, an o is a sun, a ball or a lamp.
  - Take colors from the real subject in that scene's light, time of day and weather: sky, earth, stone, wood, foliage, water, skin and fabric tones. Add one or two bright accents only where real light comes from: the sun, a lamp, a window, a fire, a screen.
  - Never use neon, synthwave, vaporwave or cyberpunk looks, rainbow or hue-cycling palettes, or floating abstract shapes, unless the channel words ask for them.
  - Most scenes need no glow. Use it only for a real light at night.

  Variety:
  - Each scene is a different shot of the same world. Change at least two of: time of day, weather, season, distance (wide, medium, close-up, detail), viewpoint (eye level, from above, from inside) and palette.
  - Never reuse an earlier scene's sky colors or layer set-up.
  - You get a shot hint for each scene. Follow it unless it contradicts the subject; then keep the subject and change the hint.
  - Move the camera with purpose: slow parallax, a zoom push toward the subject, a shake only on impact.
  - The subject is big and readable: SIZE 6-12, or a sprite 6-12 pixels wide. Text only for a title card, max 3 letters visible.
  - 5 to 9 layer lines per scene.

  Examples:
  # Fishing boat at first light
  s 7 3a4660 d9a679
  hz 9
  sun 11 5 2 ffe2b0 f2a65a
  mtn 4a5468 3 4 m -0.2 0
  water 50627a
  g 3 6 a=6b4a35,b=e8e2d4 ....b..../...bb..../..bbb..../aaaaaaaaa/.aaaaaaa. m 0.3 0 b
  cloud 2 3 6 c8b8b0 m 0.2 0
  fog d9c6b0 0.3

  # Rain at the kitchen window
  s 6 6a7480 8c96a0
  hz 11
  w c8d2dc
  r 0 0 16 3 6b4f3a
  r 0 0 3 11 6b4f3a
  r 13 0 3 11 6b4f3a
  r 0 11 16 5 8a6a4c
  r 2 10 12 1 c9b089
  g 9 7 a=efe6d6,b=b0583a .bb./aaaa/aaaa/.aa.
  g 4 6 a=4f7a3a,b=a0603a a.a/.a./bbb/bbb
  p 10 5 e8e8e8 k
  """

  /// Word beginnings that ask for the stylized look the system prompt otherwise forbids.
  static let stylizedWords = ["neon", "synth", "vapor", "retro", "80s", "cyber", "arcade", "outrun", "tron", "disco", "rainbow",
                              "warp", "hyperspace", "tunnel", "abstract", "geometr", "shape", "demoscene", "psychedel",
                              "gem", "crystal", "jewel", "donut", "torus"]

  static func asksForStylized(_ topic: String) -> Bool {
    let words = topic.lowercased().split { !$0.isLetter && !$0.isNumber }
    return words.contains { w in stylizedWords.contains { w.hasPrefix($0) } }
  }

  /// Drops stylized layers the channel did not ask for, so a scene stays true to its subject even when the model drifts.
  static func grounded(_ text: String, topic: String) -> String {
    guard !asksForStylized(topic) else { return text }
    return text.split(separator: "\n", omittingEmptySubsequences: false).filter { raw in
      let w = raw.trimmingCharacters(in: .whitespaces).lowercased().split(separator: " ")
      guard let op = w.first else { return true }
      if ["grid", "warp", "tunnel", "retrosun"].contains(op) { return false }
      guard op == "obj", w.count > 1 else { return true }
      if ["gem", "torus"].contains(w[1]) { return false }
      return !(["cube", "pyr"].contains(w[1]) && w.contains("spin"))
    }.joined(separator: "\n")
  }

  private static let times = ["dawn", "morning", "midday", "golden hour", "dusk", "night"]
  private static let weathers = ["clear", "overcast", "light rain", "fog", "snow", "wind"]
  private static let shots = ["wide establishing shot", "medium shot", "close-up on the subject", "detail shot", "view from above",
                              "view from inside, looking out", "low angle"]

  /// One random time, weather and camera hint per scene, so a batch spreads across different looks.
  static func hints(_ count: Int) -> [String] {
    let t = times.shuffled(), w = weathers.shuffled(), s = shots.shuffled()
    return (0..<count).map { "\(s[$0 % s.count]), \(t[$0 % t.count]), \(w[$0 % w.count])" }
  }

  /// A short line per earlier scene: caption, sky colors and layer set-up, so the next ones can avoid repeating it.
  static func summary(_ scene: TVScene) -> String {
    let sky = scene.source.first { $0.hasPrefix("s ") }.map { $0.split(separator: " ").dropFirst(2).joined(separator: "-") } ?? ""
    let layers = scene.items.map { $0.op == "obj" ? $0.word : $0.op }
    return "\(scene.caption) [sky \(sky); \(layers.joined(separator: " "))]"
  }

  /// Models to pick from, cheapest first.
  static let models: [(id: String, name: String)] = [("haiku", "Haiku (cheapest)"), ("sonnet", "Sonnet"), ("opus", "Opus")]

  static func next(topic: String, story: [TVScene], count: Int, model: String) throws -> Batch {
    guard let claude = Brain.claudePath() else { throw Brain.Failure("Claude Code is not installed.") }
    var prompt = "Channel: \(topic)\n"
    if !story.isEmpty { prompt += "Scenes so far:\n" + story.suffix(8).map { "- " + summary($0) }.joined(separator: "\n") + "\n" }
    prompt += "Write the next \(count) scenes. Shot hints, one per scene in order:\n"
    prompt += hints(count).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    let p = Process()
    p.executableURL = URL(fileURLWithPath: claude)
    p.arguments = ["-p", prompt, "--model", model, "--tools", "", "--no-session-persistence", "--strict-mcp-config",
                   "--output-format", "json", "--setting-sources", "",
                   "--settings", "{\"disableAllHooks\": true, \"alwaysThinkingEnabled\": false, \"effortLevel\": \"low\"}",
                   "--system-prompt", system]
    let home = FileManager.default.homeDirectoryForCurrentUser
    p.currentDirectoryURL = home
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(home.path)/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    env["MAX_THINKING_TOKENS"] = "0"
    p.environment = env
    let out = Pipe()
    p.standardOutput = out
    p.standardError = Pipe()
    try p.run()
    let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: killer)
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    killer.cancel()
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw Brain.Failure(String(decoding: data.prefix(200), as: UTF8.self))
    }
    let text = json["result"] as? String ?? ""
    if text.contains("auth login") || text.contains("Failed to authenticate") {
      throw Brain.Failure("Claude Code needs you to sign in again: run claude auth login in Terminal.")
    }
    let scenes = TVScene.parse(grounded(text, topic: topic))
    guard !scenes.isEmpty else { throw Brain.Failure("Claude's scenes could not be read.") }
    let usage = json["usage"] as? [String: Any]
    let thinking = (usage?["output_tokens_details"] as? [String: Any])?["thinking_tokens"] as? Int ?? 0
    return Batch(scenes: scenes, cost: json["total_cost_usd"] as? Double ?? 0, outputTokens: usage?["output_tokens"] as? Int ?? 0,
                 note: "\(model): \(usage?["output_tokens"] as? Int ?? 0) out, \(thinking) thinking, \(text.count) chars, \(scenes.count) scenes")
  }
}
