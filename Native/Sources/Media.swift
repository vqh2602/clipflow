import Carbon
import UserNotifications
import CoreGraphics
import SwiftUI

enum MediaApp: String, CaseIterable, Identifiable, Sendable {
  case spotify, music, vlc, youtubeMusic, safari, chrome, vivaldi, edge, brave

  var id: Self { self }
  var name: String {
    switch self {
    case .spotify: "Spotify"
    case .music: "Apple Music"
    case .vlc: "VLC"
    case .youtubeMusic: "YouTube Music"
    case .safari: "Safari"
    case .chrome: "Chrome"
    case .vivaldi: "Vivaldi"
    case .edge: "Edge"
    case .brave: "Brave"
    }
  }
  var bundleID: String {
    switch self {
    case .spotify: "com.spotify.client"
    case .music: "com.apple.Music"
    case .vlc: "org.videolan.vlc"
    case .youtubeMusic: "com.github.th-ch.youtube-music"
    case .safari: "com.apple.Safari"
    case .chrome: "com.google.Chrome"
    case .vivaldi: "com.vivaldi.Vivaldi"
    case .edge: "com.microsoft.edgemac"
    case .brave: "com.brave.Browser"
    }
  }
  var browser: Bool { [.safari, .chrome, .vivaldi, .edge, .brave].contains(self) }
  var defaultEnabled: Bool { self == .music || self == .spotify }
  var supportsLyrics: Bool { self == .music || self == .spotify }
  var preference: String { "mediaSource." + rawValue }
  var enabled: Bool {
    UserDefaults.standard.object(forKey: preference) as? Bool ?? defaultEnabled
  }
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
  var videoID: String? = nil
  var service: String? = nil

  init?(app: MediaApp, data: Data) {
    struct Track: Decodable {
      let title: String
      let artist, album, videoId, service: String?
      let songDuration, elapsedSeconds: Double?
      let isPaused: Bool?
    }
    guard let song = try? JSONDecoder().decode(Track.self, from: data),
      !song.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    self.app = app
    title = song.title
    artist = song.artist ?? ""
    album = song.album ?? ""
    duration = max(0, song.songDuration ?? 0)
    position = min(duration, max(0, song.elapsedSeconds ?? 0))
    playing = song.isPaused == false
    shuffle = nil
    repeating = nil
    videoID = song.videoId
    service = song.service
  }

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
  enum Action: Sendable {
    case toggle, next, previous, seek(Double), shuffle, repeatQueue

