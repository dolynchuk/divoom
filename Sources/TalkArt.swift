import Foundation

/// Clawd's talking states (listening, hearing, thinking, searching, speaking) and the emotions that color them.
extension MascotArt {
  enum Emotion: String, CaseIterable, Identifiable {
    case happy, funny, serious, sad, relaxed, excited, surprised, loving, curious, sleepy
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
  }

  enum Lookup: String { case github, web, files, other }

  private static func make(_ build: (inout [[RGB]], inout [Double]) -> Void) -> Clip {
    var f: [[RGB]] = [], d: [Double] = []
    build(&f, &d)
    return Clip(frames: f, delays: d, loop: false)
  }

  private static func draw(_ body: (inout Pix) -> Void) -> [RGB] {
    var p = Pix()
    body(&p)
    return p.px
  }

  static let heart = ["o.o", "ooo", ".o."]
  static let bigHeart = [".o.o.", "ooooo", "ooooo", ".ooo.", "..o.."]
  static let question = ["ooo", "..o", ".oo", "...", ".o."]
  static let bang = ["o", "o", "o", ".", "o"]
  static let note = [".oo", ".o.", "oo.", "oo."]

  // MARK: Emotion styles

  /// How an emotion looks at frame `t` (frames are 150 ms). Motion stays slow: at most a one-pixel bob on a long cycle.
  struct Face {
    var eyes: Eyes
    var mouth: [Mouth]
    var y = 6
    var x = 3
    var crouch = false
  }

  static func face(_ e: Emotion, t: Int) -> Face {
    let blink = t % 26 == 25
    switch e {
    case .happy: return Face(eyes: blink ? .blink : .happy, mouth: [.open, .smile], y: (t / 6) % 2 == 0 ? 6 : 5)
    case .funny: return Face(eyes: (t % 16) >= 12 ? .wink : .happy, mouth: [.grin, .open], y: (t / 4) % 2 == 0 ? 6 : 5)
    case .serious: return Face(eyes: blink ? .blink : .serious, mouth: [.o, .flat])
    case .sad: return Face(eyes: .sad, mouth: [.frown, .o], crouch: true)
    case .relaxed: return Face(eyes: .half, mouth: [.smile, .o], x: (t / 12) % 2 == 0 ? 3 : 4)
    case .excited: return Face(eyes: .wide, mouth: [.grin, .open], y: (t / 3) % 2 == 0 ? 6 : 5)
    case .surprised: return Face(eyes: blink ? .blink : .wide, mouth: [.o, .open])
    case .loving: return Face(eyes: .happy, mouth: [.smile, .open], y: (t / 6) % 2 == 0 ? 6 : 5)
    case .curious: return Face(eyes: (t / 10) % 2 == 0 ? .up : .right, mouth: [.o, .smile])
    case .sleepy: return Face(eyes: .blink, mouth: [.o, .none], crouch: true)
    }
  }

  static func textColor(_ e: Emotion) -> RGB {
    switch e {
    case .happy, .curious: white
    case .funny, .surprised: amber
    case .serious: RGB(150, 210, 255)
    case .sad: RGB(110, 160, 255)
    case .relaxed: RGB(150, 235, 160)
    case .excited: RGB(255, 190, 70)
    case .loving: RGB(255, 140, 180)
    case .sleepy: violet
    }
  }

  /// Slow props above the head that carry the emotion while Clawd talks.
  private static func props(_ e: Emotion, t: Int, _ p: inout Pix) {
    switch e {
    case .loving: if t % 16 < 10 { p.stamp(6, 4 - (t % 16) / 3, heart, pink) }
    case .sleepy: p.stamp(12, 4 - (t / 3) % 5, ["ooo", ".o.", "ooo"], violet)
    case .sad: if t % 12 < 6 { p.put(4, 10 + (t % 12) / 2, RGB(64, 156, 255)) }
    case .excited: if t % 4 < 2 { p.put(1, 3, amber); p.put(14, 2, pink) } else { p.put(2, 1, green); p.put(13, 4, amber) }
    case .curious: p.stamp(12, 1 + (t / 5) % 2, question, white)
    case .surprised: p.stamp(14, 1, bang, amber)
    default: break
    }
  }

