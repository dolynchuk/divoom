import Accelerate
import AVFoundation
import Foundation

/// Frequency bands the music is split into. Names are what shows use in `react_layers`.
enum Band: Int, CaseIterable {
  case sub, bass, lowMid, mid, highMid, air
  static let edges: [Double] = [20, 60, 150, 500, 2000, 6000, 16000]
  static let names = ["sub", "bass", "lowmid", "mid", "highmid", "air"]
  init?(name: String) {
    guard let i = Self.names.firstIndex(of: name.lowercased()) else { return nil }
    self.init(rawValue: i)
  }
}

/// Band levels at one moment, each from 0 (quiet for this song) to 1 (as loud as this song gets).
struct Levels {
  var bands = [Float](repeating: 0, count: Band.allCases.count)
  var loud: Float = 0
  /// Sixteen equalizer bars from 30 Hz to 16 kHz, spaced evenly in pitch.
  var bars = [Float](repeating: 0, count: Spectrum.barCount)
  /// How far into a build-up the music is, from 0 (none) to 1 (about to drop).
  var build: Float = 0
  static let silent = Levels()

  /// A level by name: a band, "loud", "build", "low" (sub and bass) or "high" (high mids and air).
  func value(_ name: String) -> Float {
    switch name.lowercased() {
    case "loud": return loud
    case "build": return build
    case "low": return max(bands[0], bands[1])
    case "high": return max(bands[4], bands[5])
    default: return Band(name: name).map { bands[$0.rawValue] } ?? loud
    }
  }
}

/// Short-time Fourier analysis: every hop it reports each band's power and spectral flux, the summed rise of
/// log magnitude across the band's bins, which finds a hit even when other bands stay loud.
final class Spectrum {
  struct Frame {
    var power = [Float](repeating: 0, count: Band.allCases.count)
    var flux = [Float](repeating: 0, count: Band.allCases.count)
    var bars = [Float](repeating: 0, count: Spectrum.barCount)
    var total: Float = 0
  }

  static let barCount = 16

  static let fftSize = 2048
  static let hopSize = 256
  /// Flux compares with the spectrum this many hops back, about 21 ms at 48 kHz, so slow swells do not count.
  private static let lag = 4

  let hop: Double
  /// Seconds from a frame's reported time back to its window centre, where a transient shows up.
  let centreDelay: Double
  private let log2n = vDSP_Length(11)
  private let setup: FFTSetup
  private var window: [Float]
  private var ring: [Float]
  private var filled = 0
  private var writePos = 0
  private var sinceHop = 0
  private var frame: [Float]
  private var real: [Float], imag: [Float], mags: [Float]
  private var history: [[Float]]
  private var historyPos = 0
  private let binBand: [Int]
  private let binsPerBand: [Float]
  /// FFT bins summed into each equalizer bar; a bar too narrow for any bin takes the bin nearest its centre.
  private let barBins: [[Int]]

  init(sampleRate: Double) {
    let n = Self.fftSize
    hop = Double(Self.hopSize) / sampleRate
    centreDelay = Double(n / 2) / sampleRate
    setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
    window = [Float](repeating: 0, count: n)
    vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
    ring = [Float](repeating: 0, count: n)
    frame = [Float](repeating: 0, count: n)
    real = [Float](repeating: 0, count: n / 2)
    imag = [Float](repeating: 0, count: n / 2)
    mags = [Float](repeating: 0, count: n / 2)
    history = Array(repeating: [Float](repeating: -10, count: n / 2), count: Self.lag)
    var bb = [Int](repeating: -1, count: n / 2)
    var count = [Float](repeating: 0, count: Band.allCases.count)
    for k in 1..<(n / 2) {
      let f = Double(k) * sampleRate / Double(n)
      if let b = (0..<(Band.edges.count - 1)).first(where: { f >= Band.edges[$0] && f < Band.edges[$0 + 1] }) {
        bb[k] = b
        count[b] += 1
      }
    }
    binBand = bb
    binsPerBand = count.map { max(1, $0) }
    let binHz = sampleRate / Double(n)
    barBins = (0..<Self.barCount).map { i in
      let lo = 30 * pow(16000 / 30, Double(i) / Double(Self.barCount)), hi = 30 * pow(16000 / 30, Double(i + 1) / Double(Self.barCount))
      let bins = (1..<(n / 2)).filter { Double($0) * binHz >= lo && Double($0) * binHz < hi }
      return bins.isEmpty ? [max(1, Int((sqrt(lo * hi) / binHz).rounded()))] : bins
    }
  }

  deinit { vDSP_destroy_fftsetup(setup) }

  /// Feeds mono samples; calls `onFrame` with the index of the sample that completed each hop.
  func feed(_ samples: UnsafeBufferPointer<Float>, onFrame: (Int, Frame) -> Void) {
    let n = Self.fftSize
    for (i, x) in samples.enumerated() {
      ring[writePos] = x
      writePos = (writePos + 1) % n
      filled = min(n, filled + 1)
      sinceHop += 1
      if sinceHop == Self.hopSize {
        sinceHop = 0
        if filled == n { onFrame(i, analyse()) }
      }
    }
  }