    func script(for app: MediaApp) -> String? {
      if app == .vlc {
        let command: String
        switch self {
        case .toggle: command = "play"
        case .next: command = "next"
        case .previous: command = "previous"
        case .seek(let seconds):
          guard seconds.isFinite, seconds >= 0, seconds <= Double(Int32.max) else { return nil }
          command = "set current time to \(Int(seconds))"
        default: return nil
        }
        return "tell application id \"\(app.bundleID)\" to \(command)"
      }
      guard app == .music || app == .spotify else { return nil }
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
    if app == .vlc {
      return NSAppleScript(source: """
        with timeout of 2 seconds
          tell application id "org.videolan.vlc"
            set pos to current time
            if pos < 0 then return {}
            set playbackState to "paused"
            if playing then set playbackState to "playing"
            return {playbackState, name of current item, "", "", duration of current item, pos, missing value, missing value}
          end tell
        end timeout
        """)
    }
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
  private static let vlcStateScript = stateScript(for: .vlc)

  private static func state(of app: MediaApp) -> MediaState? {
    guard app.running else { return nil }
    if app.browser { return BrowserMedia.read(app) }
    let script = app == .vlc ? vlcStateScript : (app == .spotify ? spotifyStateScript : musicStateScript)
    var error: NSDictionary?
    guard let result = script?.executeAndReturnError(&error), error == nil
    else { return nil }
    return MediaState(app: app, response: result)
  }

  static func preferred(_ states: [MediaState], current: MediaApp?) -> MediaState? {
    let playing = states.filter(\.playing)
    let candidates = playing.isEmpty ? states : playing
    return candidates.first { $0.app == current } ?? candidates.first
  }

  static func refresh(current: MediaApp?, completion: @escaping @Sendable (MediaState?) -> Void) {
    queue.async {
      let sources = MediaApp.allCases.filter { $0.enabled && $0 != .youtubeMusic }
      let states = sources.compactMap { state(of: $0) }
      Task {
        var available = states
        if MediaApp.youtubeMusic.enabled, MediaApp.youtubeMusic.running,
           let track = try? await DesktopMusic.shared.track() {
          available.append(track)
        }
        completion(preferred(available.filter { $0.app.enabled }, current: current))
      }
    }
  }

  static func libraryLyrics(for media: MediaState) async -> TrackLyrics? {
    await withCheckedContinuation { continuation in
      queue.async {
        let local = TrackLyrics.local(artist: media.artist, title: media.title)
        if let local, local.timed {
          continuation.resume(returning: local)
          return
        }
        guard media.app == .music, media.app.running else {
          continuation.resume(returning: local)
          return
        }
        let script = NSAppleScript(source: """
          tell application id "com.apple.Music"
            set playingTrack to current track
            with timeout of 2 seconds
              return {name of playingTrack, artist of playingTrack, lyrics of playingTrack}
            end timeout
          end tell
          """)
        var error: NSDictionary?
        guard let result = script?.executeAndReturnError(&error), error == nil,
              result.atIndex(1)?.stringValue == media.title,
              result.atIndex(2)?.stringValue == media.artist,
              let value = result.atIndex(3), value.descriptorType != typeType,
              let text = value.stringValue else {
          continuation.resume(returning: local)
          return
        }
        continuation.resume(returning: TrackLyrics(text) ?? local)
      }
    }
  }

  static func perform(
    _ action: Action, on media: MediaState, completion: @escaping @Sendable (Bool) -> Void
  ) {
    queue.async {
      let app = media.app
      guard app.enabled, app.running else { completion(false); return }
      if app == .youtubeMusic {
        Task {
          do { try await DesktopMusic.shared.perform(action); completion(true) }
          catch { completion(false) }
        }
        return
      }
      if app.browser {
        completion(BrowserMedia.control(media, action: action))
        return
      }
      guard let script = action.script(for: app),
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

final class NotchPanel: HorizontalScrollPanel {
  weak var model: Notch?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, event.keyCode == 36 || event.keyCode == 76,
      event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
      let model, model.expanded, model.tab == .translate,
      let editor = firstResponder as? NSTextView, editor.isEditable, !editor.hasMarkedText()
    {
      if event.modifierFlags.contains(.shift) {
        editor.insertNewline(nil)
      } else {
        model.translator.input = editor.string
        model.translator.translate()
      }
      return
    }
    super.sendEvent(event)
  }
}

private final class NotchHostingView: NSHostingView<ModifiedContent<ModifiedContent<NotchWidgets, GlassTheme>, Appearance>> {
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
  @Published private(set) var timerFinished = false
  private var alarmCollapse: Task<Void, Never>?
  private var alarmOpenedPanel = false

  func toggleCountdown() {
    countdown.toggle()
    guard countdown.deadline != nil else { return }
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      if settings.authorizationStatus == .notDetermined {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
      }
    }
  }

  private func finishCountdown() {
    timerFinished = true
    let label = AppLanguage.text("notch_" + countdown.mode.rawValue)
    store?.sharing.notify(AppLanguage.text("timer_finished") + " · " + label)
    if UserDefaults.standard.object(forKey: "soundEnabled") as? Bool ?? true {
      if NSSound(named: "Glass")?.play() != true { NSSound.beep() }
    }
    alarmOpenedPanel = !expanded
    guard alarmOpenedPanel, panel != nil else { return }
    expand(true)
    alarmCollapse?.cancel()
    alarmCollapse = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(10)) } catch { return }
      guard let self, self.timerFinished, self.config.collapse,
            self.panel?.frame.contains(NSEvent.mouseLocation) != true else { return }
      self.expand(false)
    }
  }

