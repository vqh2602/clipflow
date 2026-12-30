import Carbon
import CoreGraphics
import SwiftUI

enum MediaApp: String, CaseIterable, Identifiable, Sendable {
  case spotify, music

  var id: Self { self }
  var name: String { self == .spotify ? "Spotify" : "Apple Music" }
  var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
  var installedURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
  var running: Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
  }
  fileprivate var shuffleProperty: String { self == .spotify ? "shuffling" : "shuffle enabled" }
  fileprivate var repeatExpression: String {
    self == .spotify ? "repeating" : "(song repeat is not off)"
  }
}

struct MediaState: Equatable, Sendable {
  let app: MediaApp
  let title: String
  let artist: String
  let album: String
  let duration: Double
  let position: Double
  let playing: Bool
  let shuffle: Bool?
  let repeating: Bool?

  init?(app: MediaApp, response: NSAppleEventDescriptor) {
    guard response.numberOfItems == 8,
      let status = response.atIndex(1)?.stringValue,
      status == "playing" || status == "paused",
      let title = response.atIndex(2)?.stringValue, !title.isEmpty
    else { return nil }
    self.app = app
    self.title = title
    artist = response.atIndex(3)?.stringValue ?? ""
    album = response.atIndex(4)?.stringValue ?? ""
    let seconds = response.atIndex(5)?.doubleValue ?? 0
    duration = seconds.isFinite ? max(0, seconds) : 0
    let elapsed = response.atIndex(6)?.doubleValue ?? 0
    position = elapsed.isFinite ? max(0, min(duration, elapsed)) : 0
    playing = status == "playing"
    shuffle = Self.flag(response.atIndex(7))
    repeating = Self.flag(response.atIndex(8))
  }

  private static func flag(_ value: NSAppleEventDescriptor?) -> Bool? {
    guard let value, value.descriptorType == typeBoolean else { return nil }
    return value.booleanValue
  }
}

enum Media {
  enum Action {
    case toggle, next, previous, seek(Double), shuffle, repeatQueue

    func script(for app: MediaApp) -> String? {
      let statement: String
      switch self {
      case .toggle: statement = "playpause"
      case .next: statement = "next track"
      case .previous: statement = "previous track"
      case .seek(let position):
        guard position.isFinite, position >= 0 else { return nil }
        statement = "set player position to \(position)"
      case .shuffle:
        statement = "set \(app.shuffleProperty) to (not \(app.shuffleProperty))"
      case .repeatQueue:
        statement =
          app == .spotify
          ? "set repeating to (not repeating)"
          : "if song repeat is off then\nset song repeat to all\nelse\nset song repeat to off\nend if"
      }
      return "tell application id \"\(app.bundleID)\"\n\(statement)\nend tell"
    }
  }

  private static let queue = DispatchQueue(label: "com.clipflow.media-script", qos: .utility)

  private static func stateScript(for app: MediaApp) -> NSAppleScript? {
    let seconds =
      app == .spotify ? "(duration of current track) / 1000" : "duration of current track"
    let script = """
      tell application id "\(app.bundleID)"
        set playbackState to player state as text
        if playbackState is not "playing" and playbackState is not "paused" then return {}
        set shuffleState to missing value
        set repeatState to missing value
        try
          set shuffleState to \(app.shuffleProperty)
        end try
        try
          set repeatState to \(app.repeatExpression)
        end try
        return {playbackState, name of current track, artist of current track, album of current track, \(seconds), player position, shuffleState, repeatState}
      end tell
      """
    return NSAppleScript(source: script)
  }

  // The scripts are created and reused on the media queue.
  private static let spotifyStateScript = stateScript(for: .spotify)
  private static let musicStateScript = stateScript(for: .music)

  private static func state(of app: MediaApp) -> MediaState? {
    guard app.running else { return nil }
    let script = app == .spotify ? spotifyStateScript : musicStateScript
    var error: NSDictionary?
    guard let result = script?.executeAndReturnError(&error), error == nil
    else { return nil }
    return MediaState(app: app, response: result)
  }

  static func refresh(completion: @escaping @Sendable (MediaState?) -> Void) {
    queue.async {
      let spotify = state(of: .spotify)
      if spotify?.playing == true {
        completion(spotify)
        return
      }
      let music = state(of: .music)
      completion(music?.playing == true ? music : spotify ?? music)
    }
  }

