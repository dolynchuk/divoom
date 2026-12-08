import SwiftUI
import UniformTypeIdentifiers

@main
enum Entry {
  static func main() {
    if CommandLine.arguments.contains("--mcp") { MCPServer.run() }
    DivoomApp.main()
  }
}

/// Lets AppKit reopen the SwiftUI window, which only SwiftUI views can open.
enum WindowOpener {
  static var openMain: (() -> Void)?
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !hasVisibleWindows { WindowOpener.openMain?() }
    return true
  }
}

struct MenuIcon: View {
  @EnvironmentObject var ctl: Controller
  @Environment(\.openWindow) private var openWindow
  var body: some View {
    Image(systemName: ctl.connected ? "square.grid.3x3.fill" : "square.grid.3x3")
      .onAppear { WindowOpener.openMain = { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) } }
  }
}

struct DivoomApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @StateObject private var ctl = Controller.shared

  init() {
    Server.shared.start()
    DispatchQueue.main.async {
      Controller.shared.connect()
      Controller.shared.startTokenCounter()
    }
  }

  var body: some Scene {
    Window("Divoom Control", id: "main") {
      MainView().environmentObject(ctl)
    }
    .defaultSize(width: 1000, height: 700)

    MenuBarExtra {
      MenuView().environmentObject(ctl)
    } label: {
      MenuIcon().environmentObject(ctl)
    }
    .menuBarExtraStyle(.window)
  }
}

// MARK: - Shell

struct MainView: View {
  @EnvironmentObject var ctl: Controller
  @AppStorage("page") private var savedPage: Mode = .clock

  private var page: Binding<Mode?> { Binding(get: { savedPage }, set: { if let m = $0 { savedPage = m } }) }

  var body: some View {
    NavigationSplitView {
      List(selection: page) {
        ForEach(Mode.groups, id: \.title) { group in
          Section(group.title) {
            ForEach(group.modes) { SidebarRow(mode: $0).tag($0) }
          }
        }
      }
      .safeAreaInset(edge: .bottom) { DeviceCard().padding(10) }
      .navigationSplitViewColumnWidth(min: 230, ideal: 240)
    } detail: {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          if !ctl.connected { ConnectBanner() }
          detail(savedPage)
        }
        .padding(28)
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .navigationTitle(savedPage.title)
      .toolbar(removing: .title)
    }
    .frame(minWidth: 900, minHeight: 600)
  }

  @ViewBuilder private func detail(_ mode: Mode) -> some View {
    switch mode {
    case .clock: ClockPage()
    case .light: LightPage()
    case .effects: EffectsPage()
    case .visualizer: VisualizerPage()
    case .draw: DrawPage()
    case .text: TextPage()
    case .video: VideoPage()
    case .score: ScorePage()
    case .gallery: GalleryPage()
    case .shows: ShowsPage()
    case .spotify: SpotifyPage()
    case .tv: TVPage()
    case .talk: TalkPage()
    case .mascot: MascotPage()
    case .claude: ClaudePage()
    }
  }
}

/// Says plainly that the Timebox is not connected, and why nothing shows on it.
struct ConnectBanner: View {
  @EnvironmentObject var ctl: Controller
  var body: some View {
    HStack(spacing: 12) {
      if busy {
        ProgressView().controlSize(.small).frame(width: 24)
      } else {
        Image(systemName: "antenna.radiowaves.left.and.right.slash").font(.title3).foregroundStyle(.orange)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(busy ? "Connecting to the Timebox…" : "Timebox not connected").font(.callout.weight(.semibold))
        Text(busy ? "Changes show on the display once it connects." : "\(ctl.status). Turn the Timebox on and pair it in the Mac's Bluetooth settings.")
          .font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      if !busy { Button("Connect") { ctl.connect() } }
    }
    .padding(12)
    .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.1)))
    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.35)))
  }

  private var busy: Bool { ctl.status.hasSuffix("…") }
}

struct SidebarRow: View {
  @EnvironmentObject var ctl: Controller
  let mode: Mode
  var body: some View {
    HStack {
      Label(mode.title, systemImage: mode.icon)
      Spacer()
      if ctl.current == mode {
        Circle().fill(Color.green).frame(width: 7, height: 7).help("On display now")
      }
    }
  }
}

struct DeviceCard: View {
  @EnvironmentObject var ctl: Controller
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: "hifispeaker.fill").foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 1) {
          Text("Timebox Evo").font(.callout.weight(.semibold))
          HStack(spacing: 5) {
            Circle().fill(ctl.connected ? Color.green : Color.orange).frame(width: 6, height: 6)
            Text(ctl.status).font(.caption).foregroundStyle(.secondary)
          }
        }
        Spacer()
        if ctl.connected {
          Button { ctl.turnOff() } label: { Image(systemName: "power") }
            .buttonStyle(.borderless).help("Turn the display off")
        } else {
          Button("Connect") { ctl.connect() }.controlSize(.small)
        }
      }
      LevelSlider(icon: "sun.max.fill", value: $ctl.brightness, range: 0...100, step: 5) { ctl.setBrightness($0) }
      LevelSlider(icon: "speaker.wave.2.fill", value: $ctl.volume, range: 0...15, step: 1) { ctl.setVolume($0) }
    }
    .padding(12)
    .background(RoundedRectangle(cornerRadius: 12).fill(.background.secondary))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.separator.opacity(0.6)))
  }
}

struct LevelSlider: View {
  let icon: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  let step: Double
  let onSet: (Int) -> Void
  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: icon).font(.caption).foregroundStyle(.secondary).frame(width: 16)
      Slider(value: $value, in: range, step: step) { editing in
        if !editing { onSet(Int(value)) }
      }
      .controlSize(.small)
      Text("\(Int(value))").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
    }
  }
}

