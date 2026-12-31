import ServiceManagement
import SwiftUI

extension View {
  func iconHint(_ title: LocalizedStringKey) -> some View {
    help(Text(title)).accessibilityLabel(Text(title))
  }
}

struct ContentEntrance: ViewModifier {
  @Environment(\.clipboardGlass) private var glass
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var visible = false

  func body(content: Content) -> some View {
    content
      .opacity(visible || reduceMotion || glass.motion == .off ? 1 : 0)
      .offset(y: visible || reduceMotion || glass.motion == .off ? 0 : 6)
      .waterBounce(visible, enabled: glass.motion == .spring, amount: 0.042)
      .onAppear {
        withAnimation(reduceMotion ? nil : glass.animation) { visible = true }
      }
  }
}

enum AppLanguage {
  static let names = [
    "vi": "Tiếng Việt", "en": "English", "de": "Deutsch", "ja": "日本語", "ko": "한국어", "zh": "简体中文",
  ]
  static func text(_ key: String, language: String? = nil) -> String {
    let code = language ?? UserDefaults.standard.string(forKey: "language") ?? "vi"
    guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
      let bundle = Bundle(path: path)
    else { return key }
    return bundle.localizedString(forKey: key, value: nil, table: nil)
  }
}
enum Palette {
  struct Group {
    let title: String
    let swatches: [(String, Int)]

    init(_ title: String, _ swatches: [(String, Int)]) {
      self.title = title
      self.swatches = swatches
    }
  }

  static let groups = [
    Group("palette_classic", [
      ("indigo", 0x5E5CE6),
      ("blue", 0x0A84FF),
      ("mint", 0x30D158),
      ("orange", 0xFF9F0A),
      ("rose", 0xFF375F),
      ("violet", 0xAF52DE),
      ("slate", 0x8E8E93),
    ]),
    Group("palette_pastel", [
      ("pastel_lavender", 0x7C67EE),
      ("pastel_periwinkle", 0x6C8EEF),
      ("pastel_sky", 0x4B9EF6),
      ("pastel_cyan", 0x29B6F6),
      ("pastel_mint", 0x26C6DA),
      ("pastel_sage", 0x4DB6AC),
      ("pastel_emerald", 0x4CAF50),
      ("pastel_lime", 0x8BC34A),
      ("pastel_butter", 0xF5A623),
      ("pastel_apricot", 0xFB8C00),
      ("pastel_peach", 0xFF7043),
      ("pastel_coral", 0xFF5252),
      ("pastel_rose", 0xEC407A),
      ("pastel_sakura", 0xF06292),
      ("pastel_lilac", 0xAB47BC),
      ("pastel_plum", 0x8E24AA),
      ("pastel_mocha", 0xA1785C),
      ("pastel_slate", 0x78909C),
    ]),
    Group("palette_cosmic", [
      ("eclipse", 0x7142C8), ("nebula", 0xA94BFF), ("pulsar", 0xD343CC),
      ("nova", 0xF33591), ("flare", 0xF54859), ("plasma", 0xFF6734),
      ("solar", 0xFF932D), ("photon", 0xFFC14D), ("stardust", 0xFFDA92),
    ]),
    Group("palette_aurora", [
      ("ion", 0xA6DE39), ("borealis", 0x56DF88), ("glow", 0x18E2AE),
      ("polar", 0x00D4C7), ("frost", 0x40D3F7), ("arctic", 0x5399FF),
      ("electric", 0x586AFF), ("ultraviolet", 0x8956FF), ("orchid", 0xCB76F4),
    ]),
    Group("palette_ocean", [
      ("lagoon", 0x008579), ("reef", 0x00AC9A), ("aqua", 0x19BBD4),
      ("surf", 0x009BC6), ("tide", 0x13789F), ("marine", 0x1964B8),
      ("cobalt", 0x2D51D4), ("denim", 0x516BA5), ("mist", 0x779EBC),
    ]),
    Group("palette_forest", [
      ("pine", 0x267467), ("spruce", 0x22835F), ("jade", 0x18A16A),
      ("fern", 0x53A34A), ("moss", 0x728D35), ("olive", 0x93922D),
      ("meadow", 0xAAC55A), ("eucalyptus", 0x87B896), ("lichen", 0x839D85),
    ]),
    Group("palette_earth", [
      ("wine", 0xA3395C), ("brick", 0xB6473B), ("clay", 0xCA6546),
      ("copper", 0xBF7937), ("ochre", 0xCF982B), ("sand", 0xD5B47E),
      ("latte", 0xBD9882), ("taupe", 0x927A73), ("stone", 0x81777F),
    ]),
  ]
  static let colors = groups.flatMap(\.swatches)