  static func perform(
    _ action: Action, on app: MediaApp, completion: @escaping @Sendable (Bool) -> Void
  ) {
    queue.async {
      guard app.running, let script = action.script(for: app),
        let command = NSAppleScript(source: script)
      else {
        completion(false)
        return
      }
      var error: NSDictionary?
      command.executeAndReturnError(&error)
      completion(error == nil)
    }
  }
}

extension NSScreen {
  var notchDisplayID: String {
    guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    else { return localizedName }
    let display = CGDirectDisplayID(number.uint32Value)
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue()
    else { return number.stringValue }
    return CFUUIDCreateString(nil, uuid) as String
  }
}

private final class NotchHostingView: NSHostingView<ModifiedContent<NotchWidgets, Appearance>> {
  var hoverChanged: ((Bool) -> Void)?
  private var hoverTracking: NSTrackingArea?

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let hoverTracking { removeTrackingArea(hoverTracking) }
    let tracking = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self, userInfo: nil)
    addTrackingArea(tracking)
    hoverTracking = tracking
  }

  override func mouseEntered(with event: NSEvent) {
    if event.trackingArea === hoverTracking { hoverChanged?(true) }
    else { super.mouseEntered(with: event) }
  }

  override func mouseExited(with event: NSEvent) {
    if event.trackingArea === hoverTracking { hoverChanged?(false) }
    else { super.mouseExited(with: event) }
  }
}

