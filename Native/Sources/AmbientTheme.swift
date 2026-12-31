import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

enum AmbientTheme: String, CaseIterable, Identifiable {
  case none, snow, forest, sunset, city, sea, cafe = "rain", gold, cosmos, custom
  var id: Self { self }
  var title: LocalizedStringKey { LocalizedStringKey("scene_" + rawValue) }

  func url(_ ext: String, custom: String) -> URL? {
    switch self {
    case .none: return nil
    case .custom:
      guard let id = UUID(uuidString: custom) else { return nil }
      return WallpaperImport.directory.appending(path: id.uuidString).appendingPathExtension(ext)
    default:
      return Bundle.main.url(forResource: self == .cafe ? "cafe" : rawValue, withExtension: ext,
                             subdirectory: "Wallpapers")
    }
  }
}

enum WallpaperImport {
  static let directory = URL.applicationSupportDirectory.appending(path: "com.clipflow.native/Wallpapers")

  // A local video-only composition prevents audio playback and keeps the original untouched.
  static func convert(_ source: URL, into folder: URL = directory) async throws -> String {
    let access = source.startAccessingSecurityScopedResource()
    defer { if access { source.stopAccessingSecurityScopedResource() } }
    let asset = AVURLAsset(url: source)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let range = try await track.load(.timeRange)
    guard range.duration.seconds.isFinite, range.duration.seconds > 0 else { throw CocoaError(.fileReadCorruptFile) }
    let composition = AVMutableComposition()
    guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
    else { throw CocoaError(.fileReadUnknown) }
    try video.insertTimeRange(range, of: track, at: .zero)
    let transform = try await track.load(.preferredTransform)
    let bounds = CGRect(origin: .zero, size: try await track.load(.naturalSize)).applying(transform)
    let factor = min(1, 1280 / max(bounds.width, bounds.height))
    let render = AVMutableVideoComposition()
    render.renderSize = CGSize(width: max(2, floor(bounds.width * factor / 2) * 2),
                              height: max(2, floor(bounds.height * factor / 2) * 2))
    render.frameDuration = CMTime(value: 1, timescale: 24)
    let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: video)
    layer.setTransform(transform.concatenating(.init(translationX: -bounds.minX, y: -bounds.minY))
      .concatenating(.init(scaleX: factor, y: factor)), at: .zero)
    let instruction = AVMutableVideoCompositionInstruction()
    instruction.timeRange = CMTimeRange(start: .zero, duration: range.duration)
    instruction.layerInstructions = [layer]
    render.instructions = [instruction]
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let id = UUID().uuidString
    let movie = folder.appending(path: id + ".mp4")
    let poster = folder.appending(path: id + ".jpg")
    do {
      guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHEVCHighestQuality)
      else { throw CocoaError(.fileWriteUnknown) }
      export.videoComposition = render
      export.outputURL = movie
      export.outputFileType = .mp4
      await export.export()
      guard export.status == .completed else { throw export.error ?? CocoaError(.fileWriteUnknown) }
      let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
      generator.appliesPreferredTrackTransform = true
      let frame = try await generator.image(at: .zero).image
      guard let jpeg = NSBitmapImageRep(cgImage: frame).representation(using: .jpeg, properties: [.compressionFactor: 0.84])
      else { throw CocoaError(.fileWriteUnknown) }
      try jpeg.write(to: poster, options: .atomic)
      return id
    } catch {
      try? FileManager.default.removeItem(at: movie)
      try? FileManager.default.removeItem(at: poster)
      throw error
    }
  }
}

