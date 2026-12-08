import AppKit

/// Stdio MCP server. It forwards tool calls to the running app's local API, so Bluetooth stays inside the app.
enum MCPServer {
  static let api = "http://127.0.0.1:7357"

  static func run() -> Never {
    setvbuf(stdout, nil, _IOLBF, 0)
    while let line = readLine(strippingNewline: true) {
      guard let data = line.data(using: .utf8),
            let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let method = msg["method"] as? String else { continue }
      guard let id = msg["id"] else { continue }
      let params = msg["params"] as? [String: Any] ?? [:]
      switch method {
      case "initialize":
        reply(id, result: [
          "protocolVersion": (params["protocolVersion"] as? String) ?? "2025-06-18",
          "capabilities": ["tools": [String: Any]()],
          "serverInfo": ["name": "divoom", "version": "1.0"],
          "instructions": "Controls a Divoom Timebox Evo 16x16 pixel display and speaker over Bluetooth through the Divoom Control macOS app. Use show_pixel_art or show_animation for custom drawings, show_text for scrolling messages.",
        ])
      case "ping":
        reply(id, result: [String: Any]())
      case "tools/list":
        reply(id, result: ["tools": tools])
      case "tools/call":
        let name = params["name"] as? String ?? ""
        let args = params["arguments"] as? [String: Any] ?? [:]
        let (ok, text) = call(name, args)
        reply(id, result: ["content": [["type": "text", "text": text]], "isError": !ok])
      default:
        write(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]])
      }
    }
    exit(0)
  }

  private static func reply(_ id: Any, result: [String: Any]) { write(["jsonrpc": "2.0", "id": id, "result": result]) }

  private static func write(_ obj: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes]) else { return }
    FileHandle.standardOutput.write(data + Data("\n".utf8))
  }

  // MARK: Tools

  private static func schema(_ props: [String: [String: Any]], required: [String] = []) -> [String: Any] {
    ["type": "object", "properties": props, "required": required]
  }

  private static let colorProp: [String: Any] = ["type": "string", "description": "Hex color like ff8800."]
  private static let nameProp: [String: Any] = ["type": "string", "description": "Name for the saved copy. Every show is kept in the app's Saved shows page."]
  private static let musicProp: [String: Any] = ["type": "string", "description": "Absolute path to an audio file (m4a, mp3, wav) that loops on the Mac's audio output while the show plays."]
  private static let rowsProp: [String: Any] = [
    "type": "array", "items": ["type": "string"], "minItems": 16, "maxItems": 16,
    "description": "16 strings of 16 characters, top row first. Each character is a key in palette; '.' and space are black.",
  ]
  private static let paletteProp: [String: Any] = [
    "type": "object", "additionalProperties": ["type": "string"],
    "description": "Maps each character used in rows to a hex color, e.g. {\"r\": \"ff0000\", \"w\": \"ffffff\"}.",
  ]

  static let tools: [[String: Any]] = [
    ["name": "get_status", "description": "Report whether the Timebox Evo is connected and what it shows.", "inputSchema": schema([:])],
    ["name": "show_text", "description": "Scroll a text message across the display. Text that fits in 16 pixels is shown still. Pick speed for the mood: 14-18 calm, 20-26 normal, 30+ urgent.",
     "inputSchema": schema(["text": ["type": "string"],
                            "color": ["type": "string", "description": "Hex color like ff8800, or \"rainbow\"."],
                            "background": colorProp,
                            "speed": ["type": "number", "description": "Pixels per second, 1 to 50. Default 22."],
                            "size": ["type": "string", "enum": ["small", "large"], "description": "small (default): 5x7 letters with lower case, about 2.5 letters on screen. large: capitals at double size, only for one or two short words."]], required: ["text"])],
    ["name": "show_pixel_art", "description": "Show one 16x16 pixel-art image drawn as character rows plus a palette. Draw the subject in its real colors; no neon, rainbow palettes or decorative shapes unless the user asks.",
     "inputSchema": schema(["rows": rowsProp, "palette": paletteProp, "name": nameProp, "music": musicProp], required: ["rows", "palette"])],
    ["name": "show_animation", "description": "Loop a 16x16 frame animation. Each frame is 16 rows of 16 characters using one shared palette. Draw the subject in its real colors; no neon, rainbow palettes or decorative shapes unless the user asks.",
     "inputSchema": schema(["frames": ["type": "array", "items": rowsProp, "minItems": 1],
                            "palette": paletteProp,
                            "fps": ["type": "number", "description": "Frames per second, 1 to 30. Default 8."],
                            "durations": ["type": "array", "items": ["type": "number"], "description": "Optional milliseconds per frame, overriding fps. Hold key poses longer than in-betweens."],
                            "loop": ["type": "boolean", "description": "Repeat forever. Default true."],
                            "name": nameProp, "music": musicProp], required: ["frames", "palette"])],
    ["name": "show_sequence", "description": "Play a multi-scene show: frame animations, still pixel art and scrolling text, joined by transitions (cut, fade, dissolve, wipe, slide_left, slide_right, slide_up, slide_down). Use this for stories, greetings and anything with more than one beat. For long shows, write the same JSON to a file with a script and pass path. Draw what was asked in its real colors, with no neon, rainbow palettes or decorative shapes unless the user asks, and make each scene a different shot (time of day, weather, distance, viewpoint).",
     "inputSchema": schema([
       "path": ["type": "string", "description": "Absolute path to a JSON file with {palette, scenes, loop}. Use instead of the other fields."],
       "name": nameProp,
       "music": musicProp,
       "react": ["type": "boolean", "description": "Make the pictures react to the music: the picture bounces on beats, sparkles pop, build-ups make it tremble and big drops flash a rainbow. Colours change only where react_layers.glow asks; react_layers.particles adds rain. Default true."],
       "palette": paletteProp,
       "loop": ["type": "boolean", "description": "Repeat the whole show. Default true."],
       "scenes": ["type": "array", "description": "Scenes in order.", "items": ["type": "object", "properties": [
         "type": ["type": "string", "enum": ["animation", "pixel_art", "text"]],
         "transition": ["type": "string", "enum": Sequence.transitions, "description": "How this scene enters. Default cut."],
         "transition_frames": ["type": "integer", "description": "2 to 32, default 8 (about 45 ms each)."],
         "palette": ["type": "object", "description": "Extra or overriding palette entries for this scene."],
         "frames": ["type": "array", "items": rowsProp, "description": "animation: the frames."],
         "fps": ["type": "number", "description": "animation: frames per second."],
         "durations": ["type": "array", "items": ["type": "number"], "description": "animation: milliseconds per frame."],
         "repeat": ["type": "integer", "description": "animation or text: times to play this scene. Default 1."],
         "rows": rowsProp,
         "duration": ["type": "number", "description": "pixel_art, or text that fits without scrolling: seconds to hold. Default 2."],
         "text": ["type": "string"], "color": ["type": "string", "description": "Hex or rainbow."], "background": colorProp,
         "speed": ["type": "number"], "size": ["type": "string", "enum": ["large", "small"]],
       ], "required": ["type"]]],
     ])],
    ["name": "sync_show_to_spotify", "description": "Make a saved show dance to whatever the Spotify desktop app plays on this Mac. The app listens to Spotify's sound live (never recorded) and moves the show on beats, drops and changes in the music. Start the song first with the Spotify MCP (SpotifySearch, then SpotifyPlayback start), then call this. Set stop to end it.",
     "inputSchema": schema(["show": ["type": "string", "description": "Name of a saved show, as listed in the app's Saved shows. Default: the last one used with Spotify."],
                            "stop": ["type": "boolean", "description": "Stop syncing instead of starting."]], required: [])],
    ["name": "show_claude_mascot", "description": "Play the built-in Claude mascot show: a 45-second loop where the mascot walks in, waves, types, thinks, dances, naps, celebrates, calls in a crowd of agents, shows today\'s Claude Code token count and walks off.", "inputSchema": schema([:])],
    ["name": "play_youtube", "description": "Stream a YouTube video to the display, scaled and cropped to 16x16. Repeats until something else is shown. Bright, simple, high-contrast videos read best.",
     "inputSchema": schema(["url": ["type": "string", "description": "YouTube video URL."],
                            "sound": ["type": "boolean", "description": "Also play the audio on the Mac's current output. Default false."],
                            "loop": ["type": "boolean", "description": "Repeat until something else is shown. Default true."],
                            "volume": ["type": "integer", "minimum": 0, "maximum": 100, "description": "Sound volume in percent of the Mac's output, 1 is the quietest audible. Defaults to the last value used."],
                            "fps": ["type": "integer", "minimum": 1, "maximum": 20, "description": "Frames per second. Default 10."]], required: ["url"])],
    ["name": "set_video_volume", "description": "Change the sound volume of the playing YouTube video, 0 to 100 percent of the Mac's output.",
     "inputSchema": schema(["level": ["type": "integer", "minimum": 0, "maximum": 100]], required: ["level"])],
    ["name": "start_talk_mode", "description": "Start the talking mascot toy: the app listens on the Timebox microphone, recognizes speech on the Mac, and the mascot answers with a mood animation and text.", "inputSchema": schema([:])],
    ["name": "ask_mascot", "description": "Ask the talking mascot a typed question, as if spoken. It thinks, then answers with a mood animation and scrolling text.",
     "inputSchema": schema(["question": ["type": "string"]], required: ["question"])],
    ["name": "show_image", "description": "Show an image file (PNG, JPEG, GIF, APNG) scaled to 16x16. Animated GIFs play.",
     "inputSchema": schema(["path": ["type": "string", "description": "Absolute file path."]], required: ["path"])],
    ["name": "show_clock", "description": "Show the clock. Styles: 0 full screen, 1 rainbow, 2 boxed, 3 analog square, 4 full screen negative, 5 analog round.",
     "inputSchema": schema(["style": ["type": "integer", "minimum": 0, "maximum": 5], "color": colorProp])],
    ["name": "show_light", "description": "Use the display as a colored lamp. Modes: 0 plain, 1 love, 2 plants, 3 no mosquito, 4 sleeping.",
     "inputSchema": schema(["color": colorProp, "mode": ["type": "integer", "minimum": 0, "maximum": 4]])],
    ["name": "show_effect", "description": "Show a built-in animated effect, index 0 to 15.",
     "inputSchema": schema(["index": ["type": "integer", "minimum": 0, "maximum": 15]], required: ["index"])],
    ["name": "show_visualizer", "description": "Show a music visualizer, index 0 to 11.",
     "inputSchema": schema(["index": ["type": "integer", "minimum": 0, "maximum": 11]], required: ["index"])],
    ["name": "show_scoreboard", "description": "Show a red versus blue scoreboard.",
     "inputSchema": schema(["red": ["type": "integer", "minimum": 0, "maximum": 999], "blue": ["type": "integer", "minimum": 0, "maximum": 999]], required: ["red", "blue"])],
    ["name": "set_brightness", "description": "Set display brightness, 0 to 100.",
     "inputSchema": schema(["level": ["type": "integer", "minimum": 0, "maximum": 100]], required: ["level"])],
    ["name": "set_volume", "description": "Set speaker volume, 0 to 15.",
     "inputSchema": schema(["level": ["type": "integer", "minimum": 0, "maximum": 15]], required: ["level"])],
    ["name": "turn_off", "description": "Turn the display off (brightness 0).", "inputSchema": schema([:])],
  ]

  private static func call(_ name: String, _ a: [String: Any]) -> (Bool, String) {
    let int = { (k: String) in (a[k] as? NSNumber)?.intValue }
    let str = { (k: String) in a[k] as? String }
    switch name {
    case "get_status": return get("/status", [:])
    case "show_text":
      guard let text = str("text") else { return (false, "text is required") }
      return get("/text", ["text": text, "color": str("color"), "background": str("background"), "speed": (a["speed"] as? NSNumber)?.stringValue, "size": str("size")])
    case "show_pixel_art":
      var body: [String: Any] = ["scenes": [["type": "pixel_art", "rows": a["rows"] ?? NSNull(), "palette": a["palette"] ?? [String: String](), "duration": 1]], "loop": false]
      body["name"] = a["name"]
      body["music"] = a["music"]
      return post("/sequence", body)
    case "show_animation":
      var scene: [String: Any] = ["type": "animation", "frames": a["frames"] ?? NSNull(), "palette": a["palette"] ?? [String: String]()]
      scene["fps"] = a["fps"]
      scene["durations"] = a["durations"]
      var body: [String: Any] = ["scenes": [scene], "loop": (a["loop"] as? Bool) ?? true]
      body["name"] = a["name"]
      body["music"] = a["music"]
      return post("/sequence", body)
    case "show_sequence":
      return post("/sequence", a)
    case "sync_show_to_spotify":
      return get("/spotify", ["show": str("show"), "on": (a["stop"] as? Bool) == true ? "0" : "1"])
    case "show_claude_mascot": return get("/mascot", [:])
    case "play_youtube":
      guard let url = str("url") else { return (false, "url is required") }
      return get("/youtube", ["url": url, "sound": (a["sound"] as? Bool).map { $0 ? "1" : "0" }, "loop": (a["loop"] as? Bool).map { $0 ? "1" : "0" }, "volume": int("volume").map(String.init), "fps": int("fps").map(String.init)])
    case "set_video_volume": return get("/video_volume", ["v": int("level").map(String.init)])
    case "start_talk_mode": return get("/talk", [:])
    case "ask_mascot":
      guard let text = str("question") else { return (false, "question is required") }
      return get("/ask", ["q": text])
    case "show_image":
      guard let path = str("path") else { return (false, "path is required") }
      return get("/image", ["path": (path as NSString).expandingTildeInPath])
    case "show_clock": return get("/clock", ["style": int("style").map(String.init), "color": str("color")])
    case "show_light": return get("/light", ["color": str("color"), "mode": int("mode").map(String.init)])
    case "show_effect": return get("/effects", ["type": int("index").map(String.init)])
    case "show_visualizer": return get("/visualizer", ["type": int("index").map(String.init)])
    case "show_scoreboard": return get("/score", ["red": int("red").map(String.init), "blue": int("blue").map(String.init)])
    case "set_brightness": return get("/brightness", ["v": int("level").map(String.init)])
    case "set_volume": return get("/volume", ["v": int("level").map(String.init)])
    case "turn_off": return get("/off", [:])
    default: return (false, "unknown tool \(name)")
    }
  }

  // MARK: HTTP to the app

  private static func get(_ path: String, _ query: [String: String?]) -> (Bool, String) {
    var comps = URLComponents(string: api + path)!
    comps.queryItems = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }
    return request(URLRequest(url: comps.url!))
  }

  private static func post(_ path: String, _ body: [String: Any]) -> (Bool, String) {
    var req = URLRequest(url: URL(string: api + path)!)
    req.httpMethod = "POST"
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    return request(req)
  }

  private static func request(_ req: URLRequest) -> (Bool, String) {
    if !appRunning() { launchApp() }
    var req = req
    req.timeoutInterval = 60
    let sem = DispatchSemaphore(value: 0)
    var result = (false, "Divoom Control did not respond")
    URLSession.shared.dataTask(with: req) { data, resp, err in
      if let err { result = (false, "Divoom Control is not reachable: \(err.localizedDescription)") }
      if let data, let http = resp as? HTTPURLResponse {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        result = (http.statusCode == 200, text)
      }
      sem.signal()
    }.resume()
    sem.wait()
    return result
  }

  private static func appRunning() -> Bool {
    var req = URLRequest(url: URL(string: api + "/status")!)
    req.timeoutInterval = 1
    let sem = DispatchSemaphore(value: 0)
    var ok = false
    URLSession.shared.dataTask(with: req) { _, resp, _ in ok = resp != nil; sem.signal() }.resume()
    sem.wait()
    return ok
  }

  private static func launchApp() {
    let bundle = Bundle.main.bundleURL
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = bundle.pathExtension == "app" ? ["-g", bundle.path] : ["-g", "-a", "Divoom Control"]
    try? p.run()
    p.waitUntilExit()
    for _ in 0..<40 where !appRunning() { usleep(250_000) }
  }
}