  static func color(_ key: String) -> Color {
    color(rgb: rgb(for: key))
  }

  static func accent(_ key: String) -> (background: Color, foreground: Color) {
    let rgb = rgb(for: key)
    return (color(rgb: rgb), foreground(on: rgb))
  }

  private static func rgb(for key: String) -> Int {
    colors.first { $0.0 == key }?.1 ?? 0x5E5CE6
  }

  static func foreground(on rgb: Int) -> Color {
    func linear(_ shift: Int) -> Double {
      let component = Double((rgb >> shift) & 255) / 255
      return component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }
    let luminance = 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    let contrastWithBlack = (luminance + 0.05) / 0.05
    let contrastWithWhite = 1.05 / (luminance + 0.05)
    return contrastWithBlack >= contrastWithWhite ? .black : .white
  }

  static func color(rgb: Int) -> Color {
    return Color(
      .sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}
struct ClipboardColors {
  let scheme: ColorScheme

  var onGlass = false

  var panel: Color { adaptive(light: 0xF6F6F9, dark: 0x16171D) }
  var card: Color { adaptive(light: 0xFFFFFF, dark: 0x1E1F26) }
  var border: Color { adaptive(light: 0xE5E5EA, dark: 0x2C2D35) }
  var text: Color { adaptive(light: 0x18212F, dark: 0xF1F3F8) }
  var secondaryText: Color {
    onGlass ? adaptive(light: 0x303948, dark: 0xDBE0EE) : adaptive(light: 0x505968, dark: 0xB8BDCB)
  }
  var link: Color {
    onGlass ? adaptive(light: 0x003673, dark: 0xC3E2FF) : adaptive(light: 0x004DAA, dark: 0x8EBEFF)
  }

  private func adaptive(light: Int, dark: Int) -> Color {
    Palette.color(rgb: scheme == .dark ? dark : light)
  }

  static func badge(for kind: String) -> (background: Color, foreground: Color) {
    let rgb: Int
    switch kind {
    case "url": rgb = 0x34C759
    case "email": rgb = 0x5856D6
    case "phone": rgb = 0xFF9500
    case "code": rgb = 0x9843C4
    case "color": rgb = 0xFF2D55
    case "json": rgb = 0x00C7BE
    case "jwt": rgb = 0xFF6B35
    case "emoji": rgb = 0xFFCC00
    case "file": rgb = 0xA28B55
    case "image": rgb = 0xDC3026
    default: rgb = 0x0069DF
    }
    return (Palette.color(rgb: rgb), Palette.foreground(on: rgb))
  }
}

struct Appearance: ViewModifier {
  var forcedScheme: ColorScheme? = nil
  @AppStorage("language") var language = "vi"
  @AppStorage("themeMode") var theme = "system"
  @AppStorage("accentColor") var accent = "indigo"
  @AppStorage("hideDuringScreenSharing") var hidden = false
  static func preferredScheme(_ theme: String) -> ColorScheme? {
    switch theme {
    case "light": .light
    case "dark": .dark
    default: nil
    }
  }

  static func nativeAppearance(_ scheme: ColorScheme?) -> NSAppearance? {
    guard let scheme else { return nil }
    return NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
  }

  func body(content: Content) -> some View {
    content.environment(\.locale, Locale(identifier: language)).tint(Palette.color(accent))
      .preferredColorScheme(forcedScheme ?? Self.preferredScheme(theme)).background(
        WindowPrivacy(hidden: hidden))
  }
}
struct WindowPrivacy: NSViewRepresentable {
  let hidden: Bool

  func makeNSView(context: Context) -> WindowPrivacyView {
    let view = WindowPrivacyView()
    view.hiddenFromSharing = hidden
    return view
  }

  func updateNSView(_ view: WindowPrivacyView, context: Context) {
    view.hiddenFromSharing = hidden
  }

  static func dismantleNSView(_ view: WindowPrivacyView, coordinator: ()) {
    view.detach()
  }
}

@MainActor final class WindowPrivacyView: NSView {
  private final class Requests {
    let original: NSWindow.SharingType
    var visibility: [ObjectIdentifier: Bool] = [:]
    var sharing: NSWindow.SharingType { visibility.values.contains(true) ? .none : original }

    init(original: NSWindow.SharingType) { self.original = original }
  }

  private static let windows = NSMapTable<NSWindow, Requests>.weakToStrongObjects()
  private weak var trackedWindow: NSWindow?

  var hiddenFromSharing = false {
    didSet { apply() }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if trackedWindow !== window {
      detach()
      trackedWindow = window
    }
    apply()
  }

  func detach() {
    guard let tracked = trackedWindow else { return }
    trackedWindow = nil
    guard let requests = Self.windows.object(forKey: tracked) else { return }
    let id = ObjectIdentifier(self)
    requests.visibility.removeValue(forKey: id)
    tracked.sharingType = requests.sharing
    if requests.visibility.isEmpty { Self.windows.removeObject(forKey: tracked) }
  }

  private func apply() {
    guard let trackedWindow else { return }
    let requests =
      Self.windows.object(forKey: trackedWindow) ?? Requests(original: trackedWindow.sharingType)
    requests.visibility[ObjectIdentifier(self)] = hiddenFromSharing
    Self.windows.setObject(requests, forKey: trackedWindow)
    trackedWindow.sharingType = requests.sharing
  }
}

struct LanguagePicker: View {
  @AppStorage("language") var language = "vi"
  var body: some View {
    Picker("app_language", selection: $language) {
      ForEach(["vi", "en", "de", "ja", "ko", "zh"], id: \.self) { code in
        Text(AppLanguage.names[code] ?? code).tag(code)
      }
    }
  }
}
struct AccentPalettePicker: View {
  @Binding var accent: String
  @State private var expanded = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var accentName: String {
    accent.replacingOccurrences(of: "_", with: " ").capitalized
  }

  var body: some View {
    VStack(spacing: 0) {
      Button {
        expanded.toggle()
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "chevron.right")
            .font(.caption.bold()).foregroundStyle(.secondary)
            .rotationEffect(.degrees(expanded ? 90 : 0))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: expanded)
          Text("accent_color").fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          Circle().fill(Palette.color(accent)).frame(width: 16, height: 16)
          Text(verbatim: accentName).foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 32)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text("accent_color"))
      .accessibilityValue(Text(verbatim: accentName))
      .accessibilityHint(Text(expanded ? "palette_collapse" : "palette_expand"))

      if expanded {
        VStack(spacing: 9) {
          ForEach(Palette.groups, id: \.title) { group in
            HStack(alignment: .top, spacing: 10) {
              Text(LocalizedStringKey(group.title))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 88, minHeight: 25, alignment: .leading)
              Spacer(minLength: 0)
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 25), spacing: 7)], spacing: 7) {
                ForEach(group.swatches, id: \.0) { key, rgb in
                  swatch(key, rgb: rgb)
                }
              }.frame(maxWidth: 281)
            }
          }
        }
        .padding(.top, 6).padding(.bottom, 10)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func swatch(_ key: String, rgb: Int) -> some View {
    let selected = key == accent
    let color = Palette.color(rgb: rgb)
    let name = key.replacingOccurrences(of: "_", with: " ").capitalized
    let hex = String(format: "#%06X", rgb)
    return Button { accent = key } label: {
      ZStack {
        Circle().fill(color).frame(width: 20, height: 20)
        if selected {
          Circle().strokeBorder(color, lineWidth: 1.5)
          Image(systemName: "checkmark").font(.caption.bold())
            .foregroundStyle(Palette.foreground(on: rgb))
        }
      }.frame(width: 25, height: 25).contentShape(Circle())
    }.buttonStyle(.plain).help(Text(verbatim: "\(name) · \(hex)"))
      .accessibilityLabel(Text(verbatim: name))
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct AppearanceSettings: View {
  @AppStorage("themeMode") var theme = "system"
  @AppStorage("accentColor") var accent = "indigo"
  @AppStorage("notchGlass") private var notchGlass = false
  @AppStorage("notchTransparency") private var notchTransparency = 72.0
  @AppStorage("notchBackground") private var notchBackground = "#000000"
  private var notchBackgroundColor: Binding<Color> {
    Binding(
      get: { Swatch.parse(notchBackground)?.color ?? .black },
      set: { color in
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        notchBackground = String(format: "#%02X%02X%02X",
          Int((rgb.redComponent * 255).rounded()),
          Int((rgb.greenComponent * 255).rounded()),
          Int((rgb.blueComponent * 255).rounded()))
      })
  }
  @AppStorage("soundEnabled") var sound = true
  @AppStorage("showInDock") var dock = true
  @AppStorage("runInTray") var tray = true
  var body: some View {
    Section("appearance_and_theme") {
      LanguagePicker()
      Picker("theme_mode", selection: $theme) {
        Text("theme_system").tag("system")
        Text("theme_light").tag("light")
        Text("theme_dark").tag("dark")
      }.pickerStyle(.segmented)
      AccentPalettePicker(accent: $accent)
    }
    SceneSettings()
    GlassSettings()
    Section("Touch Notch") {
      Toggle("glass_liquid", isOn: $notchGlass)
      if notchGlass {
        LabeledContent("glass_transparency") {
          Slider(value: $notchTransparency, in: 0...100, step: 1)
            .frame(maxWidth: 210).accessibilityLabel(Text("glass_transparency"))
          Text(notchTransparency / 100, format: .percent.precision(.fractionLength(0)))
            .monospacedDigit().frame(width: 52, alignment: .trailing)
        }
      }
      ColorPicker("notch_background", selection: notchBackgroundColor, supportsOpacity: false)
      if notchBackground != "#000000" {
        Button("notch_background_reset") { notchBackground = "#000000" }
      }
    }
    Section("startup_options") {
      Toggle("run_in_tray", isOn: $tray).disabled(!dock)
      Toggle("show_in_dock", isOn: $dock).disabled(!tray)
      Toggle("sound_enabled", isOn: $sound)
    }
  }
}
struct Welcome: View {
  @ObservedObject var store: Store
  @AppStorage("hasCompletedOnboarding") var complete = false
  @AppStorage("accentColor") var accent = "indigo"
  @State var step = 1
  @State var retention = 30
  @State var monitor = true
  @State private var pastePermissions = PastePermissions.current
  @ObservedObject private var keys: Shortcuts

  init(store: Store) {
    self.store = store
    _keys = ObservedObject(wrappedValue: store.keys)
  }
  private var retentionOptions: [Int] {
    let preset = [7, 30, 90, 0]
    return preset.contains(retention) ? preset : preset + [retention]
  }
  let symbols = ["doc.on.clipboard", "lock.shield", "switch.2", "calendar.badge.clock", "keyboard"]
  var body: some View {
    VStack(spacing: 19) {
      HStack {
        Text("ClipFlow").font(.title3.bold())
        Spacer()
        LanguagePicker().labelsHidden().fixedSize()
      }
      Spacer()
      Image(systemName: symbols[step - 1]).font(.system(size: 54, weight: .medium))
        .symbolRenderingMode(.hierarchical).foregroundStyle(Palette.color(accent)).frame(
          width: 110, height: 104
        ).background(Palette.color(accent).opacity(0.1), in: RoundedRectangle(cornerRadius: 27))
      Text(LocalizedStringKey("onboarding_title_" + String(step))).font(.title.bold())
        .multilineTextAlignment(.center)
      if step == 5 {
        Text(
          verbatim: AppLanguage.text("onboarding_native_shortcut")
            .replacingOccurrences(of: "@shortcut", with: keys.binding(.panel).title)
        )
        .foregroundStyle(.secondary).multilineTextAlignment(.center)
        VStack(spacing: 6) {
          PastePermissionRows(permissions: $pastePermissions)
        }.multilineTextAlignment(.center)
      } else {
        Text(LocalizedStringKey("onboarding_desc_" + String(step))).foregroundStyle(.secondary)
          .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
      }
      if step == 3 { Toggle("clipboard_monitoring", isOn: $monitor).toggleStyle(.switch) }
      if step == 4 {
        Picker("retention_period", selection: $retention) {
          ForEach(retentionOptions, id: \.self) { n in
            if n == 0 {
              Text("unlimited").tag(n)
            } else {
              Text("\(n) " + AppLanguage.text("days_unit")).tag(n)
            }
          }
        }.pickerStyle(.segmented).labelsHidden()
      }
      Spacer()
      HStack(spacing: 6) {
        ForEach(1...5, id: \.self) { i in
          Capsule().fill(i == step ? Palette.color(accent) : .secondary.opacity(0.3)).frame(
            width: i == step ? 22 : 7, height: 7)
        }
      }
      HStack {
        if step > 1 { Button("back") { step -= 1 } }
        Spacer()
        Button {
          if step == 5 {
            store.policy.days = retention
            store.monitoring = monitor
            complete = true
          } else {
            step += 1
          }
        } label: {
          Text(step == 5 ? LocalizedStringKey("start_btn") : LocalizedStringKey("continue_btn"))
            .frame(minWidth: 110)
        }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
      }
    }.padding(32).frame(width: 530, height: 474).interactiveDismissDisabled().onAppear {
      retention = max(0, store.policy.days)
      pastePermissions = .current
    }.onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      pastePermissions = .current
    }
  }
}