  private func analyse() -> Frame {
    let n = Self.fftSize
    for i in 0..<n { frame[i] = ring[(writePos + i) % n] * window[i] }
    real.withUnsafeMutableBufferPointer { rp in
      imag.withUnsafeMutableBufferPointer { ip in
        var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
        frame.withUnsafeBufferPointer { fp in
          fp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2)) }
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(n / 2))
      }
    }
    var out = Frame()
    let scale = 1 / Float(n * n)
    let past = history[historyPos]
    var now = past
    for k in 1..<(n / 2) {
      let p = mags[k] * scale
      let l = log10(p + 1e-10)
      now[k] = l
      let b = binBand[k]
      guard b >= 0 else { continue }
      out.power[b] += p
      out.flux[b] += max(0, l - past[k])
    }
    history[historyPos] = now
    historyPos = (historyPos + 1) % Self.lag
    for b in 0..<out.flux.count { out.flux[b] /= binsPerBand[b] }
    for (i, bins) in barBins.enumerated() { out.bars[i] = bins.reduce(0) { $0 + mags[$1] * scale } }
    out.total = out.power.reduce(0, +)
    return out
  }

  /// Onset strength for kicks, snares and hats, and all three combined, from one frame's band flux.
  static func onsets(_ f: Frame) -> (kick: Float, snare: Float, hat: Float, all: Float) {
    let kick = 0.6 * f.flux[0] + 0.4 * f.flux[1]
    let snare = 0.3 * f.flux[2] + 0.3 * f.flux[3] + 0.4 * f.flux[4]
    let hat = f.flux[5]
    return (kick, snare, hat, kick + 0.8 * snare + 0.5 * hat)
  }
}

/// Turns band power into 0-1 levels that adapt to the song: each band tracks its own 10th and 95th percentile over
/// roughly half a minute, so an ordinary moment sits mid-way and only real peaks reach 1. Levels rise within a frame
/// and fall over about 150 ms.
struct LevelMeter {
  private var low: [Float], high: [Float], value: [Float]
  private let hop: Float

  init(hop: Double, count: Int = Band.allCases.count + 1) {
    self.hop = Float(hop)
    low = [Float](repeating: -6, count: count)
    high = [Float](repeating: -2, count: count)
    value = [Float](repeating: 0, count: count)
  }

  mutating func update(_ powers: [Float]) -> [Float] {
    let step = hop * 1.5
    for i in 0..<powers.count {
      let l = log10(powers[i] + 1e-10)
      if l > -9.5 {
        low[i] += step * (0.10 - (l < low[i] ? 1 : 0)) * 2
        high[i] += step * (0.95 - (l < high[i] ? 1 : 0)) * 2
      }
      high[i] = max(high[i], low[i] + 0.6)
      let target = max(0, min(1, (l - low[i]) / (high[i] - low[i])))
      let rate = target > value[i] ? min(1, hop / 0.012) : min(1, hop / 0.15)
      value[i] += (target - value[i]) * rate
    }
    return value
  }
}

/// Band, loudness and equalizer levels from frames, each adapting to the song.
struct LevelTracker {
  private var bands: LevelMeter
  private var bars: LevelMeter

  init(hop: Double) {
    bands = LevelMeter(hop: hop)
    bars = LevelMeter(hop: hop, count: Spectrum.barCount)
  }

  mutating func update(_ f: Spectrum.Frame, build: Float) -> Levels {
    let v = bands.update(f.power + [f.total])
    var out = Levels()
    out.bands = Array(v.prefix(Band.allCases.count))
    out.loud = v[Band.allCases.count]
    out.bars = bars.update(f.bars)
    out.build = build
    return out
  }
}

/// Finds peaks in an onset curve as it arrives: a value above the running mean plus k deviations, highest within 50 ms.
struct Peaker {
  let span: Int, k: Float, floor: Float, gap: Double, hop: Double
  private var values: [Float] = [], times: [Double] = []
  private var mean: Float = 0, variance: Float = 0
  private var reference: Float = 0.3
  private var last: Double = -100

  init(span: Int, k: Float, floor: Float, gap: Double, hop: Double) {
    self.span = span; self.k = k; self.floor = floor; self.gap = gap; self.hop = hop
  }

  mutating func feed(_ o: Float, _ t: Double) -> (time: Double, strength: Float)? {
    values.append(o); times.append(t)
    let alpha = Float(min(1, hop / 1.0))
    let d = o - mean
    mean += alpha * d
    variance = (1 - alpha) * (variance + alpha * d * d)
    if values.count > 2 * span + 1 { values.removeFirst(); times.removeFirst() }
    guard values.count == 2 * span + 1 else { return nil }
    let c = values[span]
    reference = max(reference * 0.9997, c)
    guard c > floor, c > mean + k * sqrt(variance), c >= values.max()!, times[span] - last >= gap else { return nil }
    last = times[span]
    return (times[span], min(1, c / max(reference * 0.9, 1e-4)))
  }
}