  func dismissAlarm(restart: Bool = false) {
    alarmCollapse?.cancel()
    timerFinished = false
    if restart { toggleCountdown() }
    if alarmOpenedPanel { expand(false) }
    alarmOpenedPanel = false
  }
  @Published var events: [NotchEntry] = read("events", []) { didSet { save("events", events) } }
  @Published var notes: [NotchEntry] = read("notes", []) { didSet { save("notes", notes) } }
  let quickChat = NotchChatSession()
  let translator = NotchTranslationSession()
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
  var showsTimerSummary: Bool { timerFinished || (config.tabs.contains(.timer) && countdown.deadline != nil) }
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

  var clipboardMenuOpen = false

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
      while !inside && (NSEvent.pressedMouseButtons != 0 || self?.clipboardMenuOpen == true) {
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
    let preference = UserDefaults.standard.string(forKey: "glassMotion")
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || preference == "off"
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
      let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
        Task { @MainActor in
          guard let self, self.countdown.deadline != nil else { return }
          if self.countdown.tick() { self.finishCountdown() }
        }
      }
      tick = clock
      RunLoop.main.add(clock, forMode: .common)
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
    let p = NotchPanel(
      contentRect: NSRect(x: 0, y: 0, width: 310, height: 32),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.model = self
    p.hidesOnDeactivate = false
    p.level = .statusBar
    p.isOpaque = false
    p.backgroundColor = .clear
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let view = NotchHostingView(
      rootView: NotchWidgets(model: self, store: store, display: id).modifier(GlassTheme()).modifier(Appearance()))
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
    Media.refresh(current: media?.app) { state in
      DispatchQueue.main.async {
        self.loading = false
        let current = self.panel == nil ? nil : state
        if self.media != current { self.media = current }
      }
    }
  }
  func control(_ action: Media.Action, on app: MediaApp) {
    mediaError = false
    guard let media, media.app == app else { return }
    Media.perform(action, on: media) { success in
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
  @State private var lyrics: TrackLyrics?
  @State private var lyricsFor: [String] = []
  @State private var loadingLyrics = true
  @State private var lyricsFailed = false
  @State private var lyricRetry = 0
  @AppStorage("onlineLyrics") private var onlineLyrics = true
  @Environment(\.accessibilityReduceMotion) private var reduce
  @ObservedObject var model: Notch
  @AppStorage("accentColor") private var accentKey = "indigo"

  var body: some View {
    VStack(spacing: 10) {
      if let media = model.media {
        let song = [media.app.rawValue, media.title, media.artist, media.album,
                    String(media.duration.rounded()), String(onlineLyrics)]
        HStack(spacing: 14) {
          VStack(spacing: 8) {
            NotchPlaybackControls(model: model, media: media)
          }.frame(maxWidth: .infinity)
          if media.app.supportsLyrics {
            Group {
              if let lyrics, lyricsFor == song {
                LyricsPanel(lyrics: lyrics, position: media.position, playing: media.playing,
                            accent: Palette.color(accentKey))
              } else {
                VStack(spacing: 10) {
                  Label("notch_lyrics", systemImage: "quote.opening").font(.headline)
                  if loadingLyrics || lyricsFor != song {
                    ProgressView().controlSize(.small)
                    Text("lyrics_searching").font(.caption)
                  } else if onlineLyrics {
                    Text(lyricsFailed ? "lyrics_unavailable" : "lyrics_no_match")
                      .font(.callout).foregroundStyle(.secondary)
                    Button("try_again") { lyricRetry += 1 }
                  } else {
                    Button("notch_lyrics_auto") { onlineLyrics = true }
                  }
                }.multilineTextAlignment(.center).padding(10)
                  .frame(maxWidth: .infinity, maxHeight: .infinity)
                  .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
              }
            }.frame(width: 272)
              .transition(reduce ? .opacity : .opacity.combined(with: .offset(x: 14)))
          }
        }.id(song)
          .task(id: song + [String(lyricRetry)]) {
            guard media.app.supportsLyrics else { return }
            loadingLyrics = true
            lyricsFailed = false
            let library = await Media.libraryLyrics(for: media)
            guard !Task.isCancelled else { return }
            let retrying = lyricsFor == song && lyricRetry > 0
            lyricsFor = song
            lyrics = library
            defer { if !Task.isCancelled { loadingLyrics = false } }
            guard onlineLyrics, library?.timed != true else { return }
            let query = LyricsQuery(title: media.title, artist: media.artist,
                                    album: media.album, duration: media.duration)
            do {
              let result = try await LyricsLookup.shared.find(query, refresh: retrying)
              guard !Task.isCancelled, let result, result.timed || library == nil else { return }
              withAnimation(reduce ? nil : .smooth(duration: 0.35)) { lyrics = result }
            } catch {
              if !Task.isCancelled { lyricsFailed = true }
            }
          }
      } else {
        Image(systemName: "music.note").font(.largeTitle).foregroundStyle(Palette.color(accentKey))
        Text("notch_media_idle").font(.headline)
        HStack {
          ForEach(MediaApp.allCases.filter { !$0.browser && $0.enabled && $0.installedURL != nil }) { app in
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
      .task {
        while !Task.isCancelled {
          model.refresh()
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
      }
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
      Button(media.service.map { $0 + " · " + media.app.name } ?? media.app.name) { model.open(media.app) }.controlSize(.small)
    }

    if model.config.wave {
      NotchPlaybackWaveform(accent: Palette.color(accentKey), animating: media.playing && !reduceMotion)
        .frame(height: 35)
        .accessibilityHidden(true)
    }

    HStack(spacing: 20) {
      if let shuffle = media.shuffle { button("shuffle", "notch_media_shuffle", .shuffle, active: shuffle) }
      button("backward.fill", "notch_media_previous", .previous)
      button(
        media.playing ? "pause.fill" : "play.fill",
        media.playing ? "Pause" : "start_btn", .toggle, active: true)
      button("forward.fill", "notch_media_next", .next)
      if let repeating = media.repeating { button("repeat", "notch_media_repeat", .repeatQueue, active: repeating) }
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

struct TrackLyrics: Sendable {
  struct Line: Sendable {
    let time: Double?
    let text: String
  }
  let lines: [Line]
  var timed: Bool { lines.first?.time != nil }

  init?(_ text: String) {
    var stamped = [Line]()
    var plain = [Line]()
    var offset = 0.0
    for raw in text.split(whereSeparator: \.isNewline) {
      var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if let tag = value.wholeMatch(of: #/\[offset:([+-]?[0-9]+)\]/#) {
        offset = (Double(tag.1) ?? 0) / 1000
        continue
      }
      if value.wholeMatch(of: #/\[[a-zA-Z]+:.*\]/#) != nil { continue }
      var times = [Double]()
      while let stamp = value.prefixMatch(of: #/\[([0-9]{1,3}):([0-9]{2}(?:\.[0-9]{1,3})?)\]/#),
        let minutes = Double(stamp.1), let seconds = Double(stamp.2), seconds < 60 {
        times.append(minutes * 60 + seconds)
        value.removeSubrange(stamp.range)
      }
      value = value.trimmingCharacters(in: .whitespaces)
      guard !value.isEmpty else { continue }
      if times.isEmpty { plain.append(Line(time: nil, text: value)) }
      for time in times { stamped.append(Line(time: time, text: value)) }
    }
    lines = stamped.isEmpty ? plain : stamped.sorted { $0.time! < $1.time! }.map {
      Line(time: $0.time! - offset, text: $0.text)
    }
    if lines.isEmpty { return nil }
  }

  func active(at position: Double) -> Int? {
    guard timed else { return nil }
    return lines.lastIndex { ($0.time ?? .infinity) <= position }
  }

  static var folder: URL {
    FileManager.default.homeDirectoryForCurrentUser.appending(path: "Music/ClipFlow/Lyrics")
  }

  static func local(artist: String, title: String, directory: URL = folder) -> TrackLyrics? {
    let name = [artist, title].filter { !$0.isEmpty }.joined(separator: " - ")
      .replacingOccurrences(of: "/", with: "_")
    for ext in ["lrc", "txt"] {
      let url = directory.appending(component: name + "." + ext)
      guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]),
            info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) <= 512_000,
            let text = try? String(contentsOf: url, encoding: .utf8),
            let lyrics = TrackLyrics(text) else { continue }
      return lyrics
    }
    return nil
  }
}

struct LyricsPanel: View {
  let lyrics: TrackLyrics
  let position: Double
  let playing: Bool
  let accent: Color
  @State private var sampledAt = Date()
  @Environment(\.accessibilityReduceMotion) private var reduce

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Label("notch_lyrics", systemImage: "quote.opening").font(.caption.bold())
        .foregroundStyle(.secondary)
      TimelineView(.animation(minimumInterval: 0.2, paused: !lyrics.timed || !playing)) { clock in
        let elapsed = playing ? min(3, max(0, clock.date.timeIntervalSince(sampledAt))) : 0
        let current = lyrics.active(at: position + elapsed)
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 7) {
              ForEach(lyrics.lines.indices, id: \.self) { index in
                let highlight = current == index
                Text(verbatim: lyrics.lines[index].text)
                  .font(.system(size: 14, weight: highlight ? .bold : .medium, design: .rounded))
                  .foregroundStyle(highlight || !lyrics.timed ? Color.primary : .primary.opacity(0.65))
                  .fixedSize(horizontal: false, vertical: true)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.vertical, 3).padding(.horizontal, 6)
                  .background(accent.opacity(highlight ? 0.24 : 0), in: RoundedRectangle(cornerRadius: 7))
                  .id(index)
              }
            }
          }
          .onChange(of: current, initial: true) { previous, line in
            withAnimation(reduce || previous == line ? nil : .smooth(duration: 0.32)) {
              proxy.scrollTo(line ?? 0, anchor: .center)
            }
          }
        }
      }
    }.padding(11).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.09)))
      .onChange(of: position) { sampledAt = Date() }
      .onChange(of: playing) { sampledAt = Date() }
  }
}