struct SceneSettings: View {
  @AppStorage("ambientTheme") private var theme = AmbientTheme.none
  @AppStorage("ambientAnimated") private var animated = true
  @AppStorage("ambientCustom") private var custom = ""
  @AppStorage("ambientOpacity") private var opacity = 75.0
  @AppStorage("ambientBrightness") private var brightness = 0.0
  @AppStorage("ambientBlur") private var blur = 0.0
  @AppStorage("ambientSpeed") private var speed = 1.0
  @AppStorage("glassMotion") private var motion = GlassStyle.Motion.smooth
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.colorSchemeContrast) private var contrast
  @State private var busy = false
  @State private var failed = false

  var body: some View {
    Section("scene_theme") {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 9)], spacing: 10) {
        ForEach(AmbientTheme.allCases) { option in
          let active = option == theme
          Button {
            if option == .custom && !hasCustom { choose() }
            else { theme = option }
          } label: {
            VStack(spacing: 5) {
              WallpaperPoster(scene: option, custom: custom)
                .frame(height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay {
                  if active {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.9), lineWidth: 2)
                    Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                      .foregroundStyle(.white, .black.opacity(0.72)).padding(5)
                      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                  }
                }
              Text(option.title).font(.caption).fontWeight(active ? .bold : .regular)
                .lineLimit(1).minimumScaleFactor(0.8)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain)
            .waterBounce(active, enabled: motion == .spring && active, amount: 0.10)
            .accessibilityLabel(Text(option.title)).accessibilityAddTraits(active ? .isSelected : [])
        }
      }.padding(.vertical, 4).disabled(busy)
      if busy {
        HStack { ProgressView().controlSize(.small); Text("scene_import") }
      } else if theme == .custom {
        Button("scene_choose", action: choose)
      }
      if failed { Text("scene_error").foregroundStyle(.red).font(.caption) }
      if theme != .none {
        if solid || contrast == .increased {
          Text("glass_accessibility").font(.caption).foregroundStyle(.secondary)
        } else {
          Toggle("scene_animated", isOn: $animated).disabled(reduce || motion == .off)
          if animated && !reduce && motion != .off {
            Picker("scene_speed", selection: $speed) {
              ForEach([0.5, 0.75, 1.0, 1.25], id: \.self) { rate in
                Text(rate.formatted() + "×").tag(rate)
              }
            }.pickerStyle(.segmented)
          }
          adjustment("scene_opacity", $opacity, 10...100, "%")
          adjustment("scene_brightness", $brightness, -40...40, "%")
          adjustment("scene_blur", $blur, 0...20, " pt")
        }
      }
    }
  }

  private func adjustment(_ label: LocalizedStringKey, _ binding: Binding<Double>,
                          _ range: ClosedRange<Double>, _ suffix: String) -> some View {
    LabeledContent(label) {
      Slider(value: binding, in: range, step: 1).frame(maxWidth: 210).accessibilityLabel(Text(label))
      Text(String(Int(binding.wrappedValue)) + suffix).monospacedDigit().frame(width: 52, alignment: .trailing)
    }
  }

  private var hasCustom: Bool {
    guard let url = AmbientTheme.custom.url("mp4", custom: custom) else { return false }
    return FileManager.default.fileExists(atPath: url.path)
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.movie]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let source = panel.url else { return }
    busy = true
    failed = false
    Task { @MainActor in
      defer { busy = false }
      do {
        let old = custom
        custom = try await WallpaperImport.convert(source)
        theme = .custom
        for ext in ["mp4", "jpg"] {
          if let file = AmbientTheme.custom.url(ext, custom: old), file != source {
            try? FileManager.default.removeItem(at: file)
          }
        }
      } catch { failed = true }
    }
  }
}

private struct WallpaperPoster: View {
  let scene: AmbientTheme
  let custom: String
  @MainActor private static let cache: NSCache<NSURL, NSImage> = {
    let cache = NSCache<NSURL, NSImage>()
    cache.countLimit = 10
    return cache
  }()

  private func poster(_ url: URL) -> NSImage? {
    if let image = Self.cache.object(forKey: url as NSURL) { return image }
    guard let image = NSImage(contentsOf: url) else { return nil }
    Self.cache.setObject(image, forKey: url as NSURL)
    return image
  }

  var body: some View {
    Color.secondary.opacity(0.14).overlay {
      if let url = scene.url("jpg", custom: custom), let image = poster(url) {
        Image(nsImage: image).resizable().scaledToFill()
      } else {
        Image(systemName: scene == .none ? "circle.slash" : "plus.circle").font(.title2)
      }
    }.clipped()
  }
}
// Scale only the presentation, never the layout. A short squeeze initiates
// a damped oscillation. Reciprocal scales keep the apparent area constant.
struct WaterPulse: ViewModifier {
  let trigger: Bool
  let enabled: Bool
  let amount: CGFloat
  let anchor: UnitPoint
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var impulse = 0

  nonisolated static func scale(_ value: CGFloat) -> CGSize {
    let height = max(0.7, 1 - value)
    return CGSize(width: 1 / height, height: height)
  }