/// Coarse picture of the music every 100 ms, for finding drops, build-ups and sections.
struct Texture {
  /// Band power in bels, total power in bels, and onsets per second.
  var bands = [Double](repeating: -10, count: Band.allCases.count)
  var total: Double = -10
  var density: Double = 0
  var low: Double { log10(pow(10, bands[0]) + pow(10, bands[1])) }
  var high: Double { log10(pow(10, bands[4]) + pow(10, bands[5])) }

  /// Averages power, not bels, so the gaps between kicks do not drag a loud stretch down.
  static func mean(_ xs: ArraySlice<Texture>) -> Texture {
    var m = Texture()
    guard !xs.isEmpty else { return m }
    let n = Double(xs.count)
    m.bands = (0..<m.bands.count).map { b in log10(xs.reduce(0) { $0 + pow(10, $1.bands[b]) } / n) }
    m.total = log10(xs.reduce(0) { $0 + pow(10, $1.total) } / n)
    m.density = xs.reduce(0) { $0 + $1.density } / n
    return m
  }

  /// The median of half-second power means of `key`, so a short loud stab does not hide a breakdown.
  static func median(_ xs: ArraySlice<Texture>, _ key: (Texture) -> Double) -> Double {
    guard !xs.isEmpty else { return -10 }
    var parts: [Double] = []
    var i = xs.startIndex
    while i < xs.endIndex { let j = min(xs.endIndex, i + 5); parts.append(key(mean(xs[i..<j]))); i = j }
    return parts.sorted()[parts.count / 2]
  }

  /// How different two stretches sound: band balance and loudness in bels, onset density scaled to match.
  static func distance(_ a: Texture, _ b: Texture) -> Double {
    let ta = a.bands.map { $0 - a.total }, tb = b.bands.map { $0 - b.total }
    var d = 0.0
    for i in 0..<ta.count { d += (ta[i] - tb[i]) * (ta[i] - tb[i]) }
    d += 2 * (a.total - b.total) * (a.total - b.total)
    d += 0.02 * (a.density - b.density) * (a.density - b.density)
    return sqrt(d)
  }
}

/// Collects 100 ms textures from frames.
struct TextureBinner {
  private var acc = [Double](repeating: 0, count: Band.allCases.count)
  private var total = 0.0
  private var hits = 0
  private var count = 0
  private let perBin: Int
  private let binSeconds: Double

  init(hop: Double, seconds: Double = 0.1) {
    perBin = max(1, Int((seconds / hop).rounded()))
    binSeconds = Double(perBin) * hop
  }

  mutating func add(_ f: Spectrum.Frame, onset: Bool) -> Texture? {
    for b in 0..<acc.count { acc[b] += Double(f.power[b]) }
    total += Double(f.total)
    if onset { hits += 1 }
    count += 1
    guard count == perBin else { return nil }
    var t = Texture()
    t.bands = acc.map { log10($0 / Double(count) + 1e-10) }
    t.total = log10(total / Double(count) + 1e-10)
    t.density = Double(hits) / binSeconds
    acc = acc.map { _ in 0 }; total = 0; hits = 0; count = 0
    return t
  }
}

// MARK: Files

/// Beats, drops, build-ups, sections and band levels found in an audio file, so a show can move in time with its music.
struct MusicAnalysis {
  struct Hit { let time: TimeInterval; let strength: Float }
  var kicks: [Hit] = []
  var snares: [Hit] = []
  var hats: [Hit] = []
  var drops: [TimeInterval] = []
  /// Stretches that build tension toward a drop.
  var builds: [(start: TimeInterval, end: TimeInterval)] = []
  /// A steady beat grid at the song's tempo, each beat nudged onto the nearest kick.
  var beats: [Hit] = []
  var bpm: Double = 0
  /// Stretches of the song with steady character. Each starts on a strong hit; energy runs from 0 (calmest) to 1 (most intense).
  struct Section { let start: TimeInterval; let end: TimeInterval; let energy: Double }
  var sections: [Section] = []
  /// Band levels every `levelStep` seconds.
  var levels: [Levels] = []
  var levelStep: Double = 0.01

  func levels(at t: TimeInterval) -> Levels {
    guard !levels.isEmpty, t >= 0 else { return .silent }
    return levels[min(levels.count - 1, Int(t / levelStep))]
  }

  private static var cache: [URL: MusicAnalysis] = [:]
  private static let lock = NSLock()

  static func cached(_ url: URL) -> MusicAnalysis? { lock.lock(); defer { lock.unlock() }; return cache[url] }