// MARK: - Building blocks

struct PageHeader: View {
  @EnvironmentObject var ctl: Controller
  let mode: Mode
  /// Hides the "Show on Timebox" button on pages whose own main button starts them.
  var showButton = true
  var body: some View {
    HStack(alignment: .center) {
      VStack(alignment: .leading, spacing: 4) {
        Text(mode.title).font(.largeTitle.weight(.bold))
        Text(mode.subtitle).foregroundStyle(.secondary)
      }
      Spacer()
      if ctl.current == mode {
        Label("On display", systemImage: "dot.radiowaves.left.and.right")
          .font(.callout.weight(.medium))
          .foregroundStyle(.green)
          .padding(.horizontal, 12).padding(.vertical, 6)
          .background(Capsule().fill(Color.green.opacity(0.12)))
      } else if showButton {
        Button { ctl.apply(mode) } label: { Label("Show on Timebox", systemImage: "play.fill") }
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
      }
    }
    .padding(.bottom, 8)
  }
}

struct Section_<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content
  init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.headline)
      content
    }
  }
}

struct Tile<Label: View>: View {
  let selected: Bool
  var tint: Color = .accentColor
  let action: () -> Void
  @ViewBuilder let label: Label
  var body: some View {
    Button(action: action) {
      label
        .frame(maxWidth: .infinity, minHeight: 78)
        .background(RoundedRectangle(cornerRadius: 12).fill(selected ? tint.opacity(0.16) : Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? tint : Color.clear, lineWidth: 2))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }
    .buttonStyle(.plain)
  }
}

struct IconTile: View {
  let icon: String
  let title: String
  let selected: Bool
  let action: () -> Void
  var body: some View {
    Tile(selected: selected, action: action) {
      VStack(spacing: 8) {
        Image(systemName: icon).font(.title2)
        Text(title).font(.callout)
      }
    }
  }
}

struct SwatchPicker: View {
  @Binding var color: RGB
  var onChange: () -> Void = {}
  static let presets: [RGB] = ["ffffff", "ff3b30", "ff9500", "ffcc00", "34c759", "00c7be", "32ade6", "007aff", "5856d6", "af52de", "ff2d55", "d97757"].compactMap(RGB.init(hex:))

  var body: some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 26, maximum: 26), spacing: 10)], alignment: .leading, spacing: 10) {
      ForEach(Self.presets, id: \.self) { c in
        Circle()
          .fill(Color(nsColor: c.nsColor))
          .frame(width: 26, height: 26)
          .overlay(Circle().stroke(Color.primary.opacity(0.15)))
          .overlay(Circle().stroke(Color.accentColor, lineWidth: 2).padding(-4).opacity(color == c ? 1 : 0))
          .onTapGesture { color = c; onChange() }
      }
      ColorPicker("", selection: Binding(get: { Color(nsColor: color.nsColor) }, set: { color = RGB(NSColor($0)); onChange() }), supportsOpacity: false)
        .labelsHidden()
        .help("Custom color")
    }
    .frame(maxWidth: 480, alignment: .leading)
    .padding(.leading, 4)
  }
}

/// Renders 16 × 16 pixels as round LEDs on a dark panel.
struct LEDView: View {
  let pixels: [RGB]
  var body: some View {
    Canvas { gc, size in
      let cell = size.width / 16
      for i in 0..<min(256, pixels.count) {
        let p = pixels[i]
        let lit = Int(p.r) + Int(p.g) + Int(p.b) > 24
        let rect = CGRect(x: CGFloat(i % 16) * cell, y: CGFloat(i / 16) * cell, width: cell, height: cell).insetBy(dx: cell * 0.08, dy: cell * 0.08)
        gc.fill(Path(roundedRect: rect, cornerRadius: cell * 0.25), with: .color(lit ? Color(nsColor: p.nsColor) : Color.white.opacity(0.06)))
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .padding(8)
    .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.07)))
  }
}

// MARK: - Pages

struct ClockPage: View {
  @EnvironmentObject var ctl: Controller
  private let styles: [(String, String)] = [("Full screen", "textformat.123"), ("Rainbow", "rainbow"), ("Boxed", "rectangle.inset.filled"),
                                           ("Analog square", "square.grid.3x3"), ("Negative", "circle.lefthalf.filled"), ("Analog round", "clock")]
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .clock)
      Section_("Style") {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
          ForEach(styles.indices, id: \.self) { i in
            IconTile(icon: styles[i].1, title: styles[i].0, selected: ctl.clockStyle == i) { ctl.clockStyle = i; ctl.showClock() }
          }
        }
      }
      Section_("Color") { SwatchPicker(color: $ctl.clockColor) { ctl.showClock() } }
      Section_("Show") {
        HStack(spacing: 8) {
          chip("24-hour", "24.circle", $ctl.clock24h)
          chip("Weather", "cloud.sun", $ctl.clockWeather)
          chip("Temperature", "thermometer.medium", $ctl.clockTemp)
          chip("Calendar", "calendar", $ctl.clockCalendar)
        }
      }
      Button { ctl.send(Evo.dateTime()) } label: { Label("Sync time from this Mac", systemImage: "arrow.triangle.2.circlepath") }
        .buttonStyle(.link)
    }
  }

  private func chip(_ title: String, _ icon: String, _ binding: Binding<Bool>) -> some View {
    Toggle(isOn: Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = $0; ctl.showClock() })) {
      Label(title, systemImage: icon)
    }
    .toggleStyle(.button)
    .controlSize(.large)
  }
}