  // MARK: States

  static let recordingRed = RGB(255, 40, 40)

  /// Calm idle: still body, a blink now and then, an occasional glance, and a blinking red recording dot.
  static func listening() -> Clip {
    make { f, d in
      let eyes: [Eyes] = [.open, .open, .open, .open, .blink, .open, .open, .open, .left, .left, .open, .open, .open, .right, .right, .open, .open, .open, .blink, .open]
      for (t, e) in eyes.enumerated() {
        f.append(draw { p in
          mascot(&p, x: 3, eyes: e)
          if t % 4 < 2 { p.put(15, 0, recordingRed) }
        })
        d.append(0.3)
      }
    }
  }

  /// Microphone off: eyes half closed, mouth shut, and no recording dot.
  static func muted() -> Clip {
    make { f, d in
      for t in 0..<12 {
        f.append(draw { p in
          mascot(&p, x: 3, eyes: t == 9 ? .blink : .half, mouth: .none)
        })
        d.append(0.3)
      }
    }
  }

  /// The person is talking: attentive wide eyes, a slow nod, gentle sound bars.
  static func hearing() -> Clip {
    make { f, d in
      let heights = [[2, 3, 2], [3, 4, 3], [4, 3, 4], [3, 2, 3]]
      for t in 0..<8 {
        f.append(draw { p in
          mascot(&p, x: 3, eyes: t == 7 ? .blink : .wide, mouth: .none)
          if t % 4 < 2 { p.put(15, 0, recordingRed) }
          for (i, height) in heights[t % 4].enumerated() {
            for y in 0..<height { p.put(6 + i * 2, 5 - y, cyan) }
          }
        })
        d.append(0.18)
      }
    }
  }

  /// Working it out: eyes up, hand on chin, three dots filling in.
  static func thinking() -> Clip {
    make { f, d in
      for t in 0..<16 {
        f.append(draw { p in
          mascot(&p, x: 3, eyes: t % 8 == 7 ? .blink : .up, mouth: .flat, armR: .up)
          for i in 0..<3 { p.put(5 + i * 3, 2, i < (t % 4) ? white : RGB(60, 60, 70)) }
        })
        d.append(0.2)
      }
    }
  }

  /// Looking something up: a magnifying glass glides over the face while an icon shows what it is checking.
  static func searching(_ what: Lookup) -> Clip {
    let icon: ([String], RGB) = switch what {
    case .github: (["o...o", "ooooo", "o.o.o", "ooooo", ".o.o."], white)
    case .web: ([".ooo.", "o.o.o", "ooooo", "o.o.o", ".ooo."], cyan)
    case .files: (["oo...", "ooooo", "o...o", "o...o", "ooooo"], amber)
    case .other: ([".ooo.", "o...o", "..oo.", ".....", "..o.."], white)
    }
    return make { f, d in
      let path = [1, 2, 3, 4, 5, 6, 7, 7, 6, 5, 4, 3, 2, 1]
      for gx in path {
        f.append(draw { p in
          mascot(&p, x: 3, eyes: gx < 3 ? .left : gx > 5 ? .right : .open, mouth: .o, armR: .reach)
          p.stamp(5, 0, icon.0, icon.1)
          p.stamp(gx + 2, 8, [".oo.", "o..o", "o..o", ".oo."], metal)
          p.put(gx + 5, 12, metal); p.put(gx + 6, 13, metal)
        })
        d.append(0.16)
      }
    }
  }

