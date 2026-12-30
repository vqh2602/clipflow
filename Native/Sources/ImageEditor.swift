import CoreImage
import SwiftUI
import UniformTypeIdentifiers

enum PictureTool: String, CaseIterable {
  case select, move, pen, highlight, number, text, blur, rectangle, ellipse, arrow

  var title: LocalizedStringKey {
    self == .text ? "text" : LocalizedStringKey("image_editor_" + rawValue)
  }

  var icon: String {
    switch self {
    case .select: "cursorarrow"
    case .move: "hand.draw"
    case .pen: "pencil.tip"
    case .highlight: "highlighter"
    case .number: "number.circle"
    case .text: "textformat"
    case .blur: "drop"
    case .rectangle: "rectangle"
    case .ellipse: "oval"
    case .arrow: "arrow.up.right"
    }
  }

  var isStroke: Bool { self == .pen || self == .highlight }
}

struct PictureMark {
  var tool: PictureTool
  var points: [CGPoint]
  var color: CGColor
  var width: CGFloat
  var text = ""

  var start: CGPoint { points[0] }
  var end: CGPoint { points[points.count - 1] }
  var region: CGRect {
    CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y),
      width: abs(end.x - start.x), height: abs(end.y - start.y))
  }

  func textRect(in size: CGSize) -> CGRect {
    let width = max(1, size.width - start.x)
    let rect = (text as NSString).boundingRect(
      with: CGSize(width: width, height: 110), options: [.usesLineFragmentOrigin],
      attributes: textStyle)
    return CGRect(origin: start, size: CGSize(width: ceil(rect.width), height: ceil(rect.height)))
  }

  var textStyle: [NSAttributedString.Key: Any] {
    let badge = tool == .number
    return [
      .font: NSFont.systemFont(ofSize: badge ? 16 : 22, weight: badge ? .bold : .semibold),
      .foregroundColor: badge ? NSColor.white : NSColor(cgColor: color) ?? .red,
    ]
  }

  func bounds(in size: CGSize) -> CGRect {
    switch tool {
    case .text: return textRect(in: size)
    case .number: return CGRect(x: start.x - 15, y: start.y - 15, width: 30, height: 30)
    case .pen, .highlight:
      var bounds = CGRect.null
      for point in points { bounds = bounds.union(CGRect(origin: point, size: .zero)) }
      return bounds.insetBy(dx: -width / 2, dy: -width / 2)
    case .arrow: return region.insetBy(dx: -12, dy: -12)
    default: return region
    }
  }

  func translated(by delta: CGSize, in size: CGSize) -> Self {
    let bounds = bounds(in: size)
    let dx = min(max(delta.width, min(0, -bounds.minX)), max(0, size.width - bounds.maxX))
    let dy = min(max(delta.height, min(0, -bounds.minY)), max(0, size.height - bounds.maxY))
    var mark = self
    mark.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    return mark
  }
}

struct PictureCanvas {
  let image: CGImage
  let blurred: CGImage?
  let size: CGSize