struct LightPage: View {
  @EnvironmentObject var ctl: Controller
  private let modes: [(String, String)] = [("Plain", "lightbulb.fill"), ("Love", "heart.fill"), ("Plants", "leaf.fill"), ("No mosquito", "ant.fill"), ("Sleep", "moon.zzz.fill")]
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .light)
      HStack(alignment: .center, spacing: 28) {
        Circle()
          .fill(Color(nsColor: ctl.lightColor.nsColor))
          .frame(width: 96, height: 96)
          .shadow(color: Color(nsColor: ctl.lightColor.nsColor).opacity(0.7), radius: 30)
        VStack(alignment: .leading, spacing: 10) {
          Text("Color").font(.headline)
          SwatchPicker(color: $ctl.lightColor) { ctl.showLight() }
        }
      }
      .padding(.vertical, 8)
      Section_("Mode") {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
          ForEach(modes.indices, id: \.self) { i in
            IconTile(icon: modes[i].1, title: modes[i].0, selected: ctl.lightMode == i) { ctl.lightMode = i; ctl.showLight() }
          }
        }
      }
    }
  }
}

struct EffectsPage: View {
  @EnvironmentObject var ctl: Controller
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .effects)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
        ForEach(0..<16, id: \.self) { i in
          let selected = ctl.current == .effects && ctl.effect == i
          Button { ctl.showEffect(i) } label: {
            ZStack(alignment: .bottomLeading) {
              LinearGradient(colors: [Color(hue: Double(i) / 16, saturation: 0.75, brightness: 0.95), Color(hue: Double(i + 4) / 16, saturation: 0.8, brightness: 0.6)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
              Text("Effect \(i + 1)").font(.callout.weight(.semibold)).foregroundStyle(.white).padding(10)
            }
            .frame(height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary, lineWidth: selected ? 3 : 0))
          }
          .buttonStyle(.plain)
        }
      }
    }
  }
}

struct VisualizerPage: View {
  @EnvironmentObject var ctl: Controller
  private let icons = ["waveform", "chart.bar.fill", "waveform.path", "dot.radiowaves.left.and.right", "music.note", "circle.hexagongrid.fill",
                       "chart.bar.xaxis", "waveform.circle", "light.beacon.max", "sparkles", "music.quarternote.3", "speaker.wave.3.fill"]
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .visualizer)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
        ForEach(0..<12, id: \.self) { i in
          IconTile(icon: icons[i], title: "Visualizer \(i + 1)", selected: ctl.current == .visualizer && ctl.visualizer == i) { ctl.showVisualizer(i) }
        }
      }
    }
  }
}

struct DrawPage: View {
  @EnvironmentObject var ctl: Controller
  @State private var pen = RGB(255, 59, 48)
  @State private var erase = false
  @State private var pushPending = false

  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .draw)
      HStack(alignment: .top, spacing: 24) {
        GeometryReader { geo in
          LEDView(pixels: ctl.canvas)
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in paint(at: g.location, size: geo.size.width) })
        }
        .frame(width: 340, height: 340)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
          _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async { _ = ctl.showImage(url: url) }
          }
          return true
        }

        VStack(alignment: .leading, spacing: 16) {
          Picker("", selection: $erase) {
            Label("Pen", systemImage: "pencil.tip").tag(false)
            Label("Eraser", systemImage: "eraser").tag(true)
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 8), count: 6), spacing: 8) {
            ForEach(SwatchPicker.presets, id: \.self) { c in
              RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: c.nsColor))
                .frame(width: 28, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: 2).padding(-3).opacity(pen == c && !erase ? 1 : 0))
                .onTapGesture { pen = c; erase = false }
            }
          }
          ColorPicker("Custom color", selection: Binding(get: { Color(nsColor: pen.nsColor) }, set: { pen = RGB(NSColor($0)); erase = false }), supportsOpacity: false)
          Divider()
          Button { fill(pen) } label: { Label("Fill with color", systemImage: "drop.fill") }
          Button { fill(.black) } label: { Label("Clear", systemImage: "trash") }
          Button { openImage() } label: { Label("Open image or GIF…", systemImage: "photo") }
          Text("You can also drop a file on the grid.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(width: 230)
      }
    }
  }

  private func paint(at p: CGPoint, size: CGFloat) {
    let inner = size - 16
    let x = Int((p.x - 8) / inner * 16), y = Int((p.y - 8) / inner * 16)
    guard (0..<16).contains(x), (0..<16).contains(y) else { return }
    let color = erase ? RGB.black : pen
    if ctl.canvas[y * 16 + x] == color, ctl.current == .draw { return }
    ctl.canvas[y * 16 + x] = color
    if pushPending { return }
    pushPending = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { pushPending = false; ctl.showCanvas() }
  }

  private func fill(_ c: RGB) { ctl.canvas = .init(repeating: c, count: 256); ctl.showCanvas() }

  private func openImage() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    _ = ctl.showImage(url: url)
  }
}

struct TextPage: View {
  @EnvironmentObject var ctl: Controller
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .text)
      Section_("Message") {
        TextField("Type a message", text: $ctl.text)
          .textFieldStyle(.roundedBorder)
          .font(.title3)
          .onSubmit { ctl.showText() }
      }
      Section_("Size") {
        Picker("", selection: $ctl.textLarge) {
          Text("Normal").tag(false)
          Text("Large capitals").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 360)
      }
      Section_("Text color") {
        HStack(spacing: 14) {
          SwatchPicker(color: $ctl.textColor) { ctl.textRainbow = false }
          Toggle(isOn: $ctl.textRainbow) { Label("Rainbow", systemImage: "rainbow") }.toggleStyle(.button)
        }
      }
      Section_("Background") { SwatchPicker(color: $ctl.textBackground) }
      Section_("Speed") {
        HStack {
          Image(systemName: "tortoise").foregroundStyle(.secondary)
          Slider(value: $ctl.textSpeed, in: 8...50, step: 1).frame(maxWidth: 320)
          Image(systemName: "hare").foregroundStyle(.secondary)
        }
      }
      Button { ctl.showText() } label: { Label("Scroll message", systemImage: "text.alignleft") }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
    }
  }
}