  /// Analyses on a background queue and calls back on the main queue.
  static func load(_ url: URL, done: @escaping (MusicAnalysis) -> Void) {
    if let hit = cached(url) { done(hit); return }
    DispatchQueue.global(qos: .userInitiated).async {
      let result = analyse(url)
      lock.lock(); cache[url] = result; lock.unlock()
      DispatchQueue.main.async { done(result) }
    }
  }

  static func analyse(_ url: URL) -> MusicAnalysis {
    guard let file = try? AVAudioFile(forReading: url) else { return MusicAnalysis() }
    let sr = file.processingFormat.sampleRate
    let spectrum = Spectrum(sampleRate: sr)
    let hop = spectrum.hop
    let perSec = 1 / hop
    var frames: [Spectrum.Frame] = []
    let chunk: AVAudioFrameCount = 1 << 16
    guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else { return MusicAnalysis() }
    let channels = Int(file.processingFormat.channelCount)
    var mono = [Float](repeating: 0, count: Int(chunk))
    while (try? file.read(into: buf, frameCount: chunk)) != nil, buf.frameLength > 0, let data = buf.floatChannelData {
      let len = Int(buf.frameLength)
      for i in 0..<len {
        var x: Float = 0
        for c in 0..<channels { x += data[c][i] }
        mono[i] = x / Float(channels)
      }
      mono.withUnsafeBufferPointer { spectrum.feed(UnsafeBufferPointer(rebasing: $0[0..<len])) { _, f in frames.append(f) } }
    }
    return analyse(frames: frames, hop: hop, perSec: perSec, centreDelay: spectrum.centreDelay)
  }