  init?(_ data: Data) {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let metadata = PictureMetadata(data),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: max(metadata.width, metadata.height),
        ] as CFDictionary)
    else { return nil }
    self.image = image
    let scale = 700 / CGFloat(max(image.width, image.height))
    size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
    let blurScale = min(1, 512 / CGFloat(max(image.width, image.height)))
    let reduced = CIImage(cgImage: image).transformed(
      by: CGAffineTransform(scaleX: blurScale, y: blurScale))
    let effect = reduced.clampedToExtent()
      .applyingGaussianBlur(sigma: max(reduced.extent.width, reduced.extent.height) * 0.022)
    blurred = CIContext().createCGImage(effect, from: reduced.extent)
  }

  func pixelSize(turns: Int) -> CGSize {
    turns.isMultiple(of: 2)
      ? CGSize(width: image.width, height: image.height)
      : CGSize(width: image.height, height: image.width)
  }

  func transform(to output: CGSize, turns: Int) -> CGAffineTransform {
    let rotatedWidth = turns.isMultiple(of: 2) ? size.width : size.height
    let scale = output.width / rotatedWidth
    return CGAffineTransform(translationX: output.width / 2, y: output.height / 2)
      .rotated(by: CGFloat(turns) * .pi / 2)
      .scaledBy(x: scale, y: scale)
      .translatedBy(x: -size.width / 2, y: -size.height / 2)
  }

  func png(turns: Int, marks: [PictureMark]) -> Data? {
    let output = pixelSize(turns: turns)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: Int(output.width), height: Int(output.height), bitsPerComponent: 8,
        bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.translateBy(x: 0, y: output.height)
    context.scaleBy(x: 1, y: -1)
    draw(in: context, output: output, turns: turns, marks: marks)
    guard let rendered = context.makeImage() else { return nil }
    let data = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(destination, rendered, nil)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }

  func draw(in context: CGContext, output: CGSize, turns: Int, marks: [PictureMark], selected: Int? = nil) {
    context.saveGState()
    context.concatenate(transform(to: output, turns: turns))
    context.clip(to: CGRect(origin: .zero, size: size))
    drawImage(image, in: context)
    for mark in marks { draw(mark, in: context) }
    if let selected, marks.indices.contains(selected) {
      context.setStrokeColor(NSColor.controlAccentColor.cgColor)
      context.setLineWidth(1.5)
      context.setLineDash(phase: 0, lengths: [4, 3])
      context.stroke(marks[selected].bounds(in: size).insetBy(dx: -4, dy: -4))
    }
    context.restoreGState()
  }

  private func drawImage(_ image: CGImage, in context: CGContext) {
    context.saveGState()
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(origin: .zero, size: size))
    context.restoreGState()
  }

  private func draw(_ mark: PictureMark, in context: CGContext) {
    context.saveGState()
    defer { context.restoreGState() }
    context.setStrokeColor(mark.color)
    context.setFillColor(mark.color)
    context.setLineWidth(mark.width)
    context.setLineCap(.round)
    context.setLineJoin(.round)

    switch mark.tool {
    case .pen, .highlight:
      if mark.tool == .highlight { context.setAlpha(0.32) }
      if mark.points.count == 1 {
        let radius = mark.width / 2
        context.fillEllipse(
          in: CGRect(
            x: mark.start.x - radius, y: mark.start.y - radius, width: mark.width, height: mark.width))
      } else {
        context.addLines(between: mark.points)
        context.strokePath()
      }
    case .rectangle: context.stroke(mark.region)
    case .ellipse: context.strokeEllipse(in: mark.region)
    case .arrow:
      let angle = atan2(mark.end.y - mark.start.y, mark.end.x - mark.start.x)
      context.addLines(between: [mark.start, mark.end])
      for offset in [-0.55, 0.55] {
        let tip = CGPoint(
          x: mark.end.x - 16 * cos(angle + offset), y: mark.end.y - 16 * sin(angle + offset))
        context.addLines(between: [tip, mark.end])
      }
      context.strokePath()
    case .blur:
      if let blurred {
        context.clip(to: mark.region)
        context.setBlendMode(.copy)
        drawImage(blurred, in: context)
      }
    case .number, .text:
      let text = mark.text as NSString
      let style = mark.textStyle
      let previous = NSGraphicsContext.current
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
      defer { NSGraphicsContext.current = previous }
      if mark.tool == .number {
        context.fillEllipse(in: mark.bounds(in: size))
        let textSize = text.size(withAttributes: style)
        text.draw(
          at: CGPoint(x: mark.start.x - textSize.width / 2, y: mark.start.y - textSize.height / 2),
          withAttributes: style)
      } else {
        text.draw(with: mark.textRect(in: size), options: [.usesLineFragmentOrigin], attributes: style)
      }
    case .select, .move: break
    }
  }
}

struct ImageEditor: View {
  let original: Clip
  let note: Binding<String>?
  let save: (Clip, Data) -> Bool
  @Environment(\.dismiss) private var dismiss
  @State private var picture: PictureCanvas?
  @State private var loading = true
  @State private var saving = false
  @State private var failed = false
  @State private var turns = 0
  @State private var zoom = 1.0
  @GestureState private var pinch = 1.0
  @State private var tool: PictureTool = .move
  @State private var color = Color(red: 1, green: 59.0 / 255, blue: 48.0 / 255)
  @State private var width = 5.0
  @State private var marks: [PictureMark] = []
  @State private var undo: [[PictureMark]] = []
  @State private var redo: [[PictureMark]] = []
  @State private var draft: PictureMark?
  @State private var selected: Int?
  @State private var textPoint: CGPoint?
  @State private var enteringText = false
  @State private var caption = ""
  @State private var saveTask: Task<Void, Never>?

