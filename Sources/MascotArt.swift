import Foundation

/// A 16 × 16 drawing surface.
struct Pix {
  var px = [RGB](repeating: .black, count: 256)

  mutating func put(_ x: Int, _ y: Int, _ c: RGB) {
    guard (0..<16).contains(x), (0..<16).contains(y) else { return }
    px[y * 16 + x] = c
  }

  mutating func stamp(_ x: Int, _ y: Int, _ rows: [String], _ c: RGB) {
    for (dy, row) in rows.enumerated() {
      for (dx, ch) in row.enumerated() where ch != "." { put(x + dx, y + dy, c) }
    }
  }
}

/// The Claude mascot, drawn in code so status scenes can react to live data.
enum MascotArt {
  static let body = RGB(0xE8, 0x67, 0x3A)
  static let white = RGB.white
  static let amber = RGB(255, 214, 10)
  static let green = RGB(48, 209, 88)
  static let pink = RGB(255, 45, 85)
  static let cyan = RGB(100, 210, 255)
  static let violet = RGB(191, 90, 242)
  static let metal = RGB(142, 142, 147)
  static let bezel = RGB(58, 58, 60)
  static let counterColor = RGB(105, 105, 118)

  enum Eyes { case open, blink, happy, wide, right, left, up, serious, sad, half, wink }
  enum Mouth { case smile, open, o, none, frown, flat, grin }
  enum Arm { case down, up, reach, tap }

  static func mascot(_ p: inout Pix, x: Int, y: Int = 6, eyes: Eyes = .open, mouth: Mouth = .smile,
                     armL: Arm = .down, armR: Arm = .down, legs: Int = 0, crouch: Bool = false) {
    let top = y + (crouch ? 1 : 0)
    for dy in 0..<(crouch ? 6 : 7) {
      for dx in 0..<10 { p.put(x + dx, top + dy, body) }
    }
    let ey = top + (crouch ? 1 : 2)
    let eyePixels: [(Int, Int)] = switch eyes {
    case .open: [(2, 0), (2, 1), (7, 0), (7, 1)]
    case .blink: [(1, 1), (2, 1), (7, 1), (8, 1)]
    case .happy: [(1, 1), (2, 0), (3, 1), (6, 1), (7, 0), (8, 1)]
    case .wide: [(1, 0), (2, 0), (1, 1), (2, 1), (7, 0), (8, 0), (7, 1), (8, 1)]
    case .right: [(3, 0), (3, 1), (8, 0), (8, 1)]
    case .up: [(2, -1), (2, 0), (7, -1), (7, 0)]
    case .left: [(1, 0), (1, 1), (6, 0), (6, 1)]
    case .serious: [(1, -1), (2, -1), (3, -1), (6, -1), (7, -1), (8, -1), (2, 1), (7, 1)]
    case .sad: [(3, -1), (2, 0), (2, 1), (6, -1), (7, 0), (7, 1)]
    case .half: [(1, 1), (2, 1), (3, 1), (6, 1), (7, 1), (8, 1), (2, 0), (7, 0)]
    case .wink: [(1, 1), (2, 0), (3, 1), (7, 0), (7, 1)]
    }
    for (ex, ey2) in eyePixels { p.put(x + ex, ey + ey2, .black) }
    let my = top + (crouch ? 4 : 5)
    switch mouth {
    case .smile: p.put(x + 4, my, white); p.put(x + 5, my, white)
    case .open: for dx in [4, 5] { p.put(x + dx, my - 1, white); p.put(x + dx, my, white) }
    case .o: p.put(x + 4, my, white)
    case .none: break
    case .frown: p.put(x + 3, my, white); p.put(x + 4, my - 1, white); p.put(x + 5, my - 1, white); p.put(x + 6, my, white)
    case .flat: for dx in 3...6 { p.put(x + dx, my, white) }
    case .grin: for dx in 3...6 { p.put(x + dx, my - 1, white) }; p.put(x + 4, my, white); p.put(x + 5, my, white)
    }
    let ay = top + (crouch ? 3 : 4)
    func arm(_ a: Arm) -> [(Int, Int)] {
      switch a {
      case .down: [(-1, 0), (-2, 0)]
      case .up: [(-1, -1), (-2, -2), (-2, -3)]
      case .reach: [(-1, 1), (-2, 2)]
      case .tap: [(-1, 1), (-2, 1)]
      }
    }
    for (dx, dy) in arm(armL) { p.put(x + dx, ay + dy, body) }
    for (dx, dy) in arm(armR) { p.put(x + 9 - dx, ay + dy, body) }
    let feet = legs == 0 ? [0, 2, 7, 9] : [1, 3, 6, 8]
    for fx in feet {
      for ly in (crouch ? [y + 7] : [y + 7, y + 8]) { p.put(x + fx, ly, body) }
    }
  }