@MainActor final class Notch: ObservableObject {
  static let shared = Notch()
  static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
    defaults.object(forKey: "notch") as? Bool ?? true
  }
  @Published private(set) var media: MediaState?
  @Published private(set) var mediaError = false
  weak var store: Store?
  @Published var expanded = false
  @Published var tab = WidgetTab.music
  @Published var countdown = Countdown()
  @Published var events: [NotchEntry] = read("events", []) { didSet { save("events", events) } }
  @Published var notes: [NotchEntry] = read("notes", []) { didSet { save("notes", notes) } }
  let quickChat = NotchChatSession()
  private static func savedConfig() -> NotchConfig {
    var config = read("config", NotchConfig())
    config.migrateWidgets()
    return config
  }
  @Published var config = savedConfig() {
    didSet {
      save("config", config)
      if !config.tabs.contains(.ai) { quickChat.reset() }
      if !config.tabs.contains(tab) {
        tab = WidgetTab.allCases.first(where: { config.tabs.contains($0) }) ?? .music
      }
      if countdown.deadline == nil && countdown.remaining == countdown.total {
        let mode = countdown.mode
        countdown.configure(mode, options: config)
      }
      layout()
    }
  }
  private static func read<T: Codable>(_ name: String, _ fallback: T) -> T {
    guard let bytes = UserDefaults.standard.data(forKey: "notch." + name) else { return fallback }
    return (try? JSONDecoder().decode(T.self, from: bytes)) ?? fallback
  }
  private func save<T: Codable>(_ name: String, _ item: T) {
    UserDefaults.standard.set(try? JSONEncoder().encode(item), forKey: "notch." + name)
  }
  private var delayed: Task<Void, Never>?
  private var collapseResize: Task<Void, Never>?
  private var tick: Timer?
  private var layoutScheduled = false
  var showsMusicSummary: Bool { config.tabs.contains(.music) && media?.playing == true }
  var showsTimerSummary: Bool { config.tabs.contains(.timer) && countdown.deadline != nil }
  func physicalNotchWidth(on screen: NSScreen?) -> CGFloat {
    guard !config.island, let screen, screen.safeAreaInsets.top > 0 else { return 0 }
    guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
      return 220
    }
    return max(0, screen.frame.width - left.width - right.width)
  }

  func inset(on screen: NSScreen?) -> CGFloat {
    config.island ? 0 : screen?.safeAreaInsets.top ?? 0
  }

  func screen(for id: String) -> NSScreen? {
    NSScreen.screens.first { $0.notchDisplayID == id }
  }

  private var requestedScreens: [NSScreen] {
    let screens = NSScreen.screens
    if config.display == "all" { return screens }
    if config.display == "selected" {
      let selected = screens.filter { config.selectedDisplays?.contains($0.notchDisplayID) == true }
      if !selected.isEmpty { return selected }
    }
    let target = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
    return target.map { [$0] } ?? []
  }

  @Published private(set) var activeDisplay: String?
  private var panels: [String: NSPanel] = [:]
  private var visible = false
  private var panel: NSPanel? { activeDisplay.flatMap { panels[$0] } }

  func hover(_ inside: Bool, display: String) {
    // Use the panel's screen coordinates to ignore hover events caused by layout.
    guard let panel = panels[display], panel.frame.contains(NSEvent.mouseLocation) == inside
    else { return }
    if !inside && activeDisplay != display { return }
    if inside && expanded && activeDisplay == display {
      delayed?.cancel()
      return
    }
    delayed?.cancel()
    guard inside ? config.hover : config.collapse && expanded else { return }
    delayed = Task { [weak self, weak panel] in
      do { try await Task.sleep(for: .milliseconds(inside ? 65 : 550)) } catch { return }
      while !inside && NSEvent.pressedMouseButtons & 1 != 0 {
        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
      }
      guard let self, let panel, self.panels[display] === panel else { return }
      let area = inside ? self.panelFrame(on: panel.frame, size: self.collapsedSize(on: self.screen(for: display))) : panel.frame
      guard area.contains(NSEvent.mouseLocation) == inside,
        inside ? self.config.hover : self.config.collapse
      else { return }
      self.expand(inside, on: display)
    }
  }
  func expand(_ value: Bool, on display: String? = nil) {
    delayed?.cancel()
    if value {
      let pointerDisplay = requestedScreens.first { $0.frame.contains(NSEvent.mouseLocation) }
      if let id = display ?? pointerDisplay?.notchDisplayID ?? activeDisplay, panels[id] != nil,
        id != activeDisplay
      {
        panel?.resignKey()
        expanded = false
        activeDisplay = id
      }
    }
    guard value != expanded, let panel else { return }
    collapseResize?.cancel()
    collapseResize = nil
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if value {
      layoutPanel(expanded: true)
      panel.contentView?.layoutSubtreeIfNeeded()
    }
    let motion = value
      ? Animation.timingCurve(0.19, 0.85, 0.23, 1, duration: 0.42)
      : Animation.timingCurve(0.38, 0, 0.2, 1, duration: Self.transitionSeconds)
    withAnimation(reduceMotion ? nil : motion) {
      expanded = value
    }
    if !value {
      panel.resignKey()
      if reduceMotion {
        layoutPanel()
      } else {
        collapseResize = Task { [weak self] in
          do { try await Task.sleep(for: .seconds(Self.transitionSeconds)) } catch { return }
          guard let self, !Task.isCancelled else { return }
          self.collapseResize = nil
          self.layoutPanel()
        }
      }
    }
  }
  private static let transitionSeconds = 0.29
  func layout() {
    guard !layoutScheduled else { return }
    layoutScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.layoutScheduled = false
      self.syncPanels()
      self.layoutPanel()
    }
  }

  func collapsedSize(on screen: NSScreen?) -> CGSize {
    let notch = physicalNotchWidth(on: screen)
    let width = notch > 0
      ? notch + (showsTimerSummary ? 92 : showsMusicSummary ? 44 : 0)
      : (showsTimerSummary ? 88 : showsMusicSummary ? 52 : 44)
    return CGSize(width: min(screen?.frame.width ?? 660, width), height: max(26, inset(on: screen)))
  }

  func expandedSize(on screen: NSScreen?) -> CGSize {
    CGSize(width: min(screen?.frame.width ?? 660, 660), height: inset(on: screen) + 260)
  }

  func updateAppearance(_ theme: String) {
    for panel in panels.values {
      panel.appearance = Appearance.nativeAppearance(Appearance.preferredScheme(theme))
    }
  }

  private func layoutPanel(expanded forceExpanded: Bool = false) {
    for (id, panel) in panels {
      guard let screen = screen(for: id) else { continue }
      let large = id == activeDisplay && (forceExpanded || expanded || collapseResize != nil)
      let size = large ? expandedSize(on: screen) : collapsedSize(on: screen)
      let offset: CGFloat = config.island ? max(8, screen.safeAreaInsets.top + 6) : 0
      let frame = panelFrame(on: screen.frame.offsetBy(dx: 0, dy: -offset), size: size)
      if panel.frame != frame { panel.setFrame(frame, display: false) }
    }
  }

  private func panelFrame(on bounds: NSRect, size: CGSize) -> NSRect {
    NSRect(
      x: bounds.midX - size.width / 2, y: bounds.maxY - size.height,
      width: size.width, height: size.height)
  }
  private var timer: Timer?
  private var loading = false
  private var visibilityTask: Task<Void, Never>?

  func show(_ enabled: Bool) {
    // Creating or resizing a hosting view can trigger layout synchronously.
    visibilityTask?.cancel()
    visibilityTask = Task { [weak self] in
      guard let self, !Task.isCancelled else { return }
      self.visibilityTask = nil
      self.updateVisibility(enabled)
    }
  }

  private func updateVisibility(_ enabled: Bool) {
    guard enabled != visible else { return }
    visible = enabled
    timer?.invalidate()
    delayed?.cancel()
    collapseResize?.cancel()
    collapseResize = nil
    expanded = false
    syncPanels()
    guard enabled else { return }
    if !config.tabs.contains(tab) {
      tab = WidgetTab.allCases.first(where: { config.tabs.contains($0) }) ?? .music
    }
    if countdown.deadline == nil && countdown.total == countdown.remaining {
      let mode = countdown.mode
      countdown.configure(mode, options: config)
    }
    if tick == nil {
      tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
        Task { @MainActor in
          guard let self, self.countdown.deadline != nil else { return }
          self.countdown.tick()
          if self.countdown.remaining == 0 { NSSound.beep() }
        }
      }
    }
    refresh()
    timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refresh() }
    }
  }

  private func syncPanels() {
    let targets = visible ? requestedScreens : []
    let ids = targets.map(\.notchDisplayID)
    for id in Array(panels.keys) where !ids.contains(id) {
      panels.removeValue(forKey: id)?.orderOut(nil)
    }
    if activeDisplay.map({ !ids.contains($0) }) ?? true {
      expanded = false
      activeDisplay = ids.first
    }
    guard let store else { return }
    for id in ids where panels[id] == nil {
      addPanel(for: id, store: store)
    }
  }

  private func addPanel(for id: String, store: Store) {
    let p = HorizontalScrollPanel(
      contentRect: NSRect(x: 0, y: 0, width: 310, height: 32),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.hidesOnDeactivate = false
    p.level = .statusBar
    p.isOpaque = false
    p.backgroundColor = .clear
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let view = NotchHostingView(
      rootView: NotchWidgets(model: self, store: store, display: id).modifier(Appearance()))
    view.hoverChanged = { [weak self] inside in self?.hover(inside, display: id) }
    view.sizingOptions = []
    p.contentView = view
    panels[id] = p
    updateAppearance(UserDefaults.standard.string(forKey: "themeMode") ?? "system")
    layoutPanel()
    let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if animate { p.alphaValue = 0 }
    p.orderFrontRegardless()
    if animate {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.2
        p.animator().alphaValue = 1
      }
    }
  }
  func refresh() {
    guard panel != nil, config.tabs.contains(.music), !loading else { return }
    loading = true
    Media.refresh { state in
      DispatchQueue.main.async {
        self.loading = false
        let current = self.panel == nil ? nil : state
        if self.media != current { self.media = current }
      }
    }
  }
  func control(_ action: Media.Action, on app: MediaApp) {
    mediaError = false
    Media.perform(action, on: app) { success in
      DispatchQueue.main.async {
        self.mediaError = !success
        self.refresh()
      }
    }
  }
  func open(_ app: MediaApp) {
    guard let url = app.installedURL else { return }
    mediaError = false
    NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
      let success = error == nil
      DispatchQueue.main.async {
        self.mediaError = !success
        self.refresh()
      }
    }
  }
}

