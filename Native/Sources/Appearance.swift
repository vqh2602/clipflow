import ServiceManagement
import SwiftUI

extension View {
  func iconHint(_ title: LocalizedStringKey) -> some View {
    help(Text(title)).accessibilityLabel(Text(title))
  }
}

struct ContentEntrance: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var visible = false

  func body(content: Content) -> some View {
    content
      .opacity(visible || reduceMotion ? 1 : 0)
      .offset(y: visible || reduceMotion ? 0 : 6)
      .onAppear {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { visible = true }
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
  static let colors: [(String, Int)] = [
    ("indigo", 0x5E5CE6),
    ("blue", 0x0A84FF),
    ("mint", 0x30D158),
    ("orange", 0xFF9F0A),
    ("rose", 0xFF375F),
    ("violet", 0xAF52DE),
    ("slate", 0x8E8E93),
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
  ]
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

  var panel: Color { adaptive(light: 0xF6F6F9, dark: 0x16171D) }
  var card: Color { adaptive(light: 0xFFFFFF, dark: 0x1E1F26) }
  var border: Color { adaptive(light: 0xE5E5EA, dark: 0x2C2D35) }
  var text: Color { adaptive(light: 0x18212F, dark: 0xF1F3F8) }
  var secondaryText: Color { adaptive(light: 0x505968, dark: 0xB8BDCB) }
  var link: Color { adaptive(light: 0x004DAA, dark: 0x8EBEFF) }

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
struct AppearanceSettings: View {
  @AppStorage("themeMode") var theme = "system"
  @AppStorage("accentColor") var accent = "indigo"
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
      LabeledContent("accent_color") {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(24)), count: 9), spacing: 7) {
          ForEach(Palette.colors, id: \.0) { key, rgb in
            Button {
              accent = key
            } label: {
              Circle().fill(Palette.color(key)).frame(width: 21, height: 21).overlay {
                if key == accent {
                  Image(systemName: "checkmark").font(.caption.bold())
                    .foregroundStyle(Palette.foreground(on: rgb))
                }
              }
            }.buttonStyle(.plain).help(key.replacingOccurrences(of: "_", with: " "))
              .accessibilityLabel(key)
          }
        }.frame(width: 286)
      }
    }
    Section("Touch Notch") {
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
