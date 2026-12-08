import Foundation
import Network

/// Local HTTP control API on 127.0.0.1:7357, used by the `divoom` CLI.
final class Server {
  static let shared = Server()
  static let port: NWEndpoint.Port = 7357
  private var listener: NWListener?

  func start() {
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: Self.port)
    params.allowLocalEndpointReuse = true
    guard let l = try? NWListener(using: params) else { return }
    l.newConnectionHandler = { [weak self] c in self?.handle(c) }
    l.start(queue: .main)
    listener = l
  }

  private func handle(_ c: NWConnection) {
    c.start(queue: .main)
    receive(c, buffer: Data())
  }

  private func receive(_ c: NWConnection, buffer: Data) {
    c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
      var buffer = buffer
      if let data { buffer.append(data) }
      guard let split = buffer.range(of: Data("\r\n\r\n".utf8)) else {
        if done || error != nil || buffer.count > 8 << 20 { c.cancel() } else { self?.receive(c, buffer: buffer) }
        return
      }
      let head = String(decoding: buffer[..<split.lowerBound], as: UTF8.self)
      let length = head.split(separator: "\r\n")
        .first { $0.lowercased().hasPrefix("content-length:") }
        .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
      let body = buffer[split.upperBound...]
      if body.count < length, !done, error == nil { self?.receive(c, buffer: buffer); return }
      let target = head.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
      let respond = { (code: String, text: String) in
        let resp = "HTTP/1.1 \(code)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(text.utf8.count + 1)\r\nConnection: close\r\n\r\n\(text)\n"
        c.send(content: Data(resp.utf8), completion: .contentProcessed { _ in c.cancel() })
      }
      guard Self.isLocalClient(head) else { respond("403 Forbidden", "only local tools may use this API"); return }
      if var comps = URLComponents(string: "http://x" + target), comps.path == "/youtube" {
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        var q: [String: String] = [:]
        comps.queryItems?.forEach { q[$0.name] = $0.value }
        Controller.shared.playYouTube(q["url"] ?? "", sound: q["sound"].map { $0 == "1" || $0 == "true" },
                                      loop: q["loop"].map { $0 == "1" || $0 == "true" },
                                      volume: q["volume"].flatMap(Double.init).map { $0 / 100 }, fps: q["fps"].flatMap(Int.init) ?? 10) { ok, text in
          respond(ok ? "200 OK" : "400 Bad Request", text)
        }
        return
      }
      let (code, text) = Self.route(target, body: Data(body))
      respond(code, text)
    }
  }

  /// Refuses requests from web pages: browsers send Origin or Sec-Fetch headers, and DNS rebinding sends a foreign Host.
  private static func isLocalClient(_ head: String) -> Bool {
    let headers = head.split(separator: "\r\n").dropFirst().map { $0.lowercased() }
    if headers.contains(where: { $0.hasPrefix("origin:") || $0.hasPrefix("sec-fetch-") }) { return false }
    guard let host = headers.first(where: { $0.hasPrefix("host:") })?.dropFirst(5).trimmingCharacters(in: .whitespaces) else { return true }
    let name = host.split(separator: ":").first.map(String.init) ?? host
    return ["127.0.0.1", "localhost"].contains(name)
  }

  private static func route(_ target: String, body: Data) -> (String, String) {
    guard var comps = URLComponents(string: "http://x" + target) else { return ("400 Bad Request", "bad url") }
    comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
    var q: [String: String] = [:]
    comps.queryItems?.forEach { q[$0.name] = $0.value }
    let ctl = Controller.shared
    let int = { (k: String, d: Int) in q[k].flatMap(Int.init) ?? d }
    let color = { (k: String, d: RGB) in q[k].flatMap(RGB.init(hex:)) ?? d }

    switch comps.path {
    case "/status":
      let showing = ctl.current?.title ?? "nothing set by this app"
      return ("200 OK", "\(ctl.status). Showing: \(showing). Brightness \(Int(ctl.brightness)), volume \(Int(ctl.volume)). Claude Code tokens today: \(TokenCounter.format(ctl.tokensToday)). Active subagents: \(ctl.activeAgents).\(ctl.reacting ? " Reacting to music: \(ctl.beatsSeen) bounces and \(ctl.dropsSeen) drops so far." : "")\(ctl.talkStatus)")
    case "/connect":
      ctl.connect(); return ("200 OK", "connecting")
    case "/address":
      guard let v = q["v"], !v.isEmpty else { return ("400 Bad Request", "missing address") }
      ctl.setAddress(v); return ("200 OK", "address set")
    case "/forget":
      ctl.forgetDevice(); return ("200 OK", "forgotten")
    case "/disconnect":
      ctl.disconnect(); return ("200 OK", "disconnected")
    case "/brightness":
      ctl.setBrightness(int("v", 60))
    case "/volume":
      ctl.setVolume(int("v", 8))
    case "/off":
      ctl.turnOff()
    case "/clock":
      ctl.clockStyle = int("style", ctl.clockStyle)
      ctl.clockColor = color("color", ctl.clockColor)
      ctl.showClock()
    case "/light":
      ctl.lightColor = color("color", ctl.lightColor)
      ctl.lightMode = int("mode", ctl.lightMode)
      ctl.showLight()
    case "/cloud":
      ctl.showGallery()
    case "/effects":
      ctl.showEffect(int("type", 0))
    case "/visualizer":
      ctl.showVisualizer(int("type", 0))
    case "/animation":
      ctl.showCustomAnimations()
    case "/score":
      ctl.red = int("red", 0); ctl.blue = int("blue", 0); ctl.showScore()
    case "/synctime":
      ctl.send(Evo.dateTime())
    case "/image":
      guard let path = q["path"], ctl.showImage(url: URL(fileURLWithPath: path)) else { return ("400 Bad Request", "cannot read image") }
    case "/fill":
      ctl.canvas = [RGB](repeating: color("color", .black), count: 256); ctl.showCanvas()
    case "/text":
      guard let text = q["text"], !text.isEmpty else { return ("400 Bad Request", "missing text") }
      ctl.text = text
      ctl.textColor = color("color", ctl.textColor)
      ctl.textBackground = color("background", .black)
      ctl.textSpeed = q["speed"].flatMap(Double.init) ?? ctl.textSpeed
      ctl.textLarge = q["size"] == "large"
      ctl.textRainbow = q["color"] == "rainbow"
      ctl.showText()
    case "/frames":
      guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let hexFrames = json["frames"] as? [String], !hexFrames.isEmpty else { return ("400 Bad Request", "body must be JSON with a frames array of hex strings") }
      let frames = hexFrames.compactMap(Media.frame(hex:))
      guard frames.count == hexFrames.count else { return ("400 Bad Request", "each frame needs 256 six-digit hex colors") }
      let delay = max(0.04, (json["delay"] as? Double) ?? 0.1)
      ctl.showClip(Clip(frames: frames, delays: Array(repeating: delay, count: frames.count), loop: (json["loop"] as? Bool) ?? true))
    case "/mascot":
      guard ctl.mascotClip != nil else { return ("500 Internal Server Error", "mascot show is missing from the app bundle") }
      ctl.showMascot()
    case "/video_volume":
      guard let v = q["v"].flatMap(Double.init) else { return ("400 Bad Request", "v must be 0 to 100") }
      ctl.videoVolume = min(max(v / 100, 0), 1)
      return ("200 OK", "video sound at \(Int(ctl.videoVolume * 100))%")
    case "/talk":
      if q["on"] == "0" { ctl.showClock(); return ("200 OK", "stopped listening") }
      ctl.startTalk()
      return ("200 OK", "listening")
    case "/ask":
      guard let text = q["q"], !text.isEmpty else { return ("400 Bad Request", "missing q") }
      ctl.askMascot(text)
      return ("200 OK", "asked")
    case "/play":
      guard let name = q["name"], let show = ctl.shows.first(where: { $0.name == name }) ?? { ctl.reloadShows(); return ctl.shows.first { $0.name == name } }() else { return ("404 Not Found", "no saved show with that name") }
      ctl.playShow(show)
      return ("200 OK", "playing \(show.name)")
    case "/tv":
      if q["on"] == "0" { ctl.stopTV(); return ("200 OK", "stopped") }
      if let topic = q["topic"], !topic.isEmpty { ctl.tvTopic = topic }
      if let model = q["model"], TVWriter.models.contains(where: { $0.id == model }) { ctl.tvModel = model }
      ctl.startTV()
      return ("200 OK", "Tuning in to \(ctl.tvTopic). " + ctl.tvScenes.map(\.caption).joined(separator: "; "))
    case "/tvinfo":
      return ("200 OK", "Scene \(ctl.tvNow + 1) of \(ctl.tvScenes.count). \(ctl.tvTokens) output tokens, $\(String(format: "%.4f", ctl.tvCost)). \(ctl.tvStatus)\n" + ctl.tvScenes.map(\.caption).joined(separator: "\n") + "\n" + ctl.tvLog.joined(separator: "\n"))
    case "/spotify":
      if q["on"] == "0" { ctl.stopSpotifyShow(); return ("200 OK", "stopped") }
      if let error = ctl.startSpotifyShow(named: q["show"]) { return ("409 Conflict", "Showing \(ctl.spotifyShowName), but: \(error)") }
      let now = ctl.spotify
      return ("200 OK", "Syncing \(ctl.spotifyShowName) to Spotify\(now.track.isEmpty ? "" : ": \(now.track) by \(now.artist)").")
    case "/sync":
      let ms = Int((ctl.audioLatencyPublic * 1000).rounded())
      return ("200 OK", "Output: \(MusicPlayer.outputDeviceName()). Audio latency \(ms) ms, sync offset \(Int(ctl.syncOffsetMs)) ms. Analysis: \(ctl.analysisSummary.isEmpty ? "not ready" : ctl.analysisSummary).\nLevels: \(ctl.levelsSummary).\nPlaying at \(String(format: "%.2f", ctl.musicTimePublic)) s.\n\(ctl.sceneLog.joined(separator: "\n"))\n\(ctl.fireLog.suffix(12).joined(separator: "\n"))")
    case "/rx":
      return ("200 OK", ctl.recentReceived.joined(separator: "\n"))
    case "/sequence":
      guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return ("400 Bad Request", "body must be a JSON object") }
      do { try ctl.playAndSave(json) } catch let f as Sequence.Failure { return ("400 Bad Request", f.message) } catch { return ("400 Bad Request", "\(error)") }
      return ("200 OK", "playing")
    case "/claude":
      let events = ["working", "waiting", "done", "idle", "agent_start", "agent_stop"]
      guard let event = q["state"], events.contains(event) else { return ("400 Bad Request", "state must be one of \(events.joined(separator: ", "))") }
      ctl.claudeEvent(event)
    case "/raw":
      guard let hex = q["hex"], let bytes = hexBytes(hex) else { return ("400 Bad Request", "bad hex") }
      ctl.send(bytes)
    default:
      return ("404 Not Found", "unknown command")
    }
    return ("200 OK", "ok")
  }

  private static func hexBytes(_ s: String) -> [UInt8]? {
    let clean = s.filter { !$0.isWhitespace }
    guard clean.count % 2 == 0 else { return nil }
    var out: [UInt8] = []
    var i = clean.startIndex
    while i < clean.endIndex {
      let j = clean.index(i, offsetBy: 2)
      guard let b = UInt8(clean[i..<j], radix: 16) else { return nil }
      out.append(b); i = j
    }
    return out
  }
}
