import ImageIO
import SwiftUI

struct QuickFilter: Hashable, Sendable {
  enum Section: Hashable, Sendable {
    case all, pinned
    case folder(String)
  }
  var section: Section = .all
  var types = Set<String>()
  private var baseType: String?
  static let fixedTypes = ["url", "image", "code"]
  init(section: Section = .all, types: Set<String> = []) {
    self.section = section
    self.types = types
  }

  init(historySection: String, folder: String?, types: Set<String>) {
    if let folder {
      self.init(section: .folder(folder), types: types)
    } else if historySection == "Pinned" {
      self.init(section: .pinned, types: types)
    } else {
      self.init(types: types)
      if HistoryPolicy.kinds.contains(historySection) { baseType = historySection }
    }
  }

  func permits(_ clip: Clip) -> Bool {
    switch section {
    case .all: break
    case .pinned: if !clip.pinned { return false }
    case .folder(let folder): if !clip.folders.contains(folder) { return false }
    }
    if let baseType, !clip.matchesFilterType(baseType) { return false }
    return types.isEmpty || types.contains(where: clip.matchesFilterType)
  }

  mutating func select(_ next: Section) {
    section = next
    baseType = nil
    types.removeAll()
  }
  mutating func toggle(_ type: String) {
    if Self.fixedTypes.contains(type) {
      section = .all
      if types.isEmpty, let baseType { types.insert(baseType) }
      baseType = nil
    }
    if !types.insert(type).inserted { types.remove(type) }
  }
  var historySection: String {
    if case .pinned = section { return "Pinned" }
    return baseType ?? "All"
  }
  var historyFolder: String? {
    if case .folder(let name) = section { return name }
    return nil
  }
  var displayTypes: Set<String> { types.isEmpty ? baseType.map { [$0] } ?? [] : types }

  func results(_ library: Library, query: String) -> [Clip] {
    if self == QuickFilter(), query.isEmpty { return library.clips }
    let search = HistorySearch(query)
    return library.clips.filter { permits($0) && search.matches($0) }
  }
}

struct HistoryIndex {
  private var pinned: [Int] = []
  private var folders: [String: [Int]] = [:]
  private var kinds: [String: [Int]] = [:]
  private var positions: [String: Int] = [:]
  let sources: [String]

  init(_ clips: [Clip] = []) {
    var sources = Set<String>()
    positions.reserveCapacity(clips.count)
    for (index, clip) in clips.enumerated() {
      if positions[clip.id] == nil { positions[clip.id] = index }
      if clip.pinned { pinned.append(index) }
      for folder in clip.folders { folders[folder, default: []].append(index) }
      kinds[clip.kind, default: []].append(index)
      if clip.kind != "image", clip.matchesFilterType("image") {
        kinds["image", default: []].append(index)
      }
      if !clip.source.isEmpty { sources.insert(clip.source) }
    }
    self.sources = sources.sorted()
  }

  func position(of id: String) -> Int? { positions[id] }
  func count(in folder: String) -> Int { folders[folder]?.count ?? 0 }

  func clips(matching filter: QuickFilter, in history: [Clip]) -> [Clip] {
    if filter == QuickFilter() { return history }
    var candidates: [Int]?
    switch filter.section {
    case .all: break
    case .pinned: candidates = pinned
    case .folder(let folder): candidates = folders[folder, default: []]
    }
    if filter.historySection != "All", filter.historySection != "Pinned" {
      candidates = kinds[filter.historySection, default: []]
    }
    if filter.types.count == 1, let kind = filter.types.first {
      let typed = kinds[kind, default: []]
      if candidates.map({ typed.count < $0.count }) ?? true { candidates = typed }
    }
    if let candidates {
      return candidates.compactMap { index in
        let clip = history[index]
        return filter.permits(clip) ? clip : nil
      }
    }
    return history.filter(filter.permits)
  }
}

struct QuickSearchRequest: Hashable, Sendable {
  let revision: Int
  let filter: QuickFilter
  let query: String

  var showsAll: Bool { query.isEmpty && filter == QuickFilter() }

  func results(in clips: [Clip]) async -> [Clip] {
    let search = Task.detached(priority: .userInitiated) {
      let matcher = HistorySearch(query)
      var matches: [Clip] = []
      for clip in clips {
        if Task.isCancelled { return [Clip]() }
        if filter.permits(clip), matcher.matches(clip) { matches.append(clip) }
      }
      return matches
    }
    return await withTaskCancellationHandler {
      await search.value
    } onCancel: {
      search.cancel()
    }
  }
}