  static func analyse(frames: [Spectrum.Frame], hop: Double, perSec: Double, centreDelay: Double) -> MusicAnalysis {
    let n = frames.count
    let win = Int(0.5 * perSec), peakSpan = max(2, Int(0.05 * perSec))
    guard n > 2 * win + 10 else { return MusicAnalysis() }
    let firstEnd = Double(Spectrum.fftSize) * hop / Double(Spectrum.hopSize)
    func time(_ i: Int) -> Double { max(0, firstEnd + Double(i) * hop - centreDelay) }

    let ons = frames.map(Spectrum.onsets)
    let kickO = ons.map(\.kick), snareO = ons.map(\.snare), hatO = ons.map(\.hat), allO = ons.map(\.all)

    func pick(_ o: [Float], k: Float, floor: Float, minGap: Double) -> [(Int, Float)] {
      var raw: [(Int, Float)] = []
      var last = -100000
      let gap = Int(minGap * perSec)
      var sum: Float = 0, sum2: Float = 0
      for i in 0..<min(n, 2 * win) { sum += o[i]; sum2 += o[i] * o[i] }
      for i in win..<(n - win) {
        let add = o[i + win - 1], drop = i - win - 1 >= 0 ? o[i - win - 1] : 0
        if i > win { sum += add - drop; sum2 += add * add - drop * drop }
        let m = sum / Float(2 * win), sd = sqrt(max(0, sum2 / Float(2 * win) - m * m))
        guard o[i] > m + k * sd, o[i] > floor, i - last >= gap else { continue }
        let lo = max(0, i - peakSpan), hi = min(n - 1, i + peakSpan)
        if o[i] < o[lo...hi].max()! { continue }
        raw.append((i, o[i])); last = i
      }
      return raw
    }
    func hits(_ raw: [(Int, Float)]) -> [Hit] {
      let sorted = raw.map(\.1).sorted()
      let top = sorted.isEmpty ? 1 : sorted[min(sorted.count - 1, Int(Float(sorted.count) * 0.9))]
      return raw.map { Hit(time: time($0.0), strength: min(1, $0.1 / max(top, 1e-4))) }
    }

    var result = MusicAnalysis()
    result.kicks = hits(pick(kickO, k: 1.5, floor: Tuning.kickFloor, minGap: 0.25))
    result.snares = hits(pick(snareO, k: 1.5, floor: Tuning.snareFloor, minGap: 0.18))
    result.hats = hits(pick(hatO, k: 1.2, floor: Tuning.hatFloor, minGap: 0.1))
    let allRaw = pick(allO, k: 1.0, floor: Tuning.allFloor, minGap: 0.1)
    let allHits = hits(allRaw)

    // Tempo: autocorrelation of the kick onsets between 60 and 200 BPM, weighted toward 120 BPM to avoid half and double tempo.
    let minLag = Int(0.3 * perSec), maxLag = Int(1.0 * perSec)
    var bestLag = 0, bestScore: Double = 0
    var scores = [Double](repeating: 0, count: maxLag + 2)
    for lag in minLag...maxLag {
      var acc: Double = 0
      var i = 0
      while i + lag < n { acc += Double(kickO[i] * kickO[i + lag]); i += 1 }
      let bpm = 60 / (Double(lag) * hop)
      let w = exp(-pow(log2(bpm / 120), 2) / (2 * 0.45 * 0.45))
      scores[lag] = acc * w
      if scores[lag] > bestScore { bestScore = scores[lag]; bestLag = lag }
    }
    if bestLag > minLag, bestLag < maxLag {
      let a = scores[bestLag - 1], b = scores[bestLag], c = scores[bestLag + 1]
      let denom = a - 2 * b + c
      let frac = denom == 0 ? 0 : 0.5 * (a - c) / denom
      let period = Double(bestLag) + frac
      result.bpm = 60 / (period * hop)
      var bestOff = 0, bestSum: Float = -1
      for off in 0..<Int(period) {
        var sum: Float = 0
        var t = Double(off)
        while Int(t) < n { sum += kickO[Int(t)]; t += period }
        if sum > bestSum { bestSum = sum; bestOff = off }
      }
      let peaks = kickO.filter { $0 > 0 }.sorted()
      let ref = peaks.isEmpty ? 1 : peaks[min(peaks.count - 1, Int(Float(peaks.count) * 0.98))]
      let snap = max(2, Int(0.04 * perSec))
      var t = Double(bestOff)
      while Int(t) < n {
        let c = Int(t.rounded())
        let lo = max(0, c - snap), hi = min(n - 1, c + snap)
        var at = c, best: Float = 0
        for j in lo...hi where kickO[j] > best { best = kickO[j]; at = j }
        let strength = min(1, best / max(ref, 1e-4))
        if strength > 0.25 {
          result.beats.append(Hit(time: time(at), strength: strength))
          t = Double(at) + period
        } else {
          result.beats.append(Hit(time: time(c), strength: 0.15))
          t += period
        }
      }
    }

    // Textures every 100 ms.
    var binner = TextureBinner(hop: hop)
    var tex: [Texture] = []
    let onsetSet = Set(allRaw.map(\.0))
    for (i, f) in frames.enumerated() { if let t = binner.add(f, onset: onsetSet.contains(i)) { tex.append(t) } }
    let bin = 0.1
    let m = tex.count
    func slice(_ a: Double, _ b: Double) -> ArraySlice<Texture> {
      let lo = max(0, min(m, Int(a / bin))), hi = max(lo, min(m, Int(b / bin)))
      return tex[lo..<hi]
    }
    let lows = tex.map(\.low).sorted(), totals = tex.map(\.total).sorted()
    func pct(_ xs: [Double], _ p: Double) -> Double { xs.isEmpty ? 0 : xs[min(xs.count - 1, Int(Double(xs.count) * p))] }
    let lowTypical = pct(lows, 0.5), totalTypical = pct(totals, 0.5)
    func strongest(near t: Double, within w: Double, prefer kicks: Bool = true) -> Double? {
      if kicks, let k = result.kicks.filter({ abs($0.time - t) <= w && $0.strength > 0.4 }).max(by: { $0.strength < $1.strength }) { return k.time }
      return allHits.filter { abs($0.time - t) <= w }.max { $0.strength < $1.strength }?.time
    }

    // Drops: after a stretch without it, the bass comes back hard and stays, or the whole mix jumps and stays louder.
    // A build-up in the 8 s before (highs rising, more hits) adds to the score.
    let duration = Double(n) * hop
    var candidates: [(t: Double, score: Double, build: Double)] = []
    var t = 4.0
    while t < duration - 3 {
      let beforeSlice = slice(t - 4, t - 0.2)
      let before = Texture.mean(beforeSlice), after = Texture.mean(slice(t, t + 2))
      let baseLow = Texture.median(beforeSlice, \.low), baseTotal = Texture.median(beforeSlice, \.total)
      let dLow = after.low - baseLow, dTotal = after.total - baseTotal
      let older = Texture.mean(slice(t - 8, t - 4))
      let rising = max(0, before.high - older.high) + max(0, (before.density - older.density) / 8)
      let breakdown = baseLow < lowTypical - 0.3
      let held = { (key: (Texture) -> Double, over: Double) in
        (0..<6).filter { k in key(Texture.mean(slice(t + Double(k) * 0.5, t + Double(k + 1) * 0.5))) > over }.count >= 5
      }
      var score = 0.0
      if dLow > 0.8, after.low > lowTypical - 0.1, held({ $0.low }, baseLow + 0.6) { score += dLow + (breakdown ? 0.4 : 0) }
      if dTotal > 0.34, after.total > totalTypical - 0.1, held({ $0.total }, baseTotal + 0.25) { score += dTotal }
      if score > 0 { score += min(0.6, rising) }
      if score > 0.9 { candidates.append((t, score, rising)) }
      t += bin
    }
    /// The drop lands on the first strong hit where the bass is already up a quarter second later.
    func landing(_ t: Double) -> Double {
      let base = Texture.median(slice(t - 4, t - 0.2), \.low)
      let hitsNear = (result.kicks.filter { $0.strength > 0.3 } + allHits).filter { $0.time >= t - 1.2 && $0.time <= t + 0.35 }.sorted { $0.time < $1.time }
      if let h = hitsNear.first(where: { Texture.mean(slice($0.time, $0.time + 0.4)).low > base + 0.6 }) { return h.time }
      return strongest(near: t, within: 0.35) ?? t
    }
    // Neighbouring candidates are one event: it starts at the first moment that scores near the event's best.
    var events: [(t: Double, score: Double, build: Double)] = []
    var group: [(t: Double, score: Double, build: Double)] = []
    func close() {
      guard let best = group.map(\.score).max(), let first = group.first(where: { $0.score >= 0.85 * best }) else { return }
      events.append((first.t, best, group.map(\.build).max() ?? 0))
      group = []
    }
    for c in candidates {
      if let last = group.last, c.t - last.t > 0.35 { close() }
      group.append(c)
    }
    close()
    var taken: [Double] = []
    for c in events.sorted(by: { $0.score > $1.score }) where !taken.contains(where: { abs($0 - c.t) < 6 }) {
      let at = landing(c.t)
      taken.append(at)
      let before = Texture.mean(slice(c.t - 4, c.t - 0.2))
      if c.build > 0.25 || before.low < lowTypical { result.builds.append((max(0, at - 8), at)) }
    }
    result.drops = taken.sorted()
    result.builds.sort { $0.start < $1.start }

    // Sections: peaks of novelty, where the 4 s ahead sound unlike the 4 s behind, plus drops, then long stretches split near 16 s.
    var novelty = [Double](repeating: 0, count: m)
    for i in 0..<m {
      let tt = Double(i) * bin
      guard tt > 3, tt < duration - 3 else { continue }
      novelty[i] = Texture.distance(Texture.mean(slice(tt - 4, tt)), Texture.mean(slice(tt, tt + 4)))
    }
    let nMean = novelty.reduce(0, +) / Double(max(1, m))
    let nSD = sqrt(novelty.reduce(0) { $0 + ($1 - nMean) * ($1 - nMean) } / Double(max(1, m)))
    var cuts: [Double] = [0] + result.drops
    for i in novelty.indices.sorted(by: { novelty[$0] > novelty[$1] }) {
      guard novelty[i] > nMean + 1.2 * nSD else { break }
      let lo = max(0, i - 10), hi = min(m - 1, i + 10)
      guard novelty[i] >= novelty[lo...hi].max()! else { continue }
      let tt = Double(i) * bin
      if (cuts.map { abs($0 - tt) }.min() ?? 99) >= 4 { cuts.append(strongest(near: tt, within: 0.6) ?? tt) }
    }
    cuts.sort()
    var split: [Double] = []
    for (k, c) in cuts.enumerated() {
      split.append(c)
      let next = k + 1 < cuts.count ? cuts[k + 1] : duration
      let pieces = Int((next - c) / 16)
      if pieces >= 2 {
        let len = (next - c) / Double(pieces)
        for p in 1..<pieces {
          let tt = c + Double(p) * len
          split.append(strongest(near: tt, within: 1) ?? tt)
        }
      }
    }
    split.sort()
    let bounds = split + [duration]
    let raw = (0..<split.count).map { k -> (Double, Double, Texture) in (bounds[k], bounds[k + 1], Texture.mean(slice(bounds[k], bounds[k + 1]))) }
      .filter { $0.1 - $0.0 > 1 }
    // Energy: how loud, how much bass and how busy a section is, each ranked against the song's other sections.
    func ranks(_ xs: [Double]) -> [Double] {
      let s = xs.sorted()
      return xs.map { x in Double(s.firstIndex(of: x) ?? 0) / Double(max(1, s.count - 1)) }
    }
    let rLoud = ranks(raw.map(\.2.total)), rLow = ranks(raw.map(\.2.low)), rBusy = ranks(raw.map(\.2.density))
    result.sections = raw.indices.map { k in
      let isDrop = result.drops.contains { abs($0 - raw[k].0) < 0.5 }
      let e = 0.5 * rLoud[k] + 0.25 * rLow[k] + 0.25 * rBusy[k]
      return Section(start: raw[k].0, end: raw[k].1, energy: isDrop ? max(e, 0.9) : e)
    }

    // Levels every 10 ms for the pictures, with build progress ramping toward each drop.
    var meter = LevelTracker(hop: hop)
    let step = max(1, Int((0.01 / hop).rounded()))
    result.levelStep = Double(step) * hop
    for (i, f) in frames.enumerated() {
      let tt = time(i)
      let build = result.builds.first { tt >= $0.start && tt < $0.end }.map { Float(pow((tt - $0.start) / ($0.end - $0.start), 1.5)) } ?? 0
      let l = meter.update(f, build: build)
      if i % step == 0 { result.levels.append(l) }
    }
    return result
  }