  /// A 7 × 4 little Claude for crowds: body, eyes, arm stubs and stepping legs.
  static func mini(_ p: inout Pix, x: Int, y: Int, step: Int, color: RGB = body) {
    p.stamp(x, y, [".ooooo.", ".o.o.o.", "ooooooo"], color)
    p.stamp(x, y + 3, step % 2 == 0 ? [".o...o."] : ["..o.o.."], color)
  }

  static func laptop(_ p: inout Pix, t: Int) {
    p.stamp(12, 7, ["oooo", "o..o", "o..o", "oooo"], bezel)
    let lines = [["oo", "o."], ["o.", "oo"], [".o", "oo"], ["oo", ".o"]][t % 4]
    p.stamp(13, 8, lines, cyan)
    p.stamp(10, 12, ["oooooo"], metal)
  }

  // MARK: Counter

  private static let digits: [Character: [String]] = [
    "0": ["ooo", "o.o", "o.o", "o.o", "ooo"], "1": [".o", "oo", ".o", ".o", ".o"],
    "2": ["ooo", "..o", "ooo", "o..", "ooo"], "3": ["ooo", "..o", ".oo", "..o", "ooo"],
    "4": ["o.o", "o.o", "ooo", "..o", "..o"], "5": ["ooo", "o..", "ooo", "..o", "ooo"],
    "6": ["ooo", "o..", "ooo", "o.o", "ooo"], "7": ["ooo", "..o", "..o", ".o.", ".o."],
    "8": ["ooo", "o.o", "ooo", "o.o", "ooo"], "9": ["ooo", "o.o", "ooo", "..o", "ooo"],
    "K": ["o.o", "o.o", "oo.", "o.o", "o.o"], "M": ["o...o", "oo.oo", "o.o.o", "o...o", "o...o"],
    "B": ["oo.", "o.o", "oo.", "o.o", "oo."], ".": [".", ".", ".", ".", "o"],
    "H": ["o.o", "o.o", "ooo", "o.o", "o.o"], "A": [".o.", "o.o", "ooo", "o.o", "o.o"],
  ]

  static func textWidth(_ s: String) -> Int {
    s.reduce(0) { $0 + (digits[$1]?.first?.count ?? 0) + 1 } - 1
  }

  static func drawText(_ p: inout Pix, _ s: String, x: Int, y: Int, color: RGB) {
    var cx = x
    for ch in s {
      guard let g = digits[ch] else { continue }
      p.stamp(cx, y, g, color)
      cx += g[0].count + 1
    }
  }

  /// Draws the token count behind the art, so the mascot and props pass in front of it.
  static func overlayCounter(_ frames: [[RGB]], tokens: Int?) -> [[RGB]] {
    guard let tokens else { return frames }
    var label = Pix()
    drawText(&label, TokenCounter.format(tokens), x: 0, y: 0, color: counterColor)
    return frames.map { f in zip(f, label.px).map { $0 == .black && $1 != .black ? $1 : $0 } }
  }

  // MARK: Status scenes

  private static func clip(_ build: (inout [[RGB]], inout [Double]) -> Void) -> Clip {
    var frames: [[RGB]] = [], delays: [Double] = []
    build(&frames, &delays)
    return Clip(frames: frames, delays: delays)
  }

  private static func frame(_ draw: (inout Pix) -> Void) -> [RGB] {
    var p = Pix()
    draw(&p)
    return p.px
  }

  static func working() -> Clip {
    clip { f, d in
      for t in 0..<16 {
        f.append(frame { p in
          laptop(&p, t: t / 2)
          mascot(&p, x: 1, eyes: t == 11 ? .blink : .right, mouth: t % 6 < 4 ? .smile : .none, armR: t % 2 == 0 ? .reach : .tap)
        })
        d.append(0.13)
      }
    }
  }

  static func calling() -> Clip {
    clip { f, d in
      for t in 0..<12 {
        f.append(frame { p in
          mascot(&p, x: 2, eyes: .happy, mouth: t % 2 == 0 ? .open : .smile, armR: .up)
          if t % 3 >= 1 { p.stamp(14, 6, ["o", "o", "o"], cyan) }
          if t % 3 == 2 { p.stamp(15, 5, ["o", ".", ".", ".", "o"], cyan); p.stamp(15, 6, ["o", "o", "o"], cyan) }
        })
        d.append(0.12)
      }
    }
  }

