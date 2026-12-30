import SwiftUI

struct NotchClipboard: View {
  @ObservedObject var store: Store
  let paste: (Clip?) -> Void
  var menuTracking: (Bool) -> Void = { _ in }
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
                selected: (menuItem ?? store.selected) == item.id, finish: paste
              ).onHover { inside in
                if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
              }
            }
          }
          .background { QuickScrollTarget(area: .cards) }
        }.id(filter).frame(maxHeight: .infinity)
      }
    }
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
      filter.select(section)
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
  let store: Store
  let item: Clip
  let search: HistorySearch
  let selected: Bool
  let finish: (Clip?) -> Void
  @Environment(\.colorScheme) private var scheme
  @AppStorage("accentColor") private var accentKey = "indigo"
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hover = false
  var body: some View {
    Button(action: { finish(item) }) {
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
              .lineLimit(4).multilineTextAlignment(.leading)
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
      }.font(.caption).padding(9).frame(width: 175, height: 143)
        .background(.primary.opacity(hover ? 0.24 : 0.10), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
          let shape = RoundedRectangle(cornerRadius: 14)
          if hover || selected {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { tick in
              let phase = reduceMotion ? 0 : tick.date.timeIntervalSinceReferenceDate * 2
              let accent = Palette.color(accentKey)
              let glow = AngularGradient(
                colors: [accent, .white, accent.opacity(0.3), accent.opacity(0.5), accent],
                center: .center, angle: .radians(phase))
              shape.strokeBorder(glow, lineWidth: 4).blur(radius: 5).opacity(0.65)
              shape.strokeBorder(glow, lineWidth: 2)
            }.allowsHitTesting(false)
          } else {
            shape.strokeBorder(.primary.opacity(0.13))
          }
        }
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
    .offset(y: hover && !reduceMotion ? -2 : 0)
    .onHover { inside in
      withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.16)) { hover = inside }
    }
    .onDrag { ClipboardDrag.externalProvider(for: item) }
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