// Share one set of preferences per window. Scrolling cells only paint a tint,
// leaving the behind-window blur to the stationary panes.
struct GlassStyle: Equatable {
  enum Mode: String, CaseIterable { case classic, frosted, liquid }
  enum Motion: String, CaseIterable { case off, smooth, spring }
  var mode: Mode = .classic
  var transparency = 0.0
  var intensity = 1
  var colored = false
  var accent = "indigo"
  var motion: Motion = .smooth
  var scene: AmbientTheme = .none
  var animateScene = true

  var enabled: Bool { mode != .classic && transparency > 0 }
  var liquid: Bool { enabled && mode == .liquid }
  var tint: Color { colored ? Palette.color(accent) : .clear }
  var animation: Animation? {
    switch motion {
    case .off: nil
    case .smooth: .smooth(duration: 0.21)
    case .spring: .spring(duration: 0.54, bounce: 0.38)
    }
  }

  func resolved(reduceTransparency: Bool, reduceMotion: Bool, increasedContrast: Bool) -> Self {
    var value = self
    value.transparency = min(1, max(0, transparency))
    value.intensity = min(2, max(0, intensity))
    if reduceTransparency || increasedContrast { value.mode = .classic; value.scene = .none }
    if reduceMotion { value.motion = .off }
    return value
  }