  init(item: Clip, note: Binding<String>? = nil, save: @escaping (Clip, Data) -> Bool) {
    original = item
    self.note = note
    self.save = save
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("edit_clipboard").font(.headline)
        Spacer()
        if picture != nil { PictureZoomControls(zoom: $zoom).disabled(saving) }
      }
      toolbar.disabled(picture == nil || saving)
      if let picture {
        surface(picture).disabled(saving)
      } else if loading {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ContentUnavailableView("image_not_found", systemImage: "photo.badge.exclamationmark")
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if let note {
        TextField("note", text: note, axis: .vertical).lineLimit(1...4).disabled(saving)
      }
      HStack {
        if failed {
          Text("clipboard_update_failed").foregroundStyle(.red)
        } else if let picture {
          let dimensions = picture.pixelSize(turns: turns)
          Text("\(Int(dimensions.width)) × \(Int(dimensions.height)) px").foregroundStyle(.secondary)
        }
        Spacer()
        if saving { ProgressView().controlSize(.small) }
        Button("cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
        Button("save") { saveImage() }.disabled(picture == nil || saving)
          .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
      }
    }.padding(16).frame(width: 850, height: 620)
      .task {
        let bytes = original.image
        let loaded = await Task.detached(priority: .userInitiated) { bytes.flatMap(PictureCanvas.init) }
          .value
        guard !Task.isCancelled else { return }
        picture = loaded
        loading = false
      }
      .onDisappear { saveTask?.cancel() }
      .alert("image_editor_add_text", isPresented: $enteringText) {
        TextField("image_editor_enter_text", text: $caption)
        Button("cancel", role: .cancel) {}
        Button("image_editor_add") {
          guard let textPoint else { return }
          let value = caption.trimmingCharacters(in: .whitespacesAndNewlines)
          if !value.isEmpty { append(mark(at: textPoint, text: value)) }
        }
      }
  }

  private var toolbar: some View {
    HStack(spacing: 5) {
      ForEach(PictureTool.allCases, id: \.self) { tool in
        icon(tool.title, tool.icon, active: self.tool == tool) {
          self.tool = tool
          draft = nil
          selected = nil
        }
      }
      Divider().frame(height: 18)
      ColorPicker("image_editor_choose_color", selection: $color, supportsOpacity: false)
        .labelsHidden().help("image_editor_choose_color")
      Slider(value: $width, in: 2...18).frame(width: 75)
        .accessibilityLabel(Text("image_editor_stroke_width"))
      Spacer()
      icon("image_editor_rotate_left", "rotate.left") { turns = (turns + 3) % 4 }
      icon("image_editor_rotate_right", "rotate.right") { turns = (turns + 1) % 4 }
      Divider().frame(height: 18)
      icon("delete", "trash") {
        guard let selected else { return }
        var next = marks
        next.remove(at: selected)
        commit(next)
        self.selected = nil
      }.disabled(selected == nil)
      icon("image_editor_undo", "arrow.uturn.backward") {
        guard let previous = undo.popLast() else { return }
        redo.append(marks)
        marks = previous
        selected = nil
      }.disabled(undo.isEmpty)
      icon("image_editor_redo", "arrow.uturn.forward") {
        guard let next = redo.popLast() else { return }
        undo.append(marks)
        marks = next
        selected = nil
      }.disabled(redo.isEmpty)
    }.controlSize(.small)
  }

  private func icon(
    _ title: LocalizedStringKey, _ symbol: String, active: Bool = false, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) { Label(title, systemImage: symbol).labelStyle(.iconOnly) }
      .buttonStyle(.bordered)
      .background(active ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
      .help(Text(title)).accessibilityLabel(Text(title))
  }

