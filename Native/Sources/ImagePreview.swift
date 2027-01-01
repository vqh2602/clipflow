import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct PictureMetadata {
  let width: Int
  let height: Int
  let bytes: Int
  let type: UTType?

  init?(_ data: Data) {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0
    else { return nil }
    let swapped = (5...8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1)
    self.width = swapped ? height : width
    self.height = swapped ? width : height
    bytes = data.count
    type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
  }

  var display: String { "\(width) × \(height) px · " + FileSummary.size(Int64(bytes)) }

  static func pngFromTIFF(_ data: Data) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          CGImageSourceGetCount(source) == 1 else { return nil }
    return firstFramePNG(source)
  }

  static func firstFramePNG(_ data: Data) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          CGImageSourceGetCount(source) > 0 else { return nil }
    return firstFramePNG(source)
  }

  private static func firstFramePNG(_ source: CGImageSource) -> Data? {
    let png = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        png, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImageFromSource(destination, source, 0, nil)
    return CGImageDestinationFinalize(destination) ? png as Data : nil
  }
}

struct ZoomablePicture: View {
  let image: NSImage
  @Binding var zoom: Double
  @GestureState private var pinch = 1.0

  static func clamped(_ zoom: Double) -> Double { min(6, max(0.5, zoom)) }

  static func canvas(image: CGSize, viewport: CGSize, zoom: Double) -> CGSize {
    guard image.width > 0, image.height > 0 else { return .zero }
    let fit = min(viewport.width / image.width, viewport.height / image.height)
    let scale = fit * clamped(zoom)
    return CGSize(width: image.width * scale, height: image.height * scale)
  }

  var body: some View {
    GeometryReader { geometry in
      let viewport = geometry.size
      let size = Self.canvas(image: image.size, viewport: viewport, zoom: zoom * pinch)
      ScrollView([.horizontal, .vertical]) {
        Image(nsImage: image).resizable()
          .frame(width: size.width, height: size.height)
          .frame(minWidth: viewport.width, minHeight: viewport.height)
          .contentShape(Rectangle())
          .onTapGesture(count: 2) { zoom = zoom == 1 ? 2.5 : 1 }
      }
      .defaultScrollAnchor(.center)
      .simultaneousGesture(
        MagnifyGesture()
          .updating($pinch) { value, state, _ in state = value.magnification }
          .onEnded { value in zoom = Self.clamped(zoom * value.magnification) }
      )
    }.background(.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
      .clipShape(RoundedRectangle(cornerRadius: 10))
      .accessibilityLabel(Text("image"))
  }
}

struct PictureZoomControls: View {
  @Binding var zoom: Double

  var body: some View {
    HStack(spacing: 8) {
      Button {
        zoom = 1
      } label: {
        Image(systemName: "arrow.counterclockwise")
      }.help("image_fit").accessibilityLabel(Text("image_fit"))
      Slider(value: $zoom, in: 0.5...6)
        .frame(width: 135).accessibilityLabel(Text("image_zoom"))
      Text(zoom, format: .percent.precision(.fractionLength(0)))
        .monospacedDigit().frame(minWidth: 42, alignment: .trailing)
    }.controlSize(.small)
  }
}

// A document-style window lets the preview resize independently of the history
// window, including when opened from Quick Paste or Touch Notch.
@MainActor final class PictureWindow: NSWindowController, NSWindowDelegate {
  private static var current: PictureWindow?

  static func initialFrame(in screen: CGRect) -> CGRect {
    let width = min(screen.width, max(520, screen.width * 0.86))
    let height = min(screen.height, max(340, screen.height * 0.88))
    return CGRect(x: screen.midX - width / 2, y: screen.midY - height / 2,
                  width: width, height: height).integral.intersection(screen)
  }