  func body(content: Content) -> some View {
    let animate = enabled && !reduce
    return content.keyframeAnimator(initialValue: CGFloat.zero, trigger: impulse) { view, value in
      view.scaleEffect(Self.scale(animate ? value : 0), anchor: anchor)
    } keyframes: { _ in
      CubicKeyframe(amount, duration: 0.085)
      CubicKeyframe(-amount * 0.62, duration: 0.125)
      CubicKeyframe(amount * 0.32, duration: 0.115)
      CubicKeyframe(-amount * 0.13, duration: 0.11)
      CubicKeyframe(0, duration: 0.12)
    }
    .onChange(of: trigger) { _, active in
      if active && enabled && !reduce { impulse &+= 1 }
    }
  }
}

extension View {
  func waterBounce(_ trigger: Bool, enabled: Bool, amount: CGFloat = 0.05,
                   anchor: UnitPoint = .center) -> some View {
    modifier(WaterPulse(trigger: trigger, enabled: enabled, amount: amount, anchor: anchor))
  }
}

struct AmbientBackdrop: View {
  @Environment(\.clipboardGlass) private var style
  @Environment(\.colorScheme) private var scheme
  @AppStorage("ambientCustom") private var custom = ""
  @AppStorage("ambientOpacity") private var opacity = 75.0
  @AppStorage("ambientBrightness") private var brightness = 0.0
  @AppStorage("ambientBlur") private var blur = 0.0
  @AppStorage("ambientSpeed") private var speed = 1.0
  var notch = false

  var body: some View {
    if let url = style.scene.url("mp4", custom: custom) {
      let moving = style.animateScene && style.motion != .off
      WallpaperPoster(scene: style.scene, custom: custom)
        .blur(radius: blur, opaque: true)
        .overlay {
          if moving { MovieSurface(url: url, rate: Float(speed), blur: blur) }
        }
        .overlay((brightness < 0 ? Color.black : .white).opacity(abs(brightness) / 100))
        .opacity(opacity / 100 * (notch ? 0.65 : scheme == .dark ? 1 : 0.82))
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
  }
}

// All visible surfaces share a single timeline and decoder. Only visible views
// retain the loop, so closing the last surface releases its playback queue.
@MainActor final class WallpaperLoop {
  private static weak var current: WallpaperLoop?
  let url: URL
  let player = AVQueuePlayer()
  private let loop: AVPlayerLooper

  private init(_ url: URL) {
    self.url = url
    player.isMuted = true
    player.preventsDisplaySleepDuringVideoPlayback = false
    player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
  }

  static func acquire(_ url: URL, rate: Float) -> WallpaperLoop {
    let session = current.flatMap { $0.url == url ? $0 : nil } ?? WallpaperLoop(url)
    current = session
    if session.player.rate != rate {
      session.player.defaultRate = rate
      session.player.rate = rate
    }
    return session
  }
}

private struct MovieSurface: NSViewRepresentable {
  let url: URL
  let rate: Float
  let blur: Double
  func makeNSView(context: Context) -> WallpaperView { WallpaperView() }
  func updateNSView(_ view: WallpaperView, context: Context) {
    view.configure(url: url, rate: rate, blur: blur)
  }
  static func dismantleNSView(_ view: WallpaperView, coordinator: ()) { view.stop() }
}

final class WallpaperView: NSView {
  private let video = AVPlayerLayer()
  private var url: URL?
  private var speed: Float = 1
  private var radius: CGFloat = 0
  private(set) var session: WallpaperLoop?

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = true
    video.videoGravity = .resizeAspectFill
    layer?.addSublayer(video)
  }
  required init?(coder: NSCoder) { nil }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    video.frame = bounds.insetBy(dx: -2 * radius, dy: -2 * radius)
    CATransaction.commit()
  }

  func configure(url: URL, rate: Float, blur: Double) {
    self.url = url
    speed = min(1.25, max(0.5, rate))
    if radius != blur {
      radius = blur
      video.filters = blur > 0 ? [CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: blur])].compactMap { $0 } : nil
      needsLayout = true
    }
    refresh()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    let center = NotificationCenter.default
    center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
    if let window {
      center.addObserver(self, selector: #selector(refresh), name: NSWindow.didChangeOcclusionStateNotification, object: window)
    }
    refresh()
  }
  override func viewDidHide() { super.viewDidHide(); stop() }
  override func viewDidUnhide() { super.viewDidUnhide(); refresh() }

  @objc private func refresh() {
    guard let url, let window, window.occlusionState.contains(.visible),
          !isHiddenOrHasHiddenAncestor, !window.isMiniaturized else { stop(); return }
    let active = WallpaperLoop.acquire(url, rate: speed)
    if session !== active {
      session = active
      video.player = active.player
    }
  }

  func stop() {
    video.player = nil
    session = nil
  }
}