  /// Onset floors for the band flux curves. Flux is the mean rise in bels per bin over 21 ms.
  enum Tuning {
    static let kickFloor: Float = 0.12
    static let snareFloor: Float = 0.09
    static let hatFloor: Float = 0.08
    static let allFloor: Float = 0.16
  }
}

// MARK: Live

/// Finds hits, a steady beat, drops, build-ups and sections in live audio, the same way MusicAnalysis does for files.
/// Times are host-clock seconds of when the sound left Spotify, before the speaker's delay.
final class LiveAnalyzer {
  enum Event { case beat(Double, Float), snare(Double), hat(Double), drop(Double), section(Double, Double) }
  var onEvent: (Event) -> Void = { _ in }
  private(set) var bpm: Double = 0

  private let spectrum: Spectrum
  private let hop: Double
  private var peakers: [Peaker]
  private var meter: LevelTracker
  private var binner: TextureBinner
  private var tex: [Texture] = []
  private var texTime: [Double] = []

  private var kickTimes: [Double] = []
  private var period: Double = 0
  private var nextBeat: Double = 0
  private var synthetic = 0
  private var lastBeat: Double = 0

  private var lastDrop: Double = -100
  /// Bass level of the last drop; if the bass falls well below it straight away, that was a stab and the next drop may follow sooner.
  private var dropLow: Double = -10
  private var dropArmedUntil: Double = 0
  private var lastSection: Double = -100
  private var sectionArmedUntil: Double = 0
  private var pendingSectionEnergy: Double = 0.5
  private var buildStart: Double = 0
  private var build: Float = 0