struct NotchMediaView: View {
  @ObservedObject var model: Notch
  @AppStorage("accentColor") private var accentKey = "indigo"

  var body: some View {
    VStack(spacing: 10) {
      if let media = model.media {
        NotchPlaybackControls(model: model, media: media)
          .id([media.app.rawValue, media.title, media.artist, media.album])
      } else {
        Image(systemName: "music.note").font(.largeTitle).foregroundStyle(Palette.color(accentKey))
        Text("notch_media_idle").font(.headline)
        HStack {
          ForEach(MediaApp.allCases) { app in
            Button {
              model.open(app)
            } label: {
              Label(app.name, systemImage: "arrow.up.forward.app")
            }.disabled(app.installedURL == nil)
              .help(Text(verbatim: AppLanguage.text("open_music_app").replacingOccurrences(of: "@app", with: app.name)))
          }
        }
      }
      if model.mediaError {
        Text("notch_media_error").font(.caption).foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct NotchPlaybackControls: View {
  @ObservedObject var model: Notch
  let media: MediaState
  @AppStorage("accentColor") private var accentKey = "indigo"
  @State private var seek: Double?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "music.note").font(.title).foregroundStyle(Palette.color(accentKey))
        .frame(width: 48, height: 48)
        .background(.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: media.title).font(.headline).lineLimit(1)
        Text(verbatim: [media.artist, media.album].filter { !$0.isEmpty }.joined(separator: " · "))
          .font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer()
      Button(media.app.name) { model.open(media.app) }.controlSize(.small)
    }

    if model.config.wave {
      NotchPlaybackWaveform(accent: Palette.color(accentKey), animating: media.playing && !reduceMotion)
        .frame(height: 35)
        .accessibilityHidden(true)
    }

    HStack(spacing: 20) {
      button("shuffle", "notch_media_shuffle", .shuffle, active: media.shuffle == true)
        .disabled(media.shuffle == nil)
      button("backward.fill", "notch_media_previous", .previous)
      button(
        media.playing ? "pause.fill" : "play.fill",
        media.playing ? "Pause" : "start_btn", .toggle, active: true)
      button("forward.fill", "notch_media_next", .next)
      button("repeat", "notch_media_repeat", .repeatQueue, active: media.repeating == true)
        .disabled(media.repeating == nil)
    }.buttonStyle(NotchPress())

    Slider(
      value: Binding(get: { seek ?? media.position }, set: { seek = $0 }),
      in: 0...max(1, media.duration)
    ) { editing in
      if !editing, let seek {
        model.control(.seek(min(seek, media.duration)), on: media.app)
        self.seek = nil
      }
    }.disabled(media.duration <= 0).accessibilityLabel(Text("notch_media_position"))
    HStack {
      Text(clock(seek ?? media.position))
      Spacer()
      Text(clock(media.duration))
    }.font(.caption.monospacedDigit())
  }

  private func button(
    _ symbol: String, _ label: LocalizedStringKey, _ action: Media.Action, active: Bool = false
  ) -> some View {
    Button {
      model.control(action, on: media.app)
    } label: {
      Image(systemName: symbol)
        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: symbol)
        .frame(width: 26, height: 24)
        .foregroundStyle(active ? Palette.color(accentKey) : Color.primary)
        .contentShape(Rectangle())
    }.help(label).accessibilityLabel(Text(label))
  }

