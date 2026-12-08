import Foundation

/// Sums today's Claude Code token usage from ~/.claude/projects transcripts: input, output and cache writes.
/// Cache reads are left out because they re-count the same context on every turn.
final class TokenCounter {
  static let shared = TokenCounter()

  private(set) var today = 0
  var onChange: ((Int) -> Void)?

  private let queue = DispatchQueue(label: "divoom.tokens", qos: .utility)
  private var offsets: [String: UInt64] = [:]
  private var seen = Set<String>()
  private var total = 0
  private var dayStart = Date.distantPast
  private var timer: Timer?

  func start() {
    scan()
    timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.scan() }
  }

  func scan() {
    queue.async { [weak self] in
      guard let self else { return }
      let value = self.rescan()
      DispatchQueue.main.async {
        guard value != self.today else { return }
        self.today = value
        self.onChange?(value)
      }
    }
  }

  private func rescan() -> Int {
    let start = Calendar.current.startOfDay(for: Date())
    if start != dayStart {
      dayStart = start
      offsets = [:]
      seen = []
      total = 0
    }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime]
    let cutoff = iso.string(from: start)
    let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]) else { return total }
    for case let url as URL in walker where url.pathExtension == "jsonl" {
      guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
            let modified = values.contentModificationDate, modified >= start else { continue }
      read(url, cutoff: cutoff)
    }
    return total
  }

  private func read(_ url: URL, cutoff: String) {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return }
    defer { try? handle.close() }
    let offset = offsets[url.path] ?? 0
    guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.readToEnd(), !data.isEmpty else { return }
    guard let lastNewline = data.lastIndex(of: 0x0A) else { return }
    offsets[url.path] = offset + UInt64(lastNewline - data.startIndex + 1)
    let usageMarker = Data("\"usage\"".utf8)
    for line in data[data.startIndex...lastNewline].split(separator: 0x0A) where line.range(of: usageMarker) != nil {
      guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
            let stamp = obj["timestamp"] as? String, stamp >= cutoff,
            let message = obj["message"] as? [String: Any],
            let usage = message["usage"] as? [String: Any] else { continue }
      let key = (message["id"] as? String) ?? (obj["requestId"] as? String) ?? (obj["uuid"] as? String) ?? UUID().uuidString
      guard seen.insert(key).inserted else { continue }
      for field in ["input_tokens", "output_tokens", "cache_creation_input_tokens"] {
        total += (usage[field] as? NSNumber)?.intValue ?? 0
      }
    }
  }

  static func format(_ n: Int) -> String {
    func short(_ v: Double, _ unit: String) -> String {
      v < 10 ? String(format: "%.1f%@", v, unit).replacingOccurrences(of: ".0", with: "") : "\(Int(v))\(unit)"
    }
    switch n {
    case ..<1000: return "\(n)"
    case ..<1_000_000: return short(Double(n) / 1000, "K")
    case ..<1_000_000_000: return short(Double(n) / 1_000_000, "M")
    default: return short(Double(n) / 1_000_000_000, "B")
    }
  }
}
