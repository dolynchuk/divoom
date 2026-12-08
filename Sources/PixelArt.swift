import Foundation

/// 16 × 16 frames for the Claude Code status display.
enum PixelArt {
  static let claudeOrange = RGB(217, 119, 87)
  static let amber = RGB(255, 176, 32)
  static let green = RGB(70, 200, 110)

  static let working: [[RGB]] = (0..<8).map { starburst(rotation: Double($0) * .pi / 16, color: claudeOrange) }
  static let idle = starburst(rotation: 0, color: claudeOrange, intensity: 0.3)
  static let done = grid(checkRows, ["g": green])
  static let waiting: [[RGB]] = [
    overlay(starburst(rotation: 0, color: claudeOrange, intensity: 0.25), grid(bangRows, ["a": amber])),
    starburst(rotation: 0, color: claudeOrange, intensity: 0.25),
  ]

  /// Eight tapered rays around a round core, alternating long and short like the Claude mark.
  static func starburst(rotation: Double, color: RGB, intensity: Double = 1) -> [RGB] {
    let rays = (0..<8).map { k in (angle: rotation + Double(k) * .pi / 4, length: k % 2 == 0 ? 7.4 : 5.4) }
    let samples = 4
    return (0..<256).map { i in
      let px = Double(i % 16), py = Double(i / 16)
      var hits = 0
      for sy in 0..<samples {
        for sx in 0..<samples {
          let x = px + (Double(sx) + 0.5) / Double(samples) - 8
          let y = py + (Double(sy) + 0.5) / Double(samples) - 8
          if x * x + y * y <= 4.4 { hits += 1; continue }
          for ray in rays {
            let t = x * cos(ray.angle) + y * sin(ray.angle)
            let p = abs(-x * sin(ray.angle) + y * cos(ray.angle))
            if t > 0, t <= ray.length, p <= 1.9 * (1 - t / ray.length) + 0.3 { hits += 1; break }
          }
        }
      }
      return scaled(color, Double(hits) / Double(samples * samples) * intensity)
    }
  }

  static func grid(_ rows: [String], _ palette: [Character: RGB]) -> [RGB] {
    rows.flatMap { row in row.map { palette[$0] ?? .black } }
  }

  private static func overlay(_ base: [RGB], _ top: [RGB]) -> [RGB] {
    zip(base, top).map { $1 == .black ? $0 : $1 }
  }

  private static func scaled(_ c: RGB, _ f: Double) -> RGB {
    let f = min(max(f, 0), 1)
    return RGB(UInt8(Double(c.r) * f), UInt8(Double(c.g) * f), UInt8(Double(c.b) * f))
  }

  private static let checkRows = [
    "................",
    "................",
    "................",
    "..............g.",
    ".............gg.",
    "............ggg.",
    "...........ggg..",
    "..g.......ggg...",
    ".ggg.....ggg....",
    "..ggg...ggg.....",
    "...ggg.ggg......",
    "....ggggg.......",
    ".....ggg........",
    "......g.........",
    "................",
    "................",
  ]

  private static let bangRows = [
    "................",
    "......aaaa......",
    "......aaaa......",
    "......aaaa......",
    "......aaaa......",
    "......aaaa......",
    ".......aa.......",
    ".......aa.......",
    ".......aa.......",
    "................",
    "................",
    "......aaaa......",
    "......aaaa......",
    "......aaaa......",
    "................",
    "................",
  ]
}