  private func surface(_ picture: PictureCanvas) -> some View {
    GeometryReader { geometry in
      let viewport = geometry.size
      let size = ZoomablePicture.canvas(
        image: picture.pixelSize(turns: turns), viewport: viewport,
        zoom: zoom * pinch)
      ScrollView([.horizontal, .vertical]) {
        Canvas { context, output in
          var visible = marks
          if let draft {
            if tool == .select, let selected { visible[selected] = draft } else { visible.append(draft) }
          }
          context.withCGContext {
            picture.draw(in: $0, output: output, turns: turns, marks: visible, selected: selected)
          }
        }.frame(width: size.width, height: size.height)
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0)
              .onChanged { track($0, picture: picture, output: size) }
              .onEnded { finish($0, picture: picture, output: size) },
            including: tool == .move ? .none : .all
          )
          .onTapGesture(count: 2) { if tool == .move { zoom = zoom == 1 ? 2.5 : 1 } }
          .frame(minWidth: viewport.width, minHeight: viewport.height)
      }
      .defaultScrollAnchor(.center)
      .simultaneousGesture(
        MagnifyGesture()
          .updating($pinch) { value, state, _ in if tool == .move { state = value.magnification } }
          .onEnded { if tool == .move { zoom = ZoomablePicture.clamped(zoom * $0.magnification) } })
    }.background(.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
      .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityLabel(Text("image"))
  }

  private func mark(at point: CGPoint, text: String = "") -> PictureMark {
    PictureMark(
      tool: tool, points: [point], color: NSColor(color).cgColor,
      width: tool == .highlight ? width * 3 : width, text: text)
  }

  private func point(_ location: CGPoint, picture: PictureCanvas, output: CGSize) -> CGPoint {
    let local = location.applying(picture.transform(to: output, turns: turns).inverted())
    return CGPoint(
      x: min(max(0, local.x), picture.size.width), y: min(max(0, local.y), picture.size.height))
  }

  private func track(_ drag: DragGesture.Value, picture: PictureCanvas, output: CGSize) {
    let start = point(drag.startLocation, picture: picture, output: output)
    let end = point(drag.location, picture: picture, output: output)
    switch tool {
    case .move, .number, .text: break
    case .select:
      selected = marks.lastIndex { $0.bounds(in: picture.size).insetBy(dx: -7, dy: -7).contains(start) }
      if let selected, start != end {
        draft = marks[selected].translated(
          by: CGSize(width: end.x - start.x, height: end.y - start.y), in: picture.size)
      }
    case .pen, .highlight:
      if draft == nil { draft = mark(at: start) }
      if draft?.end != end { draft?.points.append(end) }
    default:
      draft = mark(at: start)
      draft?.points.append(end)
    }
  }

  private func finish(_ drag: DragGesture.Value, picture: PictureCanvas, output: CGSize) {
    track(drag, picture: picture, output: output)
    defer { draft = nil }
    let location = point(drag.location, picture: picture, output: output)
    switch tool {
    case .number:
      let next = (marks.filter { $0.tool == .number }.compactMap { Int($0.text) }.max() ?? 0) + 1
      append(mark(at: location, text: String(next)))
    case .text:
      textPoint = location
      caption = ""
      enteringText = true
    case .select:
      guard let draft, let selected else { return }
      var next = marks
      next[selected] = draft
      commit(next)
    default:
      if let draft, tool.isStroke || draft.start != draft.end { append(draft) }
    }
  }

  private func append(_ mark: PictureMark) { commit(marks + [mark]) }

  private func commit(_ next: [PictureMark]) {
    undo.append(marks)
    redo.removeAll()
    marks = next
  }

  private func saveImage() {
    guard let picture, let source = original.image, !saving else { return }
    saving = true
    failed = false
    let turns = turns
    let marks = marks
    saveTask = Task {
      let bytes = await Task.detached(priority: .userInitiated) {
        if !marks.isEmpty { return picture.png(turns: turns, marks: marks) }
        return turns == 0 ? source : Picture.rotate(source, turns: turns)
      }.value
      guard !Task.isCancelled else { return }
      saving = false
      guard let bytes, save(original, bytes) else {
        failed = true
        return
      }
      dismiss()
    }
  }
}