  /// Little Claudes running left to right, one per agent, spread over the free lanes.
  static func stampede(count: Int, topLane: Bool) -> Clip {
    let n = min(max(count, 1), 12)
    let lanes = topLane ? [1, 6, 11] : [6, 11]
    var perLane = [[Int]](repeating: [], count: lanes.count)
    for i in 0..<n { perLane[i % lanes.count].append(i) }
    let crowd = perLane.map(\.count).max() ?? 1
    let period = max(23, crowd * 8)
    let colors = [body, RGB(0xF0, 0x8A, 0x5B), RGB(0xD9, 0x57, 0x2A)]
    return clip { f, d in
      for t in 0..<period {
        f.append(frame { p in
          for (lane, members) in perLane.enumerated() {
            for (k, idx) in members.enumerated() {
              let phase = k * period / max(members.count, 1) + lane * 5
              let x = (t + phase) % period - 7
              mini(&p, x: x, y: lanes[lane] - ((t + idx) % 2), step: t + idx, color: colors[idx % colors.count])
            }
          }
        })
        d.append(0.07)
      }
    }
  }

  static func waiting() -> Clip {
    clip { f, d in
      for t in 0..<8 {
        f.append(frame { p in
          mascot(&p, x: 2, eyes: t % 4 == 3 ? .open : .wide, mouth: .o,
                 armL: t % 2 == 0 ? .up : .down, armR: t % 2 == 0 ? .down : .up)
          if t % 2 == 0 { p.stamp(15, 6, ["o", "o", "o", ".", "o"], amber) }
        })
        d.append(0.25)
      }
    }
  }

  static func done() -> Clip {
    clip { f, d in
      for _ in 0..<2 {
        f.append(frame { mascot(&$0, x: 3, eyes: .happy, crouch: true) }); d.append(0.14)
        for (y, ms) in [(4, 0.11), (3, 0.14), (4, 0.11)] {
          f.append(frame { p in
            mascot(&p, x: 3, y: y, eyes: .happy, mouth: .open, armL: .up, armR: .up, legs: 1)
            p.put(0, 6 + y, green); p.put(15, 5 + y, green); p.put(1, 9 + y % 2, amber); p.put(14, 8 + y % 2, pink)
          })
          d.append(ms)
        }
        f.append(frame { mascot(&$0, x: 3, eyes: .happy, crouch: true) }); d.append(0.14)
      }
      f.append(frame { mascot(&$0, x: 3, eyes: .happy) }); d.append(1.8)
      f.append(frame { mascot(&$0, x: 3, eyes: .blink) }); d.append(0.12)
      f.append(frame { mascot(&$0, x: 3, eyes: .happy) }); d.append(1.2)
    }
  }

  static func idle() -> Clip {
    clip { f, d in
      for t in 0..<20 {
        f.append(frame { p in
          mascot(&p, x: 2, eyes: .blink, mouth: (t / 5) % 2 == 1 ? .o : .none, crouch: (t / 5) % 2 == 1)
          if t % 10 < 5 { p.stamp(13, 9 - t % 5, ["ooo", ".o.", "ooo"], violet) }
        })
        d.append(0.2)
      }
    }
  }

  /// The mascot looks up while today's token count rolls up like an odometer.
  static func tokenReport(tokens: Int) -> Clip {
    clip { f, d in
      let steps = 14
      for k in 0...steps {
        let value = Int(Double(tokens) * pow(Double(k) / Double(steps), 2))
        f.append(frame { p in
          let label = TokenCounter.format(value)
          drawText(&p, label, x: (16 - textWidth(label)) / 2, y: 0, color: k == steps ? amber : white)
          mascot(&p, x: 3, eyes: .up, mouth: .o)
        })
        d.append(0.07)
      }
      let label = TokenCounter.format(tokens)
      for t in 0..<10 {
        f.append(frame { p in
          drawText(&p, label, x: (16 - textWidth(label)) / 2, y: 0, color: t % 2 == 0 ? amber : white)
          mascot(&p, x: 3, y: 6 - t % 2, eyes: .happy, mouth: .open, armL: t % 2 == 0 ? .up : .down, armR: t % 2 == 0 ? .up : .down, legs: t % 2)
        })
        d.append(0.16)
      }
    }
  }
}