struct VideoPage: View {
  @EnvironmentObject var ctl: Controller
  @State private var busy = false
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .video)
      HStack(alignment: .top, spacing: 24) {
        LEDView(pixels: ctl.current == .video ? ctl.canvas : [RGB](repeating: .black, count: 256)).frame(width: 220, height: 220)
        VStack(alignment: .leading, spacing: 14) {
          TextField("https://www.youtube.com/watch?v=…", text: $ctl.videoURL)
            .textFieldStyle(.roundedBorder)
            .onSubmit { play() }
          HStack(spacing: 10) {
            Toggle(isOn: $ctl.videoSound) { Label("Sound", systemImage: "speaker.wave.2") }.toggleStyle(.button)
            Toggle(isOn: $ctl.videoLoop) { Label("Loop", systemImage: "repeat") }.toggleStyle(.button)
          }
          if ctl.videoSound {
            HStack(spacing: 8) {
              Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.secondary)
              Slider(value: $ctl.videoVolume, in: 0...1).frame(maxWidth: 220)
              Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.secondary)
              Text("\(Int(ctl.videoVolume * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
          }
          HStack(spacing: 10) {
            Button { play() } label: { Label("Play", systemImage: "play.fill") }
              .buttonStyle(.borderedProminent).controlSize(.large).disabled(busy || ctl.videoURL.isEmpty)
            if ctl.current == .video {
              Button { ctl.showClock() } label: { Label("Stop", systemImage: "stop.fill") }.controlSize(.large)
            }
          }
          if !ctl.videoStatus.isEmpty {
            Text(ctl.videoStatus).font(.callout).foregroundStyle(.secondary).lineLimit(2)
          }
          Text("Sound plays on the Mac's current audio output. Pick the Timebox in Sound settings to hear it from the speaker.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  private func play() {
    busy = true
    ctl.playYouTube(ctl.videoURL) { _, _ in busy = false }
  }
}

struct ScorePage: View {
  @EnvironmentObject var ctl: Controller
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .score)
      HStack(spacing: 16) {
        team("Red", .red, $ctl.red)
        team("Blue", .blue, $ctl.blue)
      }
      Button("Reset scores") { ctl.red = 0; ctl.blue = 0; ctl.showScore() }
    }
  }

  private func team(_ name: String, _ color: Color, _ score: Binding<Int>) -> some View {
    VStack(spacing: 14) {
      Text(name).font(.headline).foregroundStyle(color)
      Text("\(score.wrappedValue)").font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
      HStack(spacing: 12) {
        Button { score.wrappedValue = max(0, score.wrappedValue - 1); ctl.showScore() } label: { Image(systemName: "minus").frame(width: 40, height: 28) }
        Button { score.wrappedValue = min(999, score.wrappedValue + 1); ctl.showScore() } label: { Image(systemName: "plus").frame(width: 40, height: 28) }
          .buttonStyle(.borderedProminent).tint(color)
      }
      .controlSize(.large)
    }
    .frame(maxWidth: .infinity)
    .padding(24)
    .background(RoundedRectangle(cornerRadius: 16).fill(color.opacity(0.08)))
  }
}

struct GalleryPage: View {
  @EnvironmentObject var ctl: Controller
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .gallery)
      HStack(spacing: 12) {
        IconTile(icon: "cloud", title: "Cloud gallery", selected: false) { ctl.showGallery() }
        IconTile(icon: "film.stack", title: "My animations", selected: false) { ctl.showCustomAnimations() }
      }
      Text("These play what is stored on the Timebox. Add animations to it with the Divoom phone app.")
        .font(.callout).foregroundStyle(.secondary)
    }
  }
}