  // Transparency controls the tint above the live blur, never the blur itself.
  // Reading surfaces retain more backing than the surrounding window.
  private func coverage(minimum: Double) -> Double {
    enabled ? 1 - transparency * (1 - minimum) : 1
  }

  func cardOpacity(in scheme: ColorScheme) -> Double {
    // Light wallpaper washes out small labels sooner in dark mode.
    let minimum = scheme == .dark ? 0.69 : 0.62
    return coverage(minimum: liquid ? minimum : 0.52)
  }
  var insetOpacity: Double { liquid ? coverage(minimum: 0.64) : 1 }
  var searchOpacity: Double { enabled ? 0.24 : 1 }
  func paneOpacity(reading: Bool) -> Double {
    if liquid { return coverage(minimum: reading ? 0.38 : 0.23) }
    return coverage(minimum: reading ? 0.66 : 0.34)
  }

  var edge: LinearGradient {
    let strength = 0.22 + 0.13 * Double(intensity)
    return LinearGradient(colors: [.white.opacity(strength), .white.opacity(0.06),
                                   .white.opacity(strength * 0.55)],
                          startPoint: .topLeading, endPoint: .bottomTrailing)
  }
}

private struct GlassKey: EnvironmentKey {
  static let defaultValue = GlassStyle()
}
extension EnvironmentValues {
  var clipboardGlass: GlassStyle {
    get { self[GlassKey.self] }
    set { self[GlassKey.self] = newValue }
  }
}