  enum Tuning { static var sectionDistance = 1.0 }

  private let lock = NSLock()
  private var levelRing: [(time: Double, levels: Levels)] = []

  init(sampleRate: Double) {
    spectrum = Spectrum(sampleRate: sampleRate)
    hop = spectrum.hop
    let span = max(2, Int(0.03 / hop))
    peakers = [Peaker(span: span, k: 1.5, floor: MusicAnalysis.Tuning.kickFloor, gap: 0.25, hop: hop),
               Peaker(span: span, k: 1.5, floor: MusicAnalysis.Tuning.snareFloor, gap: 0.18, hop: hop),
               Peaker(span: span, k: 1.2, floor: MusicAnalysis.Tuning.hatFloor, gap: 0.10, hop: hop),
               Peaker(span: span, k: 1.0, floor: MusicAnalysis.Tuning.allFloor, gap: 0.10, hop: hop)]
    meter = LevelTracker(hop: hop)
    binner = TextureBinner(hop: hop)
  }

  /// Forgets the song so far, for a new track.
  func reset() {
    kickTimes = []; period = 0; bpm = 0; synthetic = 0
    tex = []; texTime = []
    lastDrop = -100; lastSection = -100; dropArmedUntil = 0; sectionArmedUntil = 0; build = 0; buildStart = 0
  }

  /// Band levels of the sound that left Spotify at host time `t`. Safe to call from any thread.
  func levels(at t: Double) -> Levels {
    lock.lock(); defer { lock.unlock() }
    guard let i = levelRing.lastIndex(where: { $0.time <= t }) else { return levelRing.first?.levels ?? .silent }
    return levelRing[i].levels
  }

  func feed(_ samples: UnsafeBufferPointer<Float>, start: Double) {
    let sr = 1 / hop * Double(Spectrum.hopSize)
    spectrum.feed(samples) { i, f in
      process(f, at: start + Double(i + 1) / sr - spectrum.centreDelay)
    }
  }

  private func process(_ f: Spectrum.Frame, at t: Double) {
    let o = Spectrum.onsets(f)
    if let k = peakers[0].feed(o.kick, t) { kick(k.time, k.strength) }
    if let s = peakers[1].feed(o.snare, t) { onEvent(.snare(s.time)) }
    if let h = peakers[2].feed(o.hat, t) { onEvent(.hat(h.time)) }
    let strong = peakers[3].feed(o.all, t)
    if let c = strong { strongHit(c.time, c.strength) }

    if period > 0, synthetic < 4, t > nextBeat + 0.08 {
      onEvent(.beat(nextBeat, 0.3))
      lastBeat = nextBeat
      nextBeat += period
      synthetic += 1
    }

    let levels = meter.update(f, build: build)
    lock.lock()
    levelRing.append((t, levels))
    if levelRing.count > 1200 { levelRing.removeFirst(levelRing.count - 1000) }
    lock.unlock()

    if dropArmedUntil > 0, t > dropArmedUntil { fireDrop(dropArmedUntil) }
    if sectionArmedUntil > 0, t > sectionArmedUntil { fireSection(sectionArmedUntil) }
    guard let x = binner.add(f, onset: strong != nil) else { return }
    tex.append(x); texTime.append(t)
    if tex.count > 900 { tex.removeFirst(100); texTime.removeFirst(100) }
    watchTexture(t)
  }