  /// A short, gentle reaction before speaking, about one second.
  static func react(_ e: Emotion) -> Clip {
    make { f, d in
      func add(_ s: Double, _ body: (inout Pix) -> Void) { f.append(draw(body)); d.append(s) }
      switch e {
      case .happy, .loving:
        add(0.14) { mascot(&$0, x: 3, eyes: .happy, crouch: true) }
        add(0.2) { p in mascot(&p, x: 3, y: 5, eyes: .happy, mouth: .smile, armL: .up, armR: .up); if e == .loving { p.stamp(6, 1, heart, pink) } }
        add(0.5) { p in mascot(&p, x: 3, eyes: .happy, mouth: .smile); if e == .loving { p.stamp(5, 0, bigHeart, pink) } }
      case .excited:
        for _ in 0..<2 {
          add(0.12) { mascot(&$0, x: 3, eyes: .wide, crouch: true) }
          add(0.18) { p in mascot(&p, x: 3, y: 4, eyes: .wide, mouth: .grin, armL: .up, armR: .up, legs: 1); p.put(1, 2, amber); p.put(14, 1, pink) }
        }
        add(0.4) { mascot(&$0, x: 3, eyes: .wide, mouth: .grin) }
      case .funny:
        for i in 0..<4 { add(0.2) { mascot(&$0, x: 3, y: i % 2 == 0 ? 6 : 5, eyes: i == 3 ? .wink : .happy, mouth: .grin) } }
      case .serious:
        for (y, s) in [(6, 0.3), (7, 0.3), (6, 0.4)] { add(s) { mascot(&$0, x: 3, y: y, eyes: .serious, mouth: .flat) } }
      case .sad:
        add(0.3) { mascot(&$0, x: 3, eyes: .open, mouth: .none) }
        add(0.7) { mascot(&$0, x: 3, eyes: .sad, mouth: .frown, crouch: true) }
      case .relaxed:
        add(0.5) { mascot(&$0, x: 3, eyes: .blink, mouth: .o, armL: .up, armR: .up) }
        add(0.5) { mascot(&$0, x: 3, eyes: .half, mouth: .smile) }
      case .surprised:
        add(0.12) { mascot(&$0, x: 3, eyes: .open, mouth: .none) }
        add(0.2) { p in mascot(&p, x: 3, y: 5, eyes: .wide, mouth: .o, armL: .up, armR: .up); p.stamp(14, 1, bang, amber) }
        add(0.6) { p in mascot(&p, x: 3, eyes: .wide, mouth: .o); p.stamp(14, 1, bang, amber) }
      case .curious:
        add(0.4) { p in mascot(&p, x: 3, eyes: .left, mouth: .o); p.stamp(2, 1, question, white) }
        add(0.5) { p in mascot(&p, x: 3, eyes: .right, mouth: .o, armR: .up); p.stamp(12, 1, question, white) }
      case .sleepy:
        add(0.5) { mascot(&$0, x: 3, eyes: .blink, mouth: .open) }
        add(0.5) { mascot(&$0, x: 3, eyes: .blink, mouth: .none, crouch: true) }
      }
    }
  }

  /// Clawd talking in an emotion: face, gentle motion, a mouth that moves, slow props. Loops while the voice plays.
  static func speaking(_ e: Emotion) -> Clip {
    make { f, d in
      for t in 0..<48 {
        let fc = face(e, t: t)
        f.append(draw { p in
          props(e, t: t, &p)
          mascot(&p, x: fc.x, y: fc.y, eyes: fc.eyes, mouth: fc.mouth[t % 2 == 0 && t % 7 != 6 ? 0 : 1], crouch: fc.crouch)
        })
        d.append(0.15)
      }
    }
  }

  /// A catchphrase or punchline shown on its own, full screen, in the emotion's color.
  static func banner(_ text: String, emotion: Emotion) -> Clip {
    var clip = Media.marquee(text, color: textColor(emotion), speed: 20, large: false, loop: false)
    if clip.frames.count == 1 { clip.delays = [2.0]; return clip }
    let frames = stride(from: 0, to: clip.frames.count, by: 2).map { clip.frames[$0] }
    clip.frames = frames + [frames.last!]
    clip.delays = Array(repeating: 0.1, count: frames.count) + [0.6]
    return clip
  }

  /// Where Clawd settles after speaking, held briefly before listening again.
  static func settle(_ e: Emotion) -> Clip {
    make { f, d in
      let fc = face(e, t: 1)
      f.append(draw { mascot(&$0, x: 3, eyes: fc.eyes == .wink ? .happy : fc.eyes, mouth: .smile, crouch: fc.crouch) })
      d.append(0.8)
    }
  }

  static func joined(_ clips: [Clip], loop: Bool = false) -> Clip {
    Clip(frames: clips.flatMap(\.frames), delays: clips.flatMap(\.delays), loop: loop)
  }
}