struct GlassTheme: ViewModifier {
  @AppStorage("ambientTheme") private var scene = AmbientTheme.none
  @AppStorage("ambientAnimated") private var animateScene = true
  @AppStorage("glassMode") private var mode = GlassStyle.Mode.liquid
  @AppStorage("glassTransparency") private var amount = 72.0
  @AppStorage("glassIntensity") private var intensity = 1
  @AppStorage("glassColor") private var colored = false
  @AppStorage("accentColor") private var accent = "indigo"
  @AppStorage("glassMotion") private var motion = GlassStyle.Motion.smooth
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.accessibilityReduceMotion) private var still
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    let style = GlassStyle(mode: mode, transparency: amount / 100, intensity: intensity,
                           colored: colored, accent: accent, motion: motion, scene: scene, animateScene: animateScene)
      .resolved(reduceTransparency: solid, reduceMotion: still, increasedContrast: contrast == .increased)
    content.environment(\.clipboardGlass, style)
  }
}

private struct WindowBlur: NSViewRepresentable {
  let style: GlassStyle
  let radius: CGFloat

  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.blendingMode = .behindWindow
    view.state = .active
    view.wantsLayer = true
    view.layer?.masksToBounds = true
    view.layer?.cornerCurve = .continuous
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {
    if style.mode == .frosted {
      view.material = style.intensity == 2 ? .windowBackground : .popover
    } else {
      view.material = style.intensity == 0 ? .menu : style.intensity == 1 ? .sidebar : .underWindowBackground
    }
    view.layer?.cornerRadius = radius
  }
}

