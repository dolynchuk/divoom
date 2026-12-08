import AppKit
import ImageIO

/// A sequence of 16 × 16 frames with per-frame delays in seconds.
struct Clip {
  var frames: [[RGB]]
  var delays: [Double]
  var loop = true
  /// Frame index the loop returns to, so an intro plays once.
  var loopFrom = 0
  /// In on-beat scenes, how many frames each beat advances: 2 adds a step halfway to the next beat.
  var stepsPerBeat = 1

  var looping: Clip {
    var c = self
    c.loop = true
    return c
  }
}

enum Media {
  /// Renders text into a horizontally scrolling marquee. Short text that fits is shown still.
  /// Large text is drawn in capitals at double size and fills the display height.
  static func marquee(_ text: String, color: RGB, background: RGB = .black, speed: Double = 22, large: Bool = false, loop: Bool = true, rainbow: Bool = false) -> Clip {
    let (strip, width) = renderStrip(large ? text.uppercased() : text, color: color, background: background, scale: large ? 2 : 1, rainbow: rainbow)
    if width <= 16 {
      let pad = (16 - width) / 2
      let frame = (0..<256).map { i -> RGB in
        let x = i % 16 - pad, y = i / 16
        return (0..<width).contains(x) ? strip[y * width + x] : background
      }
      return Clip(frames: [frame], delays: [1], loop: false)
    }
    let frames = stride(from: -16, through: width, by: 1).map { offset in
      (0..<256).map { i -> RGB in
        let x = i % 16 + offset, y = i / 16
        return (0..<width).contains(x) ? strip[y * width + x] : background
      }
    }
    let delay = 1 / max(1, min(speed, 50))
    return Clip(frames: frames, delays: Array(repeating: delay, count: frames.count), loop: loop)
  }

  static func renderStrip(_ text: String, color: RGB, background: RGB, scale: Int, rainbow: Bool, top: Int? = nil) -> ([RGB], Int) {
    let glyphs = text.map(PixelFont.glyph)
    let gap = scale
    let width = max(1, glyphs.reduce(0) { $0 + ($1.first?.count ?? 0) * scale + gap } - gap)
    let top = top ?? (16 - PixelFont.capHeight * scale) / 2
    var strip = [RGB](repeating: background, count: width * 16)
    var x0 = 0
    for g in glyphs {
      let w = g.first?.count ?? 0
      for (row, bits) in g.enumerated() {
        for (col, on) in bits.enumerated() where on {
          for dy in 0..<scale {
            for dx in 0..<scale {
              let x = x0 + col * scale + dx, y = top + row * scale + dy
              if (0..<16).contains(y), x < width { strip[y * width + x] = rainbow ? hue(Double(x) / 40) : color }
            }
          }
        }
      }
      x0 += w * scale + gap
    }
    return (strip, width)
  }

  static func hue(_ h: Double) -> RGB {
    let c = NSColor(hue: CGFloat(h.truncatingRemainder(dividingBy: 1)), saturation: 1, brightness: 1, alpha: 1)
    return RGB(c)
  }

  static func clip(fromImageAt url: URL) -> Clip? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let count = CGImageSourceGetCount(src)
    var frames: [[RGB]] = []
    var delays: [Double] = []
    for i in 0..<count {
      guard let cg = CGImageSourceCreateImageAtIndex(src, i, nil), let px = pixels(from: cg) else { continue }
      frames.append(px)
      let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any]
      let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
      let png = props?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
      let d = (gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime] ?? png?[kCGImagePropertyAPNGDelayTime]) as? Double
      delays.append(max(0.05, d ?? 0.1))
    }
    return frames.isEmpty ? nil : Clip(frames: frames, delays: delays)
  }

  static func pixels(from cg: CGImage) -> [RGB]? {
    var raw = [UInt8](repeating: 0, count: 16 * 16 * 4)
    guard let ctx = CGContext(data: &raw, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.interpolationQuality = (cg.width <= 32 && cg.height <= 32) ? .none : .high
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 16, height: 16))
    return (0..<256).map { i in RGB(raw[i * 4], raw[i * 4 + 1], raw[i * 4 + 2]) }
  }

  /// Parses a frame written as 256 six-digit hex colors, row by row from the top left.
  static func frame(hex: String) -> [RGB]? {
    let clean = hex.filter(\.isHexDigit)
    guard clean.count == 256 * 6 else { return nil }
    var out: [RGB] = []
    var i = clean.startIndex
    for _ in 0..<256 {
      let j = clean.index(i, offsetBy: 6)
      guard let c = RGB(hex: String(clean[i..<j])) else { return nil }
      out.append(c)
      i = j
    }
    return out
  }
}