struct QuickSearchResults {
  private var entries: [QuickSearchRequest: [Clip]] = [:]

  init(request: QuickSearchRequest? = nil, clips: [Clip] = []) {
    if let request { entries[request] = clips }
  }

  func contains(_ request: QuickSearchRequest) -> Bool { entries[request] != nil }

  mutating func remember(_ clips: [Clip], for request: QuickSearchRequest) {
    if let previous = entries.keys.first,
      previous.revision != request.revision || previous.query != request.query || entries.count >= 6
    {
      entries.removeAll(keepingCapacity: true)
    }
    entries[request] = clips
  }

  func displayed(for input: QuickSearchRequest, in history: [Clip]) -> [Clip] {
    if input.showsAll { return history }
    return entries[input] ?? []
  }
}

@MainActor private enum ClipboardThumbnails {
  static let cache: NSCache<NSString, CGImage> = {
    let cache = NSCache<NSString, CGImage>()
    cache.totalCostLimit = 20 * 1024 * 1024
    return cache
  }()

  nonisolated static func render(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(
      data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 440,
        kCGImageSourceShouldCacheImmediately: true,
      ] as CFDictionary)
  }
}

struct ClipboardThumbnail: View {
  let data: Data
  let imageKey: String?
  @State private var image: CGImage?

  var body: some View {
    Group {
      if let image {
        Image(decorative: image, scale: 2).resizable().scaledToFit()
      } else {
        Image(systemName: "photo").foregroundStyle(.secondary)
      }
    }.task(id: imageKey) {
      image = nil
      let key = imageKey.map { $0 as NSString }
      if let key, let cached = ClipboardThumbnails.cache.object(forKey: key) {
        image = cached
        return
      }
      let worker = Task.detached(priority: .userInitiated) {
        guard !Task.isCancelled else { return nil as CGImage? }
        return ClipboardThumbnails.render(data)
      }
      let thumbnail = await withTaskCancellationHandler {
        await worker.value
      } onCancel: {
        worker.cancel()
      }
      guard !Task.isCancelled, let thumbnail else { return }
      if let key {
        ClipboardThumbnails.cache.setObject(
          thumbnail, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
      }
      image = thumbnail
    }
  }
}

enum QuickPanelPlacement {
  static func frame(visible: CGRect, screenWidth: CGFloat) -> CGRect {
    let width = min(screenWidth * 0.8, visible.width)
    let height = min(288, visible.height)
    let bottom = min(12, max(0, visible.height - height))
    return CGRect(
      x: visible.midX - width / 2, y: visible.minY + bottom, width: width, height: height)
  }
}

struct QuickScrollTarget: NSViewRepresentable {
  enum Area { case cards, categories, calendarDays }
  let area: Area
  @Environment(\.isEnabled) private var isEnabled

  func makeNSView(context: Context) -> Anchor {
    let view = Anchor()
    view.area = area
    return view
  }

  func updateNSView(_ view: Anchor, context: Context) {
    view.wheelEnabled = isEnabled
  }

  final class Anchor: NSView {
    var area: Area = .cards
    var wheelEnabled = true

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard let panel = window as? HorizontalScrollPanel else { return }
      switch area {
      case .cards: panel.cardList = self
      case .categories: panel.categoryList = self
      case .calendarDays: panel.calendarDays = self
      }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}

extension Store {
  var quickFilter: QuickFilter {
    QuickFilter(historySection: filter, folder: folder, types: typeFilters)
  }

