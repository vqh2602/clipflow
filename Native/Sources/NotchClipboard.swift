import SwiftUI

struct NotchClipboard: View {
  @ObservedObject var store: Store
  let paste: (Clip?) -> Void
  var menuTracking: (Bool) -> Void = { _ in }
  @State private var multiple = false
  @State private var batch = HistorySelection()
  @State private var menuItem: String?
  @State private var hovered: String?
  @State private var filter = QuickFilter()
  @Namespace private var chipSelection
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var query = ""
  @State private var matches = QuickSearchResults()
  @Environment(\.colorScheme) private var scheme
  @AppStorage("accentColor") private var accentKey = "indigo"
  var body: some View {
    let request = QuickSearchRequest(revision: store.historyRevision, filter: filter, query: query)
    let results = store.historyResults(for: request, search: matches)
    let group = results.filter { batch.ids.contains($0.id) }
    VStack(spacing: 8) {
      HStack(spacing: 6) {
        HStack(spacing: 4) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("search_in_clipboard", text: $query).textFieldStyle(.plain)
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain).iconHint("clear_search")
          }
        }.padding(6).frame(width: 165).background(.primary.opacity(0.11), in: Capsule())
        Button {
          multiple.toggle()
          batch = HistorySelection()
        } label: { Image(systemName: multiple ? "checkmark.circle.fill" : "checkmark.circle") }
          .buttonStyle(.plain).help("multi_select")
        if multiple {
          Text(String(group.count)).monospacedDigit()
          Button {
            if store.transferSelection(group, paste: false) { paste(nil) }
          } label: { Image(systemName: "doc.on.doc") }.disabled(group.isEmpty).help("copy_all")
          Button {
            if store.reviewPaste(group) { paste(nil) }
          } label: { Image(systemName: "doc.on.clipboard") }.disabled(group.isEmpty).help("paste_all")
          MixedPasteMenu(store: store, items: group) { paste(nil) }
        }
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 5) {
            chip(.all, "square.grid.2x2", AppLanguage.text("all"))
            chip(.pinned, "pin.fill", AppLanguage.text("pinned"))
            ForEach(store.library.orderedFolders, id: \.self) { name in
              chip(.folder(name), store.library.folderIcon(name), Library.display(name))
            }
          }
          .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.12), value: filter.section)
          .background { QuickScrollTarget(area: .categories) }
        }
      }.font(.caption)
        .onChange(of: store.library.folders) { _, names in
          if case .folder(let name) = filter.section, !names.contains(name) { filter.select(.all) }
        }
      if let review = store.pasteReview {
        NotchRetry(review: review) { paste(nil) }
      }
      QueueBar(store: store) { paste(nil) }
      if !request.query.isEmpty && !matches.contains(request) {
        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if results.isEmpty {
        Text(query.isEmpty && filter.section == .all ? "clipboard_empty" : "no_matching_clips")
          .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        let search = HistorySearch(request.query)
        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 10) {
            ForEach(results) { item in
              NotchCard(
                store: store, item: item, search: search,
                selected: multiple ? batch.ids.contains(item.id) : (menuItem ?? store.selected) == item.id,
                group: batch.ids.contains(item.id) ? group : [], choose: {
                  let flags = NSEvent.modifierFlags
                  guard multiple || flags.contains(.command) || flags.contains(.shift) else { paste(item); return }
                  multiple = true
                  batch.choose(item.id, modifiers: flags.contains(.shift) ? .shift : .command,
                               visible: results, current: nil)
                }, finish: paste
              ).onHover { inside in
                if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
              }
            }
          }
          .background { QuickScrollTarget(area: .cards) }
        }.id(filter).frame(maxHeight: .infinity)
      }
    }
    .onChange(of: query) { batch = HistorySelection() }
    .onChange(of: filter) { batch = HistorySelection() }
    .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
      if let hovered, menuItem == nil {
        menuItem = hovered
        menuTracking(true)
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
      menuItem = nil
      menuTracking(false)
    }
    .onDisappear { menuTracking(false) }
    .task(id: request) {
      guard !request.query.isEmpty, !matches.contains(request) else { return }
      let items = await request.results(in: store.filteredHistory(request.filter))
      guard !Task.isCancelled else { return }
      matches.remember(items, for: request)
    }
  }
  func chip(_ section: QuickFilter.Section, _ icon: String, _ title: String) -> some View {
    let selected = filter.section == section
    let accent = Palette.accent(accentKey)
    return Button {
      if case .folder(let name) = section, store.library.protection(name) != nil {
        store.openCollection(name)
      } else { filter.select(section) }
    } label: {
      Label { Text(verbatim: title) } icon: { CollectionGlyph(icon: icon, tint: selected ? accent.foreground : accent.background) }.padding(.horizontal, 9).frame(height: 26)
        .foregroundStyle(selected ? accent.foreground : ClipboardColors(scheme: scheme).text)
        .background {
          if selected {
            Capsule().fill(accent.background).matchedGeometryEffect(id: "filter", in: chipSelection)
          } else {
            Capsule().fill(.primary.opacity(0.1))
          }
        }
    }.buttonStyle(NotchPress()).help(Text(verbatim: title))
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
private struct NotchCard: View {
  @Environment(\.clipboardGlass) private var style
  let store: Store
  let item: Clip
  let search: HistorySearch
  let selected: Bool
  let group: [Clip]
  let choose: () -> Void
  let finish: (Clip?) -> Void
  @Environment(\.colorScheme) private var scheme
  @AppStorage("accentColor") private var accentKey = "indigo"
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hover = false
  var body: some View {
    Button(action: choose) {
      VStack(alignment: .leading, spacing: 6) {
        Group {
          if let data = item.image {
            VStack(spacing: 4) {
              ClipboardThumbnail(data: data, imageKey: item.imageKey)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
              PreviewAddress(item: item, terms: search.terms, compact: true)
                .padding(.horizontal, 6).layoutPriority(1)
            }
          } else if item.kind == "color", let swatch = Swatch.parse(item.content) {
            swatch.color.overlay(
              Text(ClipboardSearchHighlight.text(item.content, terms: search.terms, scheme: scheme))
                .foregroundStyle(.white)
                .padding(4).background(.black.opacity(0.6), in: Capsule())
            )
          } else if item.linkURL != nil {
            LinkThumbnail(item: item, terms: search.terms, compact: true).padding(6)
          } else if item.kind == "file" {
            FileCard(item: item, compact: true, searchTerms: search.terms)
          } else {
            Text(ClipboardSearchHighlight.text(item.cardText, terms: search.terms, scheme: scheme))
              .lineLimit(store.queue.ids.isEmpty ? 4 : 2).multilineTextAlignment(.leading)
              .font(
                .system(
                  size: 12, design: ["code", "json"].contains(item.kind) ? .monospaced : .default)
              ).padding(7)
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(
          .primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8)
        ).clipShape(RoundedRectangle(cornerRadius: 8))
        HStack {
          Image(systemName: Clip.symbol(item.kind)).foregroundStyle(Palette.color(accentKey))
          Text(verbatim: item.typeLabel).lineLimit(1)
          Spacer()
          if item.pinned { Image(systemName: "pin.fill").foregroundStyle(.orange) }
        }
        if item.source.isEmpty {
          Text(verbatim: AppLanguage.text("this_device"))
            .lineLimit(1).foregroundStyle(.secondary)
        } else {
          Text(ClipboardSearchHighlight.text(
            item.source, terms: search.source.map { search.terms + [$0] } ?? search.terms,
            scheme: scheme))
            .lineLimit(1).foregroundStyle(.secondary)
        }
      }.font(.caption).padding(9).frame(width: 175, height: store.queue.ids.isEmpty ? 143 : 108)
        .background(.primary.opacity(hover ? 0.24 : 0.10), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
          let shape = RoundedRectangle(cornerRadius: 14)
          if hover || selected {
            CosmicCardBorder(accent: Palette.color(accentKey), reduceMotion: reduceMotion || style.motion == .off)
              .allowsHitTesting(false).accessibilityHidden(true)
          } else {
            shape.strokeBorder(.primary.opacity(0.13))
          }
        }
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
    .offset(y: hover && !reduceMotion && style.motion != .off ? -2 : 0)
    .waterBounce(hover || selected, enabled: style.motion == .spring, amount: 0.046)
    .onHover { inside in
      withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.16)) { hover = inside }
    }
    .clipboardDrag(item, group: group, store: store)
    .contextMenu {
      Actions(store: store, item: item, finish: finish, confirmRemoval: { clip in
        finish(nil)
        store.showMain()
        store.deletion = clip
      })
    }
    .help("copy_and_paste")
    .modifier(ContentEntrance())
  }

}

// Each unit travels from the midpoint of one rounded corner to the next.
struct CardOrbit {
  let size: CGSize
  let radius = 12.5
  func point(_ phase: Double) -> CGPoint {
    let side = Int(floor(phase)) & 3
    let width = (side.isMultiple(of: 2) ? size.width : size.height) - 28
    let arc = radius * .pi / 4
    let distance = (phase - floor(phase)) * (width + 2 * arc) - arc
    let x: Double
    let y: Double
    if distance < 0 || distance > width {
      let offset = distance < 0 ? 0.0 : width
      let angle = (distance - offset) / radius
      x = 14 + offset + radius * sin(angle)
      y = 14 - radius * cos(angle)
    } else {
      x = 14 + distance
      y = 1.5
    }
    switch side {
    case 0: return CGPoint(x: x, y: y)
    case 1: return CGPoint(x: size.width - y, y: x)
    case 2: return CGPoint(x: size.width - x, y: size.height - y)
    default: return CGPoint(x: y, y: size.height - x)
    }
  }
}

private struct CosmicCardBorder: View {
  let accent: Color
  let reduceMotion: Bool
  @State private var start = Date()

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { tick in
      CosmicFrame(accent: accent, elapsed: reduceMotion ? 0 : max(0, tick.date.timeIntervalSince(start)))
    }
  }
}