  /// Every 100 ms: tracks build-ups, arms a drop when the bass or the whole mix comes back hard, and arms a section change
  /// when the last 2 s sound unlike the 6 s before.
  private func watchTexture(_ t: Double) {
    let m = tex.count
    guard m >= 40 else { return }
    let now = Texture.mean(tex[(m - 3)..<m])
    let before = Texture.mean(tex[max(0, m - 43)..<(m - 3)])
    let older = Texture.mean(tex[max(0, m - 80)..<max(1, m - 40)])
    let lows = tex.map(\.low).sorted()
    let lowTypical = tex.count >= 200 ? lows[lows.count / 2] : -10
    let baseLow = Texture.median(tex[max(0, m - 43)..<(m - 3)], \.low)

    let rising = (before.high - older.high) + (before.density - older.density) / 8
    let breakdown = baseLow < max(lowTypical, now.low) - 0.6
    if rising > 0.15 || (breakdown && now.high >= before.high) {
      if build == 0 { buildStart = t }
      build = Float(min(1, (t - buildStart) / 8))
    } else if now.low > lowTypical || now.total < before.total - 0.3 {
      build = max(0, build - 0.1)
    }

    let baseTotal = Texture.median(tex[max(0, m - 43)..<(m - 3)], \.total)
    let dLow = now.low - baseLow, dTotal = now.total - baseTotal
    var score = 0.0
    let lowStrong = tex.count >= 200 ? lows[lows.count * 9 / 10] - 0.4 : -2.0
    if dLow > 1.0, now.low > lowStrong { score += dLow }
    if dTotal > 0.5 { score += dTotal }
    if score > 0 { score += Double(build) * 0.6 }
    if lastDrop > 0, t - lastDrop > 1.5, t - lastDrop < 1.7, now.low < dropLow - 1.0 { lastDrop = -100 }
    if t - lastDrop > 8, dropArmedUntil == 0, score > 0.9 {
      dropLow = now.low
      dropArmedUntil = t + 0.3
    }

    guard m >= 60, sectionArmedUntil == 0, dropArmedUntil == 0, t - lastSection >= 8 else { return }
    let recent = Texture.mean(tex[(m - 20)..<m]), prior = Texture.mean(tex[(m - 60)..<(m - 20)])
    let d = Texture.distance(recent, prior)
    if d > Tuning.sectionDistance || t - lastSection > 24 {
      sectionArmedUntil = t + 0.6
      pendingSectionEnergy = energy(of: recent)
    }
  }

  /// Where the given stretch ranks against everything heard so far: loudness, bass and how busy it is.
  private func energy(of x: Texture) -> Double {
    guard tex.count > 20 else { return 0.5 }
    func rank(_ v: Double, _ key: (Texture) -> Double) -> Double { Double(tex.filter { key($0) < v }.count) / Double(tex.count) }
    return 0.5 * rank(x.total, \.total) + 0.25 * rank(x.low, \.low) + 0.25 * min(1, x.density / 8)
  }

  private func strongHit(_ time: Double, _ strength: Float) {
    if dropArmedUntil > 0, strength > 0.5 { fireDrop(time); return }
    if sectionArmedUntil > 0, strength > 0.6 { fireSection(time) }
  }

  private func fireDrop(_ time: Double) {
    dropArmedUntil = 0
    sectionArmedUntil = 0
    lastDrop = time
    lastSection = time
    build = 0
    onEvent(.drop(time))
    onEvent(.section(time, 1))
  }

  private func fireSection(_ time: Double) {
    sectionArmedUntil = 0
    lastSection = time
    onEvent(.section(time, pendingSectionEnergy))
  }

  /// Kicks near the predicted beat keep the beat clock in phase; missed beats are filled in for up to four beats.
  private func kick(_ time: Double, _ strength: Float) {
    if strength > 0.3 {
      kickTimes.append(time)
      kickTimes.removeAll { time - $0 > 10 }
      if kickTimes.count >= 6 { estimatePeriod() }
    }
    if period > 0, abs(time - nextBeat) < 0.08 || time - lastBeat > period * 1.5 {
      onEvent(.beat(time, strength))
      lastBeat = time
      nextBeat = time + period
      synthetic = 0
    } else if period == 0 {
      onEvent(.beat(time, strength))
      lastBeat = time
    }
  }

  private func estimatePeriod() {
    var hist = [Double](repeating: 0, count: 71)
    for i in 0..<kickTimes.count {
      for j in (i + 1)..<kickTimes.count {
        let ioi = kickTimes[j] - kickTimes[i]
        for k in 1...4 {
          let p = ioi / Double(k)
          guard p >= 0.3, p <= 1.0 else { continue }
          let bpm = 60 / p
          let w = exp(-pow(log2(bpm / 120), 2) / (2 * 0.45 * 0.45))
          hist[Int(((p - 0.3) / 0.01).rounded())] += w / Double(k)
        }
      }
    }
    guard let best = hist.indices.max(by: { hist[$0] < hist[$1] }), hist[best] > 0 else { return }
    let lo = max(0, best - 1), hi = min(70, best + 1)
    let total = hist[lo...hi].reduce(0, +)
    let center = (lo...hi).reduce(0.0) { $0 + Double($1) * hist[$1] } / max(total, 1e-9)
    period = 0.3 + center * 0.01
    bpm = 60 / period
  }
}