  func applyQuickFilter(_ quick: QuickFilter) {
    filter = quick.historySection
    folder = quick.historyFolder
    typeFilters = quick.types
    if let selected {
      let item = historyItem(selected)
      if item.map({ quick.permits($0) && HistorySearch(query).matches($0) }) != true {
        self.selected = nil
      }
    }
  }
}

struct QuickSections: View {
  @Namespace private var sectionHighlight
  @Environment(\.clipboardGlass) private var glass
  @ObservedObject var store: Store
  @Binding var filter: QuickFilter
  let accent: (background: Color, foreground: Color)
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    HStack(spacing: 8) {
      Button {
        store.monitoring.toggle()
      } label: {
        Image(systemName: store.monitoring ? "pause.circle" : "play.circle.fill")
          .foregroundStyle(store.monitoring ? Color.secondary : Color.orange).font(.title3)
          .frame(width: 30, height: 30)
      }.buttonStyle(.plain)
        .iconHint(LocalizedStringKey(store.monitoring ? "disable_clipboard_monitoring" : "enable_clipboard_monitoring"))
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          pill(
            AppLanguage.text("all_clips"), "square.grid.2x2",
            filter.section == .all && filter.historySection == "All"
          ) {
            filter.select(.all)
          }
          pill(AppLanguage.text("starred_clips"), "star.fill", filter.section == .pinned) {
            filter.select(.pinned)
          }
          if store.library.vault != nil {
            pill(AppLanguage.text("vault_title"), "lock.fill", false) {
              store.vaultDestination = store.pasteTarget
              store.showMain()
              store.showVault = true
            }
          }
          ForEach(store.library.orderedFolders, id: \.self) { folder in
            pill(Library.display(folder), store.library.folderIcon(folder), filter.section == .folder(folder)) {
              if store.library.protection(folder) != nil { store.openCollection(folder) }
              else { filter.select(.folder(folder)) }
            }
          }
          ForEach(
            QuickFilter.fixedTypes + filter.types.subtracting(QuickFilter.fixedTypes).sorted(),
            id: \.self
          ) { type in
            pill(
              AppLanguage.text(type == "url" ? "link" : type), Clip.symbol(type),
              filter.displayTypes.contains(type), section: false, removable: !QuickFilter.fixedTypes.contains(type)
            ) { filter.toggle(type) }
          }
        }.padding(.trailing, 1)
          .animation(glass.animation, value: filter.section)
          .background { QuickScrollTarget(area: .categories) }
      }
    }
    .onChange(of: store.library.folders) { _, folders in
      if case .folder(let name) = filter.section, !folders.contains(name) { filter.select(.all) }
    }
  }
  func pill(
    _ title: String, _ symbol: String, _ selected: Bool, section: Bool = true, removable: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    let hint = removable
      ? AppLanguage.text("remove_clipboard_filter").replacingOccurrences(of: "@type", with: title)
      : title
    return Button(action: action) {
      HStack(spacing: 5) {
        CollectionGlyph(icon: symbol, tint: selected ? accent.foreground : accent.background)
        Text(verbatim: title)
        if removable { Image(systemName: "xmark.circle.fill") }
      }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 28)
        .foregroundStyle(selected ? accent.foreground : ClipboardColors(scheme: scheme).text)
        .background {
          if selected && glass.enabled && section {
            Capsule().fill(accent.background).matchedGeometryEffect(id: "section", in: sectionHighlight)
          } else {
            Capsule().fill(selected ? accent.background : Color.primary.opacity(0.06))
          }
        }
        .overlay { if glass.enabled { Capsule().strokeBorder(glass.edge, lineWidth: 0.8) } }
        .animation(glass.animation, value: selected)
        .waterBounce(selected, enabled: glass.motion == .spring, amount: 0.085)
        .contentShape(Capsule())
    }.buttonStyle(.plain).help(Text(verbatim: hint))
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct QuickCard: View {
  @Environment(\.clipboardGlass) private var glass
  @ObservedObject var store: Store
  let item: Clip
  let shortcut: Int?
  let selected: Bool
  let group: [Clip]
  let choose: () -> Void
  let accent: Color
  let terms: [String]
  let finish: (Clip?) -> Void
  let confirmRemoval: (Clip) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @State private var hovered = false

  var body: some View {
    let colors = ClipboardColors(scheme: colorScheme, onGlass: glass.liquid)
    let badge = ClipboardColors.badge(for: item.kind)
    let header = glass.enabled ? (background: badge.background.opacity(0.14), foreground: colors.text) : badge
    let shape = RoundedRectangle(cornerRadius: 16)
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 4) {
        Button { choose() } label: {
          Label {
            Text(verbatim: item.typeLabel)
          } icon: {
            Image(systemName: Clip.symbol(item.kind))
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(glass.enabled ? badge.foreground : header.foreground)
              .frame(width: 24, height: 24)
              .background(glass.enabled ? badge.background : .clear, in: Circle())
          }
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("copy_and_paste").clipboardDrag(item, group: group, store: store)
        Button {
          store.modify(item) { $0.pinned.toggle() }
          if store.library.clips.first(where: { $0.id == item.id })?.pinned == !item.pinned {
            store.showNotice(AppLanguage.text(item.pinned ? "unpin" : "pinned"))
          }
        } label: {
          Image(systemName: item.pinned ? "pin.fill" : "pin")
            .frame(width: 30, height: 30)
            .background(header.foreground.opacity(item.pinned ? 0.16 : 0), in: Circle())
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
          .accessibilityLabel(Text(item.pinned ? "unpin" : "pin"))
          .help(item.pinned ? "unpin" : "pin")
        Menu {
          Actions(store: store, item: item, finish: finish, confirmRemoval: confirmRemoval)
        } label: {
          Image(systemName: "ellipsis").frame(width: 26, height: 30).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .iconHint("clipboard_actions")
      }.font(.system(size: 14, weight: .semibold))
        .foregroundStyle(header.foreground).tint(header.foreground)
        .padding(.horizontal, 13).frame(height: 46)
        .background(header.background)
      Button {
        choose()
      } label: {
        VStack(alignment: .leading, spacing: 8) {
          preview(colors: colors)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
          HStack(spacing: 4) {
            Text(verbatim: item.source.isEmpty ? AppLanguage.text("this_device") : item.source)
              .lineLimit(1)
            if let info = item.displayMetadata {
              Text(verbatim: "· " + info).lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
            }
            Spacer(minLength: 2)
            if let shortcut {
              Text("⌘" + String(shortcut)).monospacedDigit().fixedSize()
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
            }
          }.font(.system(size: 11)).foregroundStyle(colors.secondaryText).layoutPriority(1)
        }.padding(.horizontal, 13).padding(.top, 11).padding(.bottom, 9)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).help("copy_and_paste")
        .clipboardDrag(item, group: group, store: store)
    }.foregroundStyle(colors.text)
      .modifier(ContentEntrance())
      .frame(width: 292)
      .background(colors.card.opacity(glass.cardOpacity(in: colors.scheme)))
      .clipShape(shape)
      .overlay(
        shape.strokeBorder(
          glass.enabled && !selected && !hovered ? AnyShapeStyle(glass.edge)
            : AnyShapeStyle(selected ? accent : hovered ? Color.primary.opacity(0.22) : colors.border),
          lineWidth: selected ? 2 : 1
        ).allowsHitTesting(false)
      )
      .shadow(color: selected ? accent.opacity(0.24) : .black.opacity(0.07),
              radius: selected ? 7 : 3, y: selected ? 3 : 1)
      .offset(y: glass.enabled && hovered && !reduceMotion && glass.motion != .off ? -3 : 0)
      .animation(reduceMotion ? nil : glass.animation, value: selected)
      .animation(reduceMotion ? nil : glass.animation, value: hovered)
      .waterBounce(hovered || selected, enabled: glass.motion == .spring, amount: 0.032)
      .onHover { hovered = $0 }
      .contextMenu {
        Actions(store: store, item: item, finish: finish, confirmRemoval: confirmRemoval)
      }
  }

  @ViewBuilder private func preview(colors: ClipboardColors) -> some View {
    if let data = item.image {
      let shape = RoundedRectangle(cornerRadius: 9)
      VStack(spacing: 5) {
        ClipboardThumbnail(data: data, imageKey: item.imageKey)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(colors.panel.opacity(glass.insetOpacity), in: shape)
          .clipShape(shape)
          .overlay { shape.strokeBorder(colors.border).allowsHitTesting(false) }
        PreviewAddress(item: item, terms: terms).layoutPriority(1)
      }
    } else if item.linkURL != nil {
      LinkThumbnail(item: item, terms: terms)
    } else if item.kind == "file" {
      FileCard(item: item, compact: true)
    } else {
      VStack(alignment: .leading, spacing: 5) {
        if item.kind == "color", let value = Swatch.parse(item.content) {
          RoundedRectangle(cornerRadius: 9).fill(value.color)
            .frame(maxHeight: .infinity)
        }
        Text(ClipboardSearchHighlight.text(item.cardText, terms: terms, scheme: colorScheme))
          .lineLimit(item.kind == "color" ? 1 : 6)
          .font(.system(size: 13, design: ["code", "json", "color"].contains(item.kind)
                        ? .monospaced : .default))
          .foregroundStyle(item.kind == "url" ? colors.link : colors.text)
          .underline(item.kind == "url")
          .multilineTextAlignment(.leading)
        if item.kind == "text", let result = Calculator.evaluate(item.content) {
          CalculationResultLabel(result: result)
        }
      }
    }
  }
}

enum ClipboardSearchHighlight {
  static func text(
    _ value: String, terms: [String], scheme: ColorScheme = .light
  ) -> AttributedString {
    var result = AttributedString(value)
    for term in terms where !term.isEmpty {
      var start = value.startIndex
      while start < value.endIndex,
        let match = value.range(
          of: term, options: [.caseInsensitive, .diacriticInsensitive],
          range: start..<value.endIndex), match.upperBound > start
      {
        if let range = Range(match, in: result) {
          result[range].backgroundColor = Color.yellow.opacity(scheme == .dark ? 0.22 : 0.35)
        }
        start = match.upperBound
      }
    }
    return result
  }
}