private struct CosmicFrame: View {
  let accent: Color
  let elapsed: Double

  var body: some View {
    Canvas { context, size in
      let orbit = CardOrbit(size: size)
      let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
      let outline = Path(roundedRect: rect, cornerRadius: orbit.radius, style: .circular)
      context.stroke(outline, with: .color(accent.opacity(0.35)), lineWidth: 1)
      let time = elapsed / 1.05
      let phase = time - 0.095 * sin(time * 2 * .pi)
      let gradient = Gradient(colors: [accent.opacity(0), accent, accent, accent.opacity(0)])
      for index in 0...1 {
        let center = phase + Double(index * 2)
        let start = orbit.point(center - 0.22)
        let end = orbit.point(center + 0.22)
        var line = Path()
        line.move(to: start)
        for step in -10...11 {
          line.addLine(to: orbit.point(center + Double(step) * 0.02))
        }
        context.stroke(line, with: .linearGradient(gradient, startPoint: start, endPoint: end),
                       style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
      }
    }
  }
}

private struct NotchRetry: View {
  @ObservedObject var review: PasteReview
  let collapse: () -> Void

  var body: some View {
    if let attempt = review.attempt, !review.sending {
      HStack {
        Label("review_recovery", systemImage: "arrow.counterclockwise")
        Text(verbatim: review.destination).lineLimit(1)
        Spacer()
        if !attempt.selection.textClips.isEmpty {
          Button("review_retry_text") {
            collapse()
            review.retry(attempt.selection.textClips)
          }
        }
        if !attempt.selection.attachments.isEmpty {
          Button("review_retry_files") {
            collapse()
            review.retry(attempt.selection.attachments)
          }
        }
        Button("Done") { review.close() }
      }.font(.caption).buttonStyle(.bordered)
    }
  }
}