struct TalkPage: View {
  @EnvironmentObject var ctl: Controller
  private let languages = [("en-US", "English (US)"), ("en-GB", "English (UK)"), ("uk-UA", "Ukrainian"), ("de-DE", "German"), ("fr-FR", "French"), ("es-ES", "Spanish")]

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      PageHeader(mode: .talk)
      HStack(alignment: .top, spacing: 16) {
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 10) {
            Image(systemName: stateIcon).font(.title2).foregroundStyle(stateColor).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
              Text(stateTitle).font(.headline)
              if ctl.talkState != .off {
                Text(ctl.talkNote.isEmpty ? "Microphone: \(ctl.talkDevice.isEmpty ? "starting…" : ctl.talkDevice)" : ctl.talkNote)
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
            Spacer()
            if ctl.talkState == .off {
              Button { ctl.startTalk() } label: { Label("Start listening", systemImage: "mic.fill") }.buttonStyle(.borderedProminent)
            } else {
              Button { ctl.toggleListening() } label: {
                Label(ctl.talkState == .muted ? "Unmute" : "Mute", systemImage: ctl.talkState == .muted ? "mic.fill" : "mic.slash")
              }
              .help("The play/pause button on the speaker, headphones or keyboard does the same")
              Button { ctl.showClock() } label: { Label("Stop", systemImage: "stop.fill") }
            }
          }
          if ctl.talkState != .off {
            GeometryReader { geo in
              Capsule().fill(Color.primary.opacity(0.08))
                .overlay(alignment: .leading) {
                  Capsule().fill(Color.accentColor).frame(width: geo.size.width * CGFloat(min(1, sqrt(Double(ctl.talkLevel)) * 4)))
                }
            }
            .frame(height: 6)
          }
          if !ctl.talkHeard.isEmpty {
            Label(ctl.talkHeard, systemImage: "person.wave.2").font(.callout)
          }
          if !ctl.talkReply.isEmpty {
            Label(ctl.talkReply, systemImage: "asterisk").font(.callout).foregroundStyle(Color(nsColor: MascotArt.body.nsColor))
          }
          if !ctl.talkError.isEmpty {
            Label(ctl.talkError, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.background.secondary))
      }

      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("Microphone")
          Picker("", selection: $ctl.talkMic) {
            ForEach(Listener.Mic.allCases) { Text($0.title).tag($0.rawValue) }
          }
          .labelsHidden()
          .frame(width: 260)
        }
        if ctl.talkMic == Listener.Mic.timebox.rawValue {
          Text("The Timebox microphone switches the speaker to low-quality hands-free audio, which lowers recognition accuracy and Clawd's voice quality.")
            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        Toggle("Only answer when I say \u{201C}Claude\u{201D} (follow-ups within 30 seconds don't need it)", isOn: $ctl.talkWakeWord).toggleStyle(.switch)
        Toggle("Speak answers aloud", isOn: $ctl.talkSpeak).toggleStyle(.switch)
        if ctl.talkSpeak {
          HStack(spacing: 12) {
            Text("Voice")
            Picker("", selection: $ctl.talkVoice) {
              ForEach(Voice.choices(), id: \.id) { Text($0.label).tag($0.id) }
            }
            .labelsHidden()
            .frame(width: 260)
            Text("Pitch").padding(.leading, 8)
            Slider(value: $ctl.talkPitch, in: 0.8...1.6).frame(width: 120)
            Button { ctl.previewVoice() } label: { Label("Hear it", systemImage: "play.circle") }
          }
          if !Voice.choices().contains(where: { $0.label.contains("Premium") || $0.label.contains("Enhanced") }) {
            Text("For a natural voice, download a Premium voice such as Zoe or Ava: System Settings > Accessibility > Spoken Content > System voice > Manage Voices.")
              .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
          }
        }
        HStack {
          Text("Language")
          Picker("", selection: $ctl.talkLocale) {
            ForEach(languages, id: \.0) { Text($0.1).tag($0.0) }
          }
          .labelsHidden()
          .frame(width: 200)
        }
        Text("Speech is turned into text on this Mac and never leaves it. Only the text goes to Claude, which answers as Clawd with a mood and a short reply. The microphone closes while Clawd answers, so the voice plays at full quality. Try: \u{201C}Claude, tell me a joke.\u{201D}")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }

      Section_("States") {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
          ForEach(Self.statePreviews, id: \.0) { title, detail, clip in
            VStack(alignment: .leading, spacing: 6) {
              ClipPreview(clip: clip)
              Text(title).font(.headline)
              Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
          }
        }
      }

      Section_("Emotions") {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
          ForEach(MascotArt.Emotion.allCases) { emotion in
            VStack(alignment: .leading, spacing: 6) {
              ClipPreview(clip: Self.emotionPreviews[emotion])
              Text(emotion.title).font(.headline)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10).fill(ctl.talkEmotion == emotion && ctl.talkState == .answering ? Color.accentColor.opacity(0.15) : Color.clear))
          }
        }
      }

      if !ctl.talkLog.isEmpty {
        Section_("Conversation") {
          ForEach(Array(ctl.talkLog.enumerated().reversed()), id: \.offset) { _, entry in
            VStack(alignment: .leading, spacing: 3) {
              Text(entry.question).font(.callout)
              Text(entry.answer).font(.callout).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
          }
        }
      }
    }
  }

  static let statePreviews: [(String, String, Clip)] = [
    ("Listening", "Relaxed and glancing around, red dot blinking while the mic records.", MascotArt.listening()),
    ("Hearing", "Leans in while you talk.", MascotArt.hearing()),
    ("Thinking", "Hand on chin, dots filling in.", MascotArt.thinking()),
    ("Searching", "Magnifier and what it checks: GitHub, web or files.", MascotArt.joined([MascotArt.searching(.github), MascotArt.searching(.web), MascotArt.searching(.files)])),
    ("Speaking", "Talks with its whole body; text only for punchlines.", MascotArt.speaking(.happy)),
  ]

  static let emotionPreviews: [MascotArt.Emotion: Clip] = Dictionary(uniqueKeysWithValues: MascotArt.Emotion.allCases.map { e in
    (e, MascotArt.joined([MascotArt.react(e), MascotArt.speaking(e), MascotArt.settle(e)]))
  })

  private var stateTitle: String {
    switch ctl.talkState {
    case .off: "Not listening"
    case .muted: "Microphone off. Press play/pause to listen"
    case .listening: ctl.talkWakeWord ? "Listening for \u{201C}Claude\u{201D}" : "Listening"
    case .hearing: "Hearing you…"
    case .thinking: "Thinking…"
    case .searching: "Looking it up…"
    case .answering: "Answering"
    }
  }

  private var stateIcon: String {
    switch ctl.talkState {
    case .off: "mic.slash"
    case .muted: "mic.slash.fill"
    case .listening: "mic"
    case .hearing: "waveform"
    case .thinking: "ellipsis.bubble"
    case .searching: "magnifyingglass"
    case .answering: "text.bubble"
    }
  }

  private var stateColor: Color {
    switch ctl.talkState {
    case .off: .secondary
    case .muted: .red
    case .listening: .accentColor
    case .hearing: .green
    case .thinking: .orange
    case .searching: .cyan
    case .answering: Color(nsColor: MascotArt.body.nsColor)
    }
  }
}