// Only text is requested, and only while the playback tab is visible.
struct LyricsQuery: Hashable, Sendable {
  let title: String
  let artist: String
  let album: String
  let duration: Double

  var request: URLRequest? {
    guard !title.isEmpty, !artist.isEmpty, duration > 0, duration.isFinite,
          title.utf8.count <= 500, artist.utf8.count <= 500 else { return nil }
    var parts = URLComponents(string: "https://lrclib.net/api/search")!
    parts.queryItems = [URLQueryItem(name: "track_name", value: title),
                        URLQueryItem(name: "artist_name", value: artist)]
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let url = parts.url else { return nil }
    var request = URLRequest(url: url, timeoutInterval: 7)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("ClipFlow/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "macOS")",
                     forHTTPHeaderField: "User-Agent")
    return request
  }

  private struct Match: Decodable {
    let trackName: String
    let artistName: String
    let albumName: String?
    let duration: Double
    let instrumental: Bool?
    let syncedLyrics: String?
    let plainLyrics: String?
  }

  // A single incomplete record (notably a null duration) must not discard the other tracks.
  private struct SearchEntry: Decodable {
    let match: Match?
    init(from decoder: Decoder) throws { match = try? Match(from: decoder) }
  }

  func bestMatch(in data: Data) throws -> TrackLyrics? {
    let results = try JSONDecoder().decode([SearchEntry].self, from: data).compactMap(\.match)
    func normalized(_ name: String) -> String {
      name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    var best: TrackLyrics?
    var score = -Double.infinity
    for result in results where result.instrumental != true {
      let difference = abs(result.duration - duration)
      guard difference <= 3, normalized(result.trackName) == normalized(title),
            normalized(result.artistName) == normalized(artist),
            let candidate = result.syncedLyrics.flatMap(TrackLyrics.init)
              ?? result.plainLyrics.flatMap(TrackLyrics.init) else { continue }
      let sameAlbum = !album.isEmpty && normalized(result.albumName ?? "") == normalized(album)
      let rank = (candidate.timed ? 10.0 : 0) + (sameAlbum ? 4.0 : 0) - difference
      if rank > score { score = rank; best = candidate }
    }
    return best
  }
}

actor LyricsLookup {
  static let shared = LyricsLookup()
  private let session: URLSession
  private var last: (query: LyricsQuery, value: TrackLyrics?, expires: Date)?

  init(session: URLSession = URLSession(configuration: .ephemeral)) { self.session = session }

  func find(_ query: LyricsQuery, refresh: Bool = false) async throws -> TrackLyrics? {
    if !refresh, let last, last.query == query, last.expires > Date() { return last.value }
    guard let request = query.request else { return nil }
    let (data, response) = try await session.data(for: request)
    try Task.checkCancellation()
    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_000_000 else {
      throw URLError(.badServerResponse)
    }
    let result = try query.bestMatch(in: data)
    last = (query, result, Date().addingTimeInterval(result == nil ? 60 : 1800))
    return result
  }
}

// YouTube Music Desktop (th-ch) exposes an optional, authenticated loopback API.
private final class LocalMusicSession: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask,
                  willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest,
                  completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

actor DesktopMusic {
  static let shared = DesktopMusic()
  private let account = "youtubeMusic.local"
  private var token: String?
  private let session = URLSession(configuration: .ephemeral, delegate: LocalMusicSession(), delegateQueue: nil)

  static func endpoint(_ action: Media.Action) -> (String, Double?)? {
    switch action {
    case .toggle: return ("toggle-play", nil)
    case .next: return ("next", nil)
    case .previous: return ("previous", nil)
    case .seek(let seconds) where seconds.isFinite && seconds >= 0: return ("seek-to", seconds)
    default: return nil
    }
  }

  private func send(_ route: String, seconds: Double? = nil) async throws -> Data {
    let pairing = route == "auth"
    let path = pairing ? "auth/ClipFlow" : "api/v1/" + route
    let url = URL(string: "http://127.0.0.1:26538/" + path)!
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                             timeoutInterval: pairing ? 45 : 1.5)
    request.httpMethod = route == "song" ? "GET" : "POST"
    if !pairing {
      if token == nil { token = try Keyring.get(account) }
      guard let token, !token.isEmpty else { throw URLError(.userAuthenticationRequired) }
      request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    }
    if let seconds {
      request.httpBody = try JSONEncoder().encode(["seconds": seconds])
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
    else { throw URLError(.badServerResponse) }
    return data
  }

  func connect() async throws {
    struct Access: Decodable { let accessToken: String }
    guard MediaApp.youtubeMusic.running else { throw URLError(.cannotConnectToHost) }
    let data = try await send("auth")
    let access = try JSONDecoder().decode(Access.self, from: data)
    guard !access.accessToken.isEmpty else { throw URLError(.userAuthenticationRequired) }
    try Keyring.set(access.accessToken, account: account)
    token = access.accessToken
  }

  func track() async throws -> MediaState? {
    MediaState(app: .youtubeMusic, data: try await send("song"))
  }

  func perform(_ action: Media.Action) async throws {
    guard let (route, seconds) = Self.endpoint(action) else { throw URLError(.unsupportedURL) }
    _ = try await send(route, seconds: seconds)
  }
}

enum BrowserMedia {
  // Only fixed player operations are sent to matching YouTube tabs. No title,
  // artist, page-supplied script or arbitrary URL is interpolated into commands.
  static func javascript(action: Media.Action? = nil, videoID: String? = nil) -> String? {
    let operation: String
    if let action {
      guard let videoID, videoID.wholeMatch(of: #/[A-Za-z0-9_-]{11}/#) != nil else { return nil }
      let command: String
      switch action {
      case .toggle: command = "if (v.paused) v.play(); else v.pause();"
      case .next, .previous:
        let next: Bool
        if case .next = action { next = true } else { next = false }
        let selector = next ? ".next-button" : ".previous-button"
        let method = next ? "nextVideo" : "previousVideo"
        command = """
          if (music) {
            const b = document.querySelector('ytmusic-player-bar \(selector)');
            if (!b || b.disabled) return ''; b.click();
          } else {
            const p = document.getElementById('movie_player');
            if (!p || !p.\(method)) return ''; p.\(method)();
          }
          """
      case .seek(let seconds) where seconds.isFinite && seconds >= 0:
        command = "v.currentTime = \(seconds);"
      default: return nil
      }
      operation = "if (id !== '\(videoID)') return ''; " + command + " return 'ok';"
    } else {
      operation = """
        const m = navigator.mediaSession?.metadata;
        const title = m?.title || document.title.replace(/ - YouTube( Music)?$/, '');
        return JSON.stringify({title, artist:m?.artist || '', album:m?.album || '',
          videoId:id, service:music ? 'YouTube Music' : 'YouTube', isPaused:v.paused,
          songDuration:Number.isFinite(v.duration) ? v.duration : 0, elapsedSeconds:v.currentTime});
        """
    }
    return """
      (() => {
        const music = location.hostname === 'music.youtube.com';
        if (location.protocol !== 'https:' || (!music && location.hostname !== 'www.youtube.com')
            || location.pathname !== '/watch') return '';
        const id = new URL(location.href).searchParams.get('v');
        const v = document.querySelector('video.html5-main-video') || document.querySelector('video');
        if (!id || !v || v.ended || v.readyState < 1) return '';
        \(operation)
      })()
      """
  }

  static func script(_ app: MediaApp, action: Media.Action? = nil, videoID: String? = nil) -> String? {
    guard app.browser, let js = javascript(action: action, videoID: videoID) else { return nil }
    let code = js.replacingOccurrences(of: "\n", with: " ")
    let execute = app == .safari ? "do JavaScript jsCode in playerTab" : "execute playerTab javascript jsCode"
    let result = action == nil ? "if answer is not \"\" then set end of matchesFound to answer" : "if answer is \"ok\" then return {\"ok\"}"
    return """
      set jsCode to "\(code)"
      set matchesFound to {}
      with timeout of 2 seconds
        tell application id "\(app.bundleID)"
          repeat with w in windows
            try
              set playerTabs to (every tab of w whose URL starts with "https://www.youtube.com/watch?" or URL starts with "https://music.youtube.com/watch?")
              repeat with playerTab in playerTabs
                try
                  set answer to \(execute)
                  \(result)
                end try
              end repeat
            end try
          end repeat
        end tell
      end timeout
      return matchesFound
      """
  }

  private static func run(_ source: String?) -> [String] {
    guard let source, let command = NSAppleScript(source: source) else { return [] }
    var error: NSDictionary?
    let list = command.executeAndReturnError(&error)
    guard error == nil, list.numberOfItems > 0 else { return [] }
    return (1...list.numberOfItems).compactMap { list.atIndex($0)?.stringValue }
  }

  static func read(_ app: MediaApp) -> MediaState? {
    let tracks = run(script(app)).compactMap { MediaState(app: app, data: Data($0.utf8)) }
    return tracks.first(where: \.playing) ?? tracks.first
  }

  static func control(_ media: MediaState, action: Media.Action) -> Bool {
    run(script(media.app, action: action, videoID: media.videoID)).first == "ok"
  }
}
