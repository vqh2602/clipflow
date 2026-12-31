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

struct RemoteImagePreview: View {
  let picture: NetworkPicture
  let copy: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var zoom = 1.0
  @State private var full: CGImage?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("image_link", systemImage: "photo").font(.headline)
        Spacer()
        Button("copy", action: copy)
        Button("close") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      let image = full ?? picture.thumbnail
      ZoomablePicture(image: NSImage(cgImage: image, size: .zero), zoom: $zoom)
      HStack {
        Text("\(picture.width) × \(picture.height) px · " + FileSummary.size(Int64(picture.size)))
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        PictureZoomControls(zoom: $zoom)
      }
    }.padding(20).frame(width: 740, height: 550)
      .task {
        let rendered = await Task.detached(priority: .userInitiated) {
          picture.previewImage()
        }.value
        if !Task.isCancelled { full = rendered }
      }
  }
}