struct ShowsPage: View {
  @EnvironmentObject var ctl: Controller
  @State private var confirmDelete: SavedShow?

  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .shows)
      HStack(spacing: 10) {
        Image(systemName: "speaker.wave.2").foregroundStyle(.secondary)
        Text("Music volume")
        Slider(value: $ctl.musicVolume, in: 0...1).frame(maxWidth: 220)
        Text("\(Int(ctl.musicVolume * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        Spacer()
        Button { NSWorkspace.shared.open(ShowLibrary.folder) } label: { Label("Show in Finder", systemImage: "folder") }
        Button { ctl.reloadShows() } label: { Image(systemName: "arrow.clockwise") }.help("Reload the library")
      }
      HStack(spacing: 10) {
        Image(systemName: "metronome").foregroundStyle(.secondary)
        Text("Picture sync")
        Slider(value: $ctl.syncOffsetMs, in: -300...300, step: 10).frame(maxWidth: 220)
        Text("\(ctl.syncOffsetMs > 0 ? "+" : "")\(Int(ctl.syncOffsetMs)) ms").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        Button("Reset") { ctl.syncOffsetMs = 0 }.controlSize(.small)
      }
      .help("Move right if the pictures move before you hear the beat, left if they move after it.")
      Text("Music plays on the Mac's current sound output. Pick the Timebox in Sound settings to hear it from the device. Speaker delay is measured and corrected automatically; use Picture sync to fine-tune.")
        .font(.caption).foregroundStyle(.secondary)
      if ctl.shows.isEmpty {
        Text("Nothing saved yet. Shows that Claude sends to the display appear here.")
          .foregroundStyle(.secondary)
      }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
        ForEach(ctl.shows) { show in ShowCard(show: show, confirmDelete: $confirmDelete) }
      }
    }
    .onAppear { ctl.reloadShows() }
    .confirmationDialog("Delete \(confirmDelete?.name ?? "this show")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
      Button("Delete", role: .destructive) { if let s = confirmDelete { ctl.deleteShow(s) }; confirmDelete = nil }
    } message: {
      Text("The show and its music are removed from the library.")
    }
  }
}

struct TVPage: View {
  @EnvironmentObject var ctl: Controller
  private let ideas = ["Lighthouse in a winter storm", "Grandma's kitchen on a Sunday", "Koi pond in autumn", "Night train through the mountains", "Fox family in a meadow"]

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      PageHeader(mode: .tv, showButton: false)
      Section_("What should the channel show?") {
        HStack {
          TextField("A place, a story or a mood", text: $ctl.tvTopic)
            .textFieldStyle(.roundedBorder)
            .font(.title3)
            .onSubmit { ctl.startTV() }
          if ctl.tvOn {
            Button { ctl.startTV() } label: { Label("Restart", systemImage: "arrow.clockwise") }.disabled(topicEmpty)
            Button { ctl.stopTV() } label: { Label("Stop", systemImage: "stop.fill") }
          } else {
            Button { ctl.startTV() } label: { Label("Start channel", systemImage: "play.fill") }
              .buttonStyle(.borderedProminent).disabled(topicEmpty)
          }
        }
        .controlSize(.large)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
          ForEach(ideas, id: \.self) { idea in
            Button(idea) { ctl.tvTopic = idea; ctl.startTV() }
              .buttonStyle(.bordered).controlSize(.small)
              .help("Start a channel about this")
          }
        }
        Text("Scenes use the real colors of what you describe. Ask for a style by name, such as neon, synthwave or abstract, to get it.")
          .font(.caption).foregroundStyle(.secondary)
      }
      if ctl.tvOn {
        HStack(alignment: .top, spacing: 18) {
          ClipPreview(clip: ctl.tvClip).frame(width: 160, height: 160)
          VStack(alignment: .leading, spacing: 6) {
            if ctl.tvNow >= 0, ctl.tvNow < ctl.tvScenes.count {
              Text(ctl.tvScenes[ctl.tvNow].caption).font(.headline)
              Text("Scene \(ctl.tvNow + 1) of \(ctl.tvScenes.count)").foregroundStyle(.secondary)
            }
            Text(progress).font(.callout).foregroundStyle(.secondary)
            if !ctl.tvStatus.isEmpty { Text(ctl.tvStatus).font(.callout).foregroundStyle(.secondary) }
          }
        }
      }
      Section_("Settings") {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
          GridRow {
            Text("Model").foregroundStyle(.secondary)
            Picker("", selection: $ctl.tvModel) {
              ForEach(TVWriter.models, id: \.id) { Text($0.name).tag($0.id) }
            }
            .labelsHidden().frame(maxWidth: 220)
            .help("Applies to the next batch of scenes. Bigger models draw better and cost more.")
          }
          GridRow {
            Text("New scenes").foregroundStyle(.secondary)
            Stepper("\(ctl.tvMaxScenes), then replay", value: $ctl.tvMaxScenes, in: 4...200, step: 4)
          }
        }
        Text("Claude writes each scene as a few lines of layers and camera moves, and this Mac draws the frames. After the set number of new scenes, the channel replays them and uses no more tokens. Scenes are saved in Saved shows.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var topicEmpty: Bool { ctl.tvTopic.trimmingCharacters(in: .whitespaces).isEmpty }

  private var progress: String {
    var parts: [String] = []
    if ctl.tvWriting { parts.append("Writing more scenes…") } else if ctl.tvScenes.count >= ctl.tvMaxScenes { parts.append("All scenes written; replaying") }
    if ctl.tvTokens > 0 { parts.append("\(ctl.tvTokens) output tokens") }
    if ctl.tvCost > 0 { parts.append(String(format: "$%.4f", ctl.tvCost)) }
    return parts.joined(separator: " · ")
  }
}

