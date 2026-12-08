import AppKit

/// Payload builders for the Timebox Evo serial protocol. Each returns the command payload before framing.
enum Evo {
  static func brightness(_ level: Int) -> [UInt8] { [0x74, clamp(level, 0, 100)] }

  static func volume(_ level: Int) -> [UInt8] { [0x08, clamp(level, 0, 15)] }

  static func clock(style: Int, color: RGB, showTime: Bool = true, weather: Bool = false, temp: Bool = false, calendar: Bool = false, h24: Bool = true) -> [UInt8] {
    [0x45, 0x00, h24 ? 1 : 0, clamp(style, 0, 5), b(showTime), b(weather), b(temp), b(calendar)] + color.bytes
  }

  static func light(color: RGB, brightness: Int = 100, mode: Int = 0) -> [UInt8] {
    [0x45, 0x01] + color.bytes + [clamp(brightness, 0, 100), clamp(mode, 0, 4), 0x01, 0x00, 0x00, 0x00]
  }

  static let cloud: [UInt8] = [0x45, 0x02]

  static func effects(_ type: Int) -> [UInt8] { [0x45, 0x03, clamp(type, 0, 15)] }

  static func visualizer(_ type: Int) -> [UInt8] { [0x45, 0x04, clamp(type, 0, 11)] }

  static let customAnimation: [UInt8] = [0x45, 0x05]

  static func scoreboard(red: Int, blue: Int) -> [UInt8] {
    let r = clamp(red, 0, 999), bl = clamp(blue, 0, 999)
    return [0x45, 0x06, 0x00, UInt8(Int(r) & 0xff), UInt8(Int(r) >> 8), UInt8(Int(bl) & 0xff), UInt8(Int(bl) >> 8)]
  }

  static func dateTime(_ date: Date = Date()) -> [UInt8] {
    let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    let y = c.year ?? 2026
    return [0x18, UInt8(y % 100), UInt8(y / 100), UInt8(c.month ?? 1), UInt8(c.day ?? 1), UInt8(c.hour ?? 0), UInt8(c.minute ?? 0), UInt8(c.second ?? 0), 0x00]
  }

  static func image(_ pixels: [RGB]) -> [UInt8] { [0x44, 0x00, 0x0A, 0x0A, 0x04] + encodeFrame(pixels) }

  /// Encodes 256 pixels as a palette plus LSB-first packed palette indexes.
  static func encodeFrame(_ pixels: [RGB]) -> [UInt8] {
    var palette: [RGB] = []
    var index: [RGB: Int] = [:]
    let indexes = pixels.map { p -> Int in
      if let i = index[p] { return i }
      index[p] = palette.count; palette.append(p); return palette.count - 1
    }
    let bits = max(1, Int(ceil(log2(Double(palette.count)))))
    var packed: [UInt8] = []
    var acc = 0, accBits = 0
    for i in indexes {
      acc |= i << accBits; accBits += bits
      while accBits >= 8 { packed.append(UInt8(acc & 0xff)); acc >>= 8; accBits -= 8 }
    }
    if accBits > 0 { packed.append(UInt8(acc & 0xff)) }
    let size = 7 + palette.count * 3 + packed.count
    return [0xAA, UInt8(size & 0xff), UInt8(size >> 8), 0, 0, 0, UInt8(palette.count & 0xff)] + palette.flatMap(\.bytes) + packed
  }

  static func pixels(from image: NSImage) -> [RGB]? {
    image.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(Media.pixels(from:))
  }

  private static func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> UInt8 { UInt8(min(max(v, lo), hi)) }
  private static func b(_ v: Bool) -> UInt8 { v ? 1 : 0 }
}

struct RGB: Hashable {
  var r: UInt8, g: UInt8, b: UInt8
  init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
  init?(hex: String) {
    let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
    self.init(UInt8(v >> 16 & 0xff), UInt8(v >> 8 & 0xff), UInt8(v & 0xff))
  }
  init(_ color: NSColor) {
    let c = color.usingColorSpace(.sRGB) ?? .black
    self.init(UInt8(c.redComponent * 255), UInt8(c.greenComponent * 255), UInt8(c.blueComponent * 255))
  }
  var bytes: [UInt8] { [r, g, b] }
  var nsColor: NSColor { NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
  static let black = RGB(0, 0, 0)
  static let white = RGB(255, 255, 255)
}