// One canvas spans the entire window, including the split-view dividers.
struct WindowScenery: View {
  @Environment(\.clipboardGlass) private var style
  @Environment(\.colorScheme) private var scheme
  var radius: CGFloat = 0
  var body: some View {
    if style.enabled || style.scene != .none {
      ZStack {
        if style.enabled { WindowBlur(style: style, radius: radius) }
        else { ClipboardColors(scheme: scheme).panel }
        AmbientBackdrop()
        GlassPane()
      }.allowsHitTesting(false)
    }
  }
}

struct GlassPane: View {
  @Environment(\.clipboardGlass) private var style
  @Environment(\.colorScheme) private var scheme
  var reading = false

  var body: some View {
    if style.enabled || style.scene != .none {
      let strength = Double(style.intensity)
      let base = style.scene == .none ? style.paneOpacity(reading: false)
        : 0.19 + (style.enabled ? (1 - style.transparency) * 0.32 : 0)
      let target = style.scene == .none ? style.paneOpacity(reading: true) : base + 0.36
      let panel = ClipboardColors(scheme: scheme).panel
      if reading {
        // The root already paints the base wash, including under the toolbar.
        panel.opacity(base < 1 ? (target - base) / (1 - base) : 0).allowsHitTesting(false)
      } else {
        ZStack {
          panel.opacity(base)
          LinearGradient(colors: [style.tint.opacity(0.05 + strength * 0.025), .clear,
                                  style.tint.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .opacity(style.transparency)
          if style.liquid {
            LinearGradient(colors: [.white.opacity(0.035 + strength * 0.018), .clear, .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
              .opacity(style.transparency)
          }
        }.allowsHitTesting(false)
      }
    }
  }
}

struct GlassControl: View {
  @Environment(\.clipboardGlass) private var style
  var focused = false
  var body: some View {
    if style.enabled {
      let tint = style.tint.opacity(0.07 + Double(style.intensity) * 0.05)
      Group {
        if #available(macOS 26.0, *), style.liquid {
          Color.clear.glassEffect(.regular.tint(tint), in: Capsule())
        } else {
          Capsule().fill(.thinMaterial).overlay(Capsule().fill(tint))
        }
      }
      .overlay {
        Capsule().strokeBorder(style.edge, lineWidth: 1)
        Capsule().strokeBorder(Palette.color(style.accent).opacity(focused ? 0.75 : 0), lineWidth: 1.5)
      }
      .animation(style.animation, value: focused)
      .allowsHitTesting(false)
    }
  }
}

private struct GlassSettings: View {
  @AppStorage("glassMode") private var mode = GlassStyle.Mode.liquid
  @AppStorage("glassTransparency") private var amount = 72.0
  @AppStorage("glassIntensity") private var intensity = 1
  @AppStorage("glassColor") private var colored = false
  @AppStorage("glassMotion") private var motion = GlassStyle.Motion.smooth
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.accessibilityReduceMotion) private var still
  @Environment(\.colorSchemeContrast) private var contrast
  var body: some View {
    Section("glass_windows") {
      Picker("glass_style", selection: $mode) {
        ForEach(GlassStyle.Mode.allCases, id: \.self) { value in
          Text(LocalizedStringKey("glass_" + value.rawValue)).tag(value)
        }
      }
      if mode != .classic {
        if solid || contrast == .increased {
          Text("glass_accessibility").font(.caption).foregroundStyle(.secondary)
        } else {
          LabeledContent("glass_transparency") {
            Slider(value: $amount, in: 0...100, step: 1)
              .frame(maxWidth: 210).accessibilityLabel(Text("glass_transparency"))
            Text(amount / 100, format: .percent.precision(.fractionLength(0)))
              .monospacedDigit().frame(width: 52, alignment: .trailing)
          }
          if mode == .liquid {
            Text("glass_clear_hint").font(.caption).foregroundStyle(.secondary)
          }
          Picker("glass_intensity", selection: $intensity) {
            Text("glass_soft").tag(0)
            Text("glass_medium").tag(1)
            Text("glass_strong").tag(2)
          }.pickerStyle(.segmented)
          Picker("glass_tint", selection: $colored) {
            Text("glass_auto").tag(false)
            Text("glass_accent").tag(true)
          }.pickerStyle(.segmented)
        }
      }
      Picker("glass_motion", selection: $motion) {
        ForEach(GlassStyle.Motion.allCases, id: \.self) { value in
          Text(LocalizedStringKey("glass_" + value.rawValue)).tag(value)
        }
      }.pickerStyle(.segmented).disabled(still)
        .waterBounce(motion == .spring, enabled: motion == .spring, amount: 0.035)
    }
  }
}

struct ClipboardToolStyle: ButtonStyle {
  @Environment(\.clipboardGlass) private var glass
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .frame(minWidth: 27, minHeight: 28)
      .background(.primary.opacity(configuration.isPressed ? 0.14 : 0), in: Capsule())
      .contentShape(Rectangle())
      .scaleEffect(configuration.isPressed && glass.motion != .off ? 0.92 : 1)
      .waterBounce(!configuration.isPressed, enabled: glass.motion == .spring, amount: 0.15)
      .animation(glass.animation, value: configuration.isPressed)
  }
}