struct SpotifyPage: View {
  @EnvironmentObject var ctl: Controller
  @State private var link = ""
  private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageHeader(mode: .spotify)
      HStack(spacing: 14) {
        Image(systemName: "music.note").font(.title).foregroundStyle(.green).frame(width: 44, height: 44)
          .background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        VStack(alignment: .leading, spacing: 2) {
          Text(nowPlayingTitle).font(.headline)
          Text(ctl.spotify.artist).foregroundStyle(.secondary)
        }
        Spacer()
        Button { SpotifyApp.previous(); ctl.refreshSpotify() } label: { Image(systemName: "backward.fill") }
        Button { SpotifyApp.playPause(); ctl.refreshSpotify() } label: { Image(systemName: ctl.spotify.playing ? "pause.fill" : "play.fill") }
        Button { SpotifyApp.next(); ctl.refreshSpotify() } label: { Image(systemName: "forward.fill") }
      }
      HStack {
        TextField("Paste a Spotify link to play it", text: $link).textFieldStyle(.roundedBorder).frame(maxWidth: 380)
          .onSubmit(playLink)
        Button("Play", action: playLink).disabled(link.isEmpty)
      }
      Divider()
      HStack(spacing: 10) {
        Text("Show")
        Picker("", selection: $ctl.spotifyShowName) {
          ForEach(ctl.shows) { show in Text(show.name).tag(show.name) }
        }
        .labelsHidden().frame(maxWidth: 260)
        if isRunning {
          Button { ctl.stopSpotifyShow() } label: { Label("Stop", systemImage: "stop.fill") }
        } else {
          Button { ctl.startSpotifyShow() } label: { Label("Dance to Spotify", systemImage: "play.fill") }
            .buttonStyle(.borderedProminent).disabled(ctl.shows.isEmpty)
        }
      }
      if isRunning {
        Text(statusLine).font(.callout).foregroundStyle(.secondary)
      } else if !ctl.spotifyStatus.isEmpty {
        Text(ctl.spotifyStatus).font(.callout).foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        Image(systemName: "metronome").foregroundStyle(.secondary)
        Text("Picture sync")
        Slider(value: $ctl.syncOffsetMs, in: -300...300, step: 10).frame(maxWidth: 220)
        Text("\(ctl.syncOffsetMs > 0 ? "+" : "")\(Int(ctl.syncOffsetMs)) ms").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        Button("Reset") { ctl.syncOffsetMs = 0 }.controlSize(.small)
      }
      .help("Move right if the pictures move before you hear the beat, left if they move after it.")
      Text("The app listens to the Spotify app's sound on this Mac to find beats, drops and changes in the music. The sound is analysed as it plays and never recorded or saved. macOS asks once for permission to capture system audio and to control Spotify.")
        .font(.caption).foregroundStyle(.secondary)
    }
    .onAppear {
      ctl.reloadShows()
      if ctl.spotifyShowName.isEmpty, let first = ctl.shows.first { ctl.spotifyShowName = first.name }
      ctl.refreshSpotify()
    }
    .onReceive(poll) { _ in if !isRunning { ctl.refreshSpotify() } }
  }

  private var isRunning: Bool { ctl.current == .spotify && ctl.reacting }
  private var nowPlayingTitle: String {
    if !ctl.spotify.running { return "Spotify is not open" }
    return ctl.spotify.track.isEmpty ? "Nothing playing" : ctl.spotify.track
  }
  private var statusLine: String {
    var parts = [ctl.spotifyStatus]
    if ctl.liveBPM > 0 { parts.append("\(Int(ctl.liveBPM.rounded())) BPM") }
    parts.append("\(ctl.beatsSeen) beats, \(ctl.dropsSeen) drops")
    return parts.joined(separator: " · ")
  }
  private func playLink() {
    _ = SpotifyApp.play(link)
    link = ""
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ctl.refreshSpotify() }
  }
}

struct ShowCard: View {
  @EnvironmentObject var ctl: Controller
  let show: SavedShow
  @Binding var confirmDelete: SavedShow?
  @State private var name = ""

  private var playing: Bool { ctl.current == .shows && ctl.playingShow == show.id }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ClipPreview(clip: show.clip)
        .onTapGesture { ctl.playShow(show) }
      TextField("Name", text: $name)
        .textFieldStyle(.plain).font(.headline)
        .onSubmit { ctl.renameShow(show, to: name) }
      Text(show.created.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
      HStack(spacing: 4) {
        Image(systemName: show.music == nil ? "speaker.slash" : (show.react ? "waveform" : "music.note")).foregroundStyle(.secondary)
          .help(show.react ? "Reacts to its music" : "Music plays without reacting")
        Text(show.music?.lastPathComponent.replacingOccurrences(of: "\(show.id)-", with: "") ?? "No music")
          .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
      }
      HStack {
        Button { ctl.playShow(show) } label: { Label(playing ? "Playing" : "Play", systemImage: playing ? "dot.radiowaves.left.and.right" : "play.fill") }
          .buttonStyle(.borderedProminent).tint(playing ? .green : .accentColor).controlSize(.small)
        Menu {
          Button("Choose music…") { pickMusic() }
          if show.music != nil { Button("Remove music") { ctl.setShowMusic(show, nil) } }
          Divider()
          Toggle("React to music", isOn: Binding(get: { show.react }, set: { ctl.setShowReact(show, $0) }))
          Picker("Scene order", selection: Binding(get: { show.json["director"] as? String ?? "match" }, set: { ctl.setShowDirector(show, $0) })) {
            Text("Match the music").tag("match")
            Text("Random").tag("random")
            Text("In order").tag("sequence")
          }
        } label: { Image(systemName: "music.note") }
          .menuStyle(.borderlessButton).fixedSize().help("Set the music for this show")
        Spacer()
        Button { confirmDelete = show } label: { Image(systemName: "trash") }
          .buttonStyle(.borderless).help("Delete")
      }
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 12).fill(playing ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04)))
    .onAppear { name = show.name }
    .onChange(of: show.name) { _, new in name = new }
  }

  private func pickMusic() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.audio]
    panel.message = "Choose music for \(show.name)"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    ctl.setShowMusic(show, url)
  }
}