  private func clock(_ seconds: Double) -> String {
    let value = Int(min(max(seconds, 0), Double(Int32.max)))
    return String(format: "%d:%02d", value / 60, value % 60)
  }
}

private struct NotchPlaybackWaveform: View {
  let accent: Color
  let animating: Bool

  var body: some View {
    let colors = [accent.opacity(0.55), accent, accent.opacity(0.75)]
    TimelineView(.animation(minimumInterval: 1 / 30, paused: !animating)) { context in
      Canvas { graphics, size in
        let barCount = max(1, Int(size.width / 6))
        let step = size.width / Double(barCount)
        let width = step * 0.55
        let phase = animating ? context.date.timeIntervalSinceReferenceDate * 4 : 0
        let shading = GraphicsContext.Shading.linearGradient(
          Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))

        // Both contours share the bars' clock and stop when playback pauses.
        var ribbon = Path()
        for edge in [1.0, -1.0] {
          for sample in 0...barCount {
            let t = Double(sample) / Double(barCount)
            let x = edge > 0 ? t : 1 - t
            let drift = sin(phase * 0.7 + x * 13) * 0.08
            let swell = 0.26 + 0.09 * sin(phase + x * 19 + edge)
            let y = 0.5 + sin(.pi * x) * (drift + edge * swell)
            let point = CGPoint(x: x * size.width, y: y * size.height)
            if edge > 0 && sample == 0 { ribbon.move(to: point) }
            else { ribbon.addLine(to: point) }
          }
        }
        ribbon.closeSubpath()
        graphics.fill(ribbon, with: .color(accent.opacity(0.16)))
        graphics.stroke(ribbon, with: .color(accent.opacity(0.32)), lineWidth: 0.7)

        for bar in 0..<barCount {
          let position = Double(bar)
          let progress = (position + 0.5) / Double(barCount)
          let envelope = 0.42 + 0.58 * sin(progress * .pi)
          let pulse = 0.58 + 0.26 * sin(phase + position * 0.53)
            + 0.16 * sin(phase * 1.7 - position * 0.21)
          let height = 3 + (size.height - 3) * envelope * pulse
          let rect = CGRect(
            x: (position + 0.5) * step - width / 2, y: (size.height - height) / 2,
            width: width, height: height)
          graphics.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: shading)
        }
      }
    }
    .opacity(animating ? 1 : 0.55)
  }
}