  static func show(item: Clip, store: Store, remote: NetworkPicture? = nil) {
    let image: NSImage
    let info: String
    if let remote {
      image = NSImage(cgImage: remote.thumbnail, size: .zero)
      info = "\(remote.width) × \(remote.height) px · " + FileSummary.size(Int64(remote.size))
    } else if let data = item.image, let original = NSImage(data: data) {
      image = original
      info = PictureMetadata(data)?.display ?? ""
    } else {
      store.showNotice(AppLanguage.text("image_not_found"))
      return
    }
    let controller = current ?? PictureWindow()
    current = controller
    guard let window = controller.window else { return }
    window.title = AppLanguage.text(remote == nil ? "image" : "image_link")
    let viewer = PictureViewer(image: image, remote: remote, metadata: info,
      caption: item.content == "Image" ? "" : item.content, note: item.note,
      fullScreen: window.styleMask.contains(.fullScreen),
      copy: { [weak store] in store?.copy(item) },
      toggle: { [weak window] in window?.toggleFullScreen(nil) },
      close: { [weak window] in window?.performClose(nil) })
    let host = NSHostingView(rootView: viewer.modifier(Appearance()))
    host.sizingOptions = []
    window.contentView = host
    NSApp.activate(ignoringOtherApps: true)
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
  }

  init() {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    super.init(window: window)
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.fullScreenPrimary]
    window.tabbingMode = .disallowed
    window.contentMinSize = NSSize(width: 480, height: 300)
    let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    if let screen {
      window.setFrame(Self.initialFrame(in: screen.visibleFrame), display: false)
    }
    window.setFrameAutosaveName("ClipFlowPictureViewer")
  }

  required init?(coder: NSCoder) { nil }

  func windowWillClose(_ notification: Notification) {
    if Self.current === self { Self.current = nil }
  }
}

private struct PictureViewer: View {
  let image: NSImage
  let remote: NetworkPicture?
  let metadata: String
  let caption: String
  let note: String
  @State var fullScreen: Bool
  let copy: () -> Void
  let toggle: () -> Void
  let close: () -> Void
  @State private var full: NSImage?
  @State private var zoom = 1.0
  @State private var hoveringControls = false
  @State private var details = false

  var body: some View {
    VStack(spacing: 0) {
      ZoomablePicture(image: full ?? image, zoom: $zoom)
        .background(fullScreen ? Color.black : .clear)
        .overlay(alignment: .bottom) {
          if fullScreen {
            Color.clear.frame(height: 64)
              .overlay {
                controls.frame(maxWidth: 660)
                  .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                  .opacity(hoveringControls || details ? 1 : 0)
                  .allowsHitTesting(hoveringControls || details)
              }
              .contentShape(.interaction, Rectangle())
              .onHover { hoveringControls = $0 }
          }
        }
      if !fullScreen {
        Divider()
        controls
      }
    }
    .onExitCommand { if fullScreen { toggle() } else { close() } }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { event in
      if (event.object as? NSWindow)?.delegate is PictureWindow {
        fullScreen = true
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { event in
      if (event.object as? NSWindow)?.delegate is PictureWindow {
        fullScreen = false
        hoveringControls = false
      }
    }
    .task {
      guard let remote else { return }
      let rendered = await Task.detached(priority: .userInitiated) { remote.previewImage() }.value
      if let rendered, !Task.isCancelled { full = NSImage(cgImage: rendered, size: .zero) }
    }
  }

  private var controls: some View {
    HStack(spacing: 12) {
      ViewThatFits(in: .horizontal) {
        Text(verbatim: metadata).font(.caption).foregroundStyle(.secondary).fixedSize()
        EmptyView()
      }
      Spacer(minLength: 0)
      PictureZoomControls(zoom: $zoom)
      if !caption.isEmpty || !note.isEmpty {
        Button("details", systemImage: "info.circle") { details.toggle() }
          .labelStyle(.iconOnly).help("details")
          .popover(isPresented: $details) {
            ScrollView {
              VStack(alignment: .leading, spacing: 10) {
                if !caption.isEmpty { Text(verbatim: caption) }
                if !note.isEmpty {
                  Label("note", systemImage: "note.text").font(.headline)
                  Text(verbatim: note)
                }
              }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }.padding().frame(width: 380, height: 200)
          }
      }
      Button("copy", systemImage: "doc.on.doc", action: copy)
        .labelStyle(.iconOnly).help("copy")
      Button(action: toggle) {
        Image(systemName: fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
      }.help("picture_fullscreen").accessibilityLabel(Text("picture_fullscreen"))
    }.padding(.horizontal, 14).padding(.vertical, 10)
  }
}