struct MascotPage: View {
  @EnvironmentObject var ctl: Controller
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .mascot)
      HStack(alignment: .top, spacing: 28) {
        ClipPreview(clip: ctl.mascotClip).frame(width: 260, height: 260)
        VStack(alignment: .leading, spacing: 12) {
          Text("The show").font(.headline)
          ForEach(["Walks in and waves hello", "Types on a laptop and thinks", "Gets an idea and jumps", "Drinks coffee and dances",
                   "Sends hearts", "Dozes off and wakes up", "Celebrates", "Calls in other agents", "A crowd of Claudes runs past",
                   "Counts up today's tokens", "Waves goodbye and walks off"], id: \.self) { line in
            Label(line, systemImage: "sparkle").font(.callout)
          }
          Text("It loops until you show something else. Claude Code status does not interrupt it.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
        }
      }
    }
  }
}

/// Plays a clip in the window using its own frame timing.
struct ClipPreview: View {
  let clip: Clip?
  var body: some View {
    TimelineView(.animation(minimumInterval: 0.03)) { ctx in
      LEDView(pixels: frame(at: ctx.date))
    }
  }

  private func frame(at date: Date) -> [RGB] {
    guard let clip, !clip.frames.isEmpty else { return [RGB](repeating: .black, count: 256) }
    let total = clip.delays.reduce(0, +)
    var t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: total)
    for (i, d) in clip.delays.enumerated() {
      if t < d { return clip.frames[i] }
      t -= d
    }
    return clip.frames[clip.frames.count - 1]
  }
}

struct ClaudePage: View {
  @EnvironmentObject var ctl: Controller
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      PageHeader(mode: .claude)
      VStack(alignment: .leading, spacing: 14) {
        Toggle("Show Claude Code status on the display", isOn: $ctl.claudeEnabled).toggleStyle(.switch)
        HStack {
          Text("Style")
          Picker("", selection: $ctl.claudeMascotStyle) {
            Text("Mascot").tag(true)
            Text("Claude mark").tag(false)
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .frame(width: 240)
        }
        Toggle("Show today's tokens in the corner", isOn: $ctl.showTokens).toggleStyle(.switch).disabled(!ctl.claudeMascotStyle)
        Toggle("Go back to the clock when Claude finishes", isOn: $ctl.claudeReturnToClock).toggleStyle(.switch)
        Divider()
        HStack(spacing: 24) {
          Label("\(TokenCounter.format(ctl.tokensToday)) tokens today", systemImage: "number")
          Label("\(ctl.activeAgents) subagent\(ctl.activeAgents == 1 ? "" : "s") running", systemImage: "person.3")
        }
        .font(.callout)
        Text("Tokens count input, output and cache writes from every Claude Code session today. Status shows while the display is on the clock or already showing Claude; anything else you put on the display stays.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 6) {
          Image(systemName: ctl.hooksInstalled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(ctl.hooksInstalled ? Color.green : Color.orange)
          Text(ctl.hooksInstalled ? "Claude Code hooks are installed." : "Claude Code hooks are missing. Run install.sh to add them.")
            .font(.callout).foregroundStyle(.secondary)
        }
      }
      .padding(16)
      .background(RoundedRectangle(cornerRadius: 12).fill(.background.secondary))

      Section_("States") {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
          ForEach(ClaudeState.allCases) { state in
            VStack(alignment: .leading, spacing: 8) {
              ClipPreview(clip: ctl.statusClip(state, agents: 4, intro: state == .agents))
              Text(state.title).font(.headline)
              Text(state.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
              Button("Preview") { ctl.showClaude(state, preview: true) }.controlSize(.small)
            }
            .padding(10)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 12).fill(ctl.current == .claude && ctl.claudeState == state ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04)))
          }
        }
      }
    }
  }
}

// MARK: - Menu bar

struct MenuView: View {
  @EnvironmentObject var ctl: Controller
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      DeviceCard()
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
        quick(.clock) { ctl.showClock() }
        quick(.light) { ctl.showLight() }
        quick(.visualizer) { ctl.showVisualizer(ctl.visualizer) }
        quick(.text) { ctl.showText() }
        quick(.draw) { ctl.showCanvas() }
        quick(.mascot) { ctl.showMascot() }
      }
      Toggle("Claude Code status", isOn: $ctl.claudeEnabled).toggleStyle(.switch).controlSize(.small)
      Divider()
      HStack {
        Button("Open Divoom Control") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        Spacer()
        Button("Quit") { NSApp.terminate(nil) }
      }
      .buttonStyle(.borderless)
    }
    .padding(12)
    .frame(width: 320)
  }

  private func quick(_ mode: Mode, action: @escaping () -> Void) -> some View {
    Tile(selected: ctl.current == mode, action: action) {
      VStack(spacing: 6) {
        Image(systemName: mode.icon).font(.title3)
        Text(mode.title).font(.caption)
      }
    }
    .frame(height: 64)
  }
}
