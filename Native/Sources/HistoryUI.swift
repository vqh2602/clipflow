import CoreImage
import SwiftUI
import UniformTypeIdentifiers

extension Library {
  static let defaults = ["Công việc", "Cá nhân", "Code", "Link", "Mẫu trả lời"]
  static func display(_ name: String) -> String {
    if let key = [
      "Công việc": "Work", "Cá nhân": "collection_personal", "Code": "code",
      "Link": "collection_link", "Mẫu trả lời": "collection_reply",
    ][name] {
      return AppLanguage.text(key)
    }
    return name
  }
  func folderID(_ name: String) -> String { folderIDs?[name] ?? SharedClip.folderID(name) }

  func folderSortOrder(_ name: String) -> Int { folderSortOrders?[name] ?? 0 }

  mutating func setFolderSortOrder(_ order: Int, for name: String) {
    if folderSortOrders == nil { folderSortOrders = [:] }
    folderSortOrders?[name] = order
  }

  var orderedFolders: [String] {
    folders.sorted {
      let lhs = folderSortOrder($0)
      let rhs = folderSortOrder($1)
      return lhs == rhs ? $0.utf8.lexicographicallyPrecedes($1.utf8) : lhs < rhs
    }
  }

  func hasOtherFolderClaims(_ name: String) -> Bool {
    folderIDs?[name] != nil || sharedNames?.values.contains(name) == true
  }

  mutating func changeFolder(_ old: String, to new: String?, preserveID: Bool = true) {
    let priorID = folderID(old)
    guard folders.remove(old) != nil else { return }
    folderIDs?.removeValue(forKey: old)
    let order = folderSortOrders?.removeValue(forKey: old)
    if let new {
      let isNew = folders.insert(new).inserted
      if isNew, let order { folderSortOrders?[new] = order }
      if preserveID {
        if folderIDs == nil { folderIDs = [:] }
        folderIDs?[new] = priorID
      }
    }
    for index in clips.indices where clips[index].folders.contains(old) {
      clips[index].folders.remove(old)
      if let new { clips[index].folders.insert(new) }
    }
  }
}

enum ClipboardDrag {
  private static let prefix = "clipflow-item:"

  static func payload(for item: Clip) -> String { prefix + item.id }

  static func externalProvider(for item: Clip) -> NSItemProvider {
    if let data = item.image, let image = NSImage(data: data) {
      return NSItemProvider(object: image)
    }
    if item.kind == "file", let first = item.fileURLs.first {
      let provider = NSItemProvider(object: first as NSURL)
      provider.registerObject(item.content as NSString, visibility: .all)
      return provider
    }
    return NSItemProvider(object: item.content as NSString)
  }

  static func ids(from payloads: [String]) -> Set<String> {
    Set(
      payloads.compactMap { payload in
        guard payload.hasPrefix(prefix), payload.count > prefix.count else { return nil }
        return String(payload.dropFirst(prefix.count))
      })
  }
}

extension Store {
  func createCollection(_ rawName: String) -> Bool {
    let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.utf16.count <= 200, !library.folders.contains(name) else {
      return false
    }
    return update {
      let defaultID = SharedClip.folderID(name)
      let id =
        $0.folders.contains { $0 != name && self.library.folderID($0) == defaultID }
        ? "collection-" + UUID().uuidString : defaultID
      if $0.folderIDs == nil { $0.folderIDs = [:] }
      $0.folderIDs?[name] = id
      $0.folders.insert(name)
      let lastOrder = $0.folderSortOrders?.values.max() ?? 0
      $0.setFolderSortOrder(lastOrder < Int.max ? lastOrder + 1 : lastOrder, for: name)
    }
  }

  func renameCollection(_ old: String, to rawName: String) -> Bool {
    let new = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard old != new, !new.isEmpty, new.utf16.count <= 200,
      library.folders.contains(old), !library.folders.contains(new)
    else { return false }
    let selectedFolder = folder == old
    let changed = Set(library.clips.filter { $0.folders.contains(old) }.map(\.id))
    guard update({ $0.changeFolder(old, to: new) }) else { return false }
    if selectedFolder { folder = new }
    for clip in library.clips where changed.contains(clip.id) {
      sharing.broadcast(clip, metadata: true)
    }
    return true
  }

  func deleteCollection(_ name: String) -> Bool {
    guard library.folders.contains(name) else { return false }
    return update { $0.changeFolder(name, to: nil) }
  }

  func receiveVaultDrop(_ payloads: [String]) -> Bool {
    let ids = ClipboardDrag.ids(from: payloads)
    guard ids.count == 1, !showVault, itemRequest == nil,
      let item = library.clips.first(where: { ids.contains($0.id) })
    else { return false }
    itemRequest = ItemRequest(itemID: item.id, mode: .vault)
    return true
  }

  func addToCollection(_ name: String, ids: Set<String>) -> Bool {
    guard !ids.isEmpty, library.folders.contains(name) else { return false }
    let existing = library.clips.filter { ids.contains($0.id) }
    guard !existing.isEmpty else { return false }
    let changed = Set(existing.filter { !$0.folders.contains(name) }.map(\.id))
    if !changed.isEmpty {
      guard
        update({ data in
          for index in data.clips.indices where changed.contains(data.clips[index].id) {
            data.clips[index].folders.insert(name)
          }
        })
      else { return false }
      for clip in library.clips where changed.contains(clip.id) {
        sharing.broadcast(clip, metadata: true)
      }
    }
    showNotice(
      AppLanguage.text("added_to_collection_named").replacingOccurrences(
        of: "@name", with: Library.display(name)))
    return true
  }
}

struct HistorySidebar: View {
  @ObservedObject var store: Store
  @Binding var adding: Bool
  @Binding var vault: Bool
  @State private var editing: String?
  @State private var removing: String?
  @State private var replacement = ""
  @State private var target: String?
  @State private var vaultTargeted = false
  @AppStorage("accentColor") var accent = "indigo"
  @Environment(\.colorScheme) private var colorScheme
  var body: some View {
    let colors = ClipboardColors(scheme: colorScheme)
    List {
      Section("library") {
        ForEach(["All", "Pinned", "image", "url", "code"], id: \.self) { key in
          let selected = store.folder == nil && store.filter == key
          Button {
            store.folder = nil
            store.filter = key
            store.typeFilters.removeAll()
          } label: {
            Label(LocalizedStringKey(Clip.title(key)), systemImage: Clip.symbol(key)).frame(
              maxWidth: .infinity, alignment: .leading
            ).foregroundStyle(colors.text).padding(7).contentShape(Rectangle()).background(
              selected ? Palette.color(accent).opacity(0.16) : .clear,
              in: RoundedRectangle(cornerRadius: 8))
          }.buttonStyle(.plain).help(LocalizedStringKey(Clip.title(key)))
        }
      }
      Section {
        Button {
          vault = true
        } label: {
          Label("vault_title", systemImage: "lock.shield.fill")
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("vault_title")
          .background(
            vaultTargeted ? Palette.color(accent).opacity(0.16) : .clear,
            in: RoundedRectangle(cornerRadius: 8)
          )
          .dropDestination(for: String.self) { values, _ in
            store.receiveVaultDrop(values)
          } isTargeted: {
            vaultTargeted = $0
          }
        ForEach(store.library.orderedFolders, id: \.self) { name in
          HStack(spacing: 4) {
            Button {
              store.folder = name
              store.typeFilters.removeAll()
            } label: {
              HStack {
                Label(
                  Library.display(name),
                  systemImage: store.folder == name ? "folder.fill" : "folder"
                ).lineLimit(1)
                Spacer()
                Text(String(store.historyCount(in: name)))
                  .font(.caption).foregroundStyle(colors.secondaryText)
              }.foregroundStyle(colors.text).contentShape(Rectangle())
            }.buttonStyle(.plain).help(Text(verbatim: Library.display(name)))
            Menu {
              collectionActions(name)
            } label: {
              Image(systemName: "ellipsis")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
              .iconHint("collection_actions")
          }
          .padding(6).background(
            target == name || store.folder == name ? Palette.color(accent).opacity(0.16) : .clear,
            in: RoundedRectangle(cornerRadius: 8)
          )
          .dropDestination(for: String.self) { values, _ in
            store.addToCollection(name, ids: ClipboardDrag.ids(from: values))
          } isTargeted: { over in
            if over { target = name } else if target == name { target = nil }
          }
          .contextMenu { collectionActions(name) }
        }
      } header: {
        HStack {
          Text("collections")
          Spacer()
          Button("new_collection", systemImage: "plus") { adding = true }.labelStyle(.iconOnly)
            .buttonStyle(.plain).help("new_collection")
        }
      }
    }
    .safeAreaInset(edge: .bottom) {
      VStack(alignment: .leading, spacing: 10) {
        SettingsLink { Label("settings", systemImage: "gear") }.buttonStyle(.plain).help("settings")
        Label("local_data_only", systemImage: "lock.shield").font(.caption).foregroundStyle(
          .secondary)
      }.frame(maxWidth: .infinity, alignment: .leading).padding()
    }
    .navigationSplitViewColumnWidth(min: 165, ideal: 205, max: 290)
    .alert(
      "rename_collection",
      isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
      presenting: editing
    ) { name in
      TextField("collection_name", text: $replacement)
      Button("rename") { _ = store.renameCollection(name, to: replacement) }
        .disabled(replacement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      Button("cancel", role: .cancel) {}
    }
    .confirmationDialog(
      "delete_collection_title",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      titleVisibility: .visible, presenting: removing
    ) { name in
      Button("delete_collection", role: .destructive) {
        _ = store.deleteCollection(name)
      }
    }
  }

  @ViewBuilder private func collectionActions(_ name: String) -> some View {
    Button("rename", systemImage: "pencil") {
      replacement = name
      editing = name
    }.help("rename")
    Button("delete_collection", systemImage: "trash", role: .destructive) { removing = name }
      .help("delete_collection")
  }

}
struct HistoryListCard: View {
  let item: Clip
  let selected: Bool
  let accent: Color
  let colors: ClipboardColors

  var body: some View {
    let badge = ClipboardColors.badge(for: item.kind)
    let shape = RoundedRectangle(cornerRadius: 11)
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 7) {
        Label(item.typeLabel, systemImage: Clip.symbol(item.kind))
          .font(.system(size: 10, weight: .semibold))
          .lineLimit(1)
          .padding(.horizontal, 6).padding(.vertical, 3)
          .foregroundStyle(badge.foreground)
          .background(badge.background, in: RoundedRectangle(cornerRadius: 5))
          .layoutPriority(1)
        if !item.source.isEmpty {
          Text(verbatim: item.source).lineLimit(1)
        }
        Spacer(minLength: 0)
        Text(item.date, style: .relative).lineLimit(1)
          .frame(maxWidth: 125, alignment: .trailing)
        if item.pinned {
          Image(systemName: "pin.fill").foregroundStyle(colors.link)
            .accessibilityLabel(Text("pinned"))
        }
      }.font(.system(size: 11)).foregroundStyle(colors.secondaryText)

      if let bytes = item.image {
        HStack(spacing: 9) {
          let thumbnailShape = RoundedRectangle(cornerRadius: 6)
          ClipboardThumbnail(data: bytes, imageKey: item.imageKey)
            .frame(width: 58, height: 44)
            .background(colors.panel, in: thumbnailShape)
            .clipShape(thumbnailShape)
            .overlay { thumbnailShape.strokeBorder(colors.border).allowsHitTesting(false) }
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            if let metadata = item.displayMetadata {
              Text(verbatim: metadata).lineLimit(1).font(.system(size: 12, weight: .medium))
            }
            note
          }
        }
      } else {
        HStack(alignment: .top, spacing: 8) {
          if item.kind == "color", let swatch = Swatch.parse(item.content) {
            RoundedRectangle(cornerRadius: 4).fill(swatch.color).frame(width: 17, height: 17)
              .overlay {
                RoundedRectangle(cornerRadius: 4).strokeBorder(colors.border)
              }.accessibilityHidden(true)
          }
          Text(verbatim: item.cardText)
            .font(
              .system(size: 13, weight: .medium,
                      design: ["code", "json"].contains(item.kind) ? .monospaced : .default)
            )
            .lineSpacing(2).lineLimit(2)
            .foregroundStyle(item.kind == "url" ? colors.link : colors.text)
        }
        if item.kind == "text", let result = Calculator.evaluate(item.content) {
          CalculationResultLabel(result: result)
        }
        note
      }
    }
    .foregroundStyle(colors.text)
    .padding(.horizontal, 10).padding(.vertical, 8)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      shape.fill(colors.card).overlay {
        if selected { shape.fill(accent.opacity(0.10)) }
      }
    }
    .overlay {
      shape.strokeBorder(selected ? accent : colors.border, lineWidth: selected ? 1.5 : 1)
        .allowsHitTesting(false)
    }
    .contentShape(shape)
  }

  @ViewBuilder private var note: some View {
    if !item.note.isEmpty {
      Label {
        Text(verbatim: item.note)
      } icon: {
        Image(systemName: "note.text")
      }.lineLimit(1).font(.caption).foregroundStyle(colors.secondaryText)
    }
  }
}

struct HistoryCard: View {
  let item: Clip
  @AppStorage("accentColor") var accent = "indigo"
  var body: some View {
    HStack(spacing: 11) {
      if let bytes = item.image, let image = NSImage(data: bytes) {
        Image(nsImage: image).resizable().scaledToFill().frame(width: 52, height: 52).clipShape(
          RoundedRectangle(cornerRadius: 9))
      } else if item.kind == "color", let swatch = Swatch.parse(item.content) {
        RoundedRectangle(cornerRadius: 9).fill(swatch.color).frame(width: 42, height: 42)
      } else {
        Image(systemName: Clip.symbol(item.kind)).font(.system(size: 17, weight: .medium))
          .foregroundStyle(Palette.color(accent)).frame(width: 38, height: 38).background(
            Palette.color(accent).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
      }
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text(item.typeLabel).font(.caption.bold())
          if !item.source.isEmpty { Text(item.source).lineLimit(1).font(.caption) }
          Spacer()
          Text(item.date, style: .relative).font(.caption2)
          if item.pinned { Image(systemName: "pin.fill").foregroundStyle(.orange) }
        }.foregroundStyle(.secondary)
        Text(item.kind == "image" ? AppLanguage.text("image") : item.cardText)
          .lineLimit(2).font(
            .system(size: 13, weight: .medium, design: item.kind == "code" ? .monospaced : .default)
          )
        if item.kind == "text", let result = Calculator.evaluate(item.content) {
          CalculationResultLabel(result: result)
        }
        if !item.note.isEmpty {
          Label(item.note, systemImage: "note.text").lineLimit(1).font(.caption).foregroundStyle(
            .secondary)
        }
      }
    }.padding(.vertical, 7).contentShape(Rectangle())
  }
}
struct DetailMetadata: View {
  let item: Clip
  @State private var measuredFile: FileMeasurement?

  var body: some View {
    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
      row("copied_time", item.date.formatted(date: .numeric, time: .shortened))
      row("source_app", item.source.isEmpty ? AppLanguage.text("unknown") : item.source)
      if item.kind == "url" {
        row("url", item.linkURL?.absoluteString ?? item.content)
      }
      if let path = item.displayedFilePath {
        row("file", path)
      }
      row("usage_count", String(item.count))
      if item.kind == "file" {
        let size = measuredFile?.content == item.content ? measuredFile?.bytes : nil
        row("file_size", size.map(FileSummary.size) ?? "—")
      } else if let picture = item.image.flatMap(PictureMetadata.init) {
        row("ai_size_label", "\(picture.width) × \(picture.height) px")
        row("file_size", FileSummary.size(Int64(picture.bytes)))
      } else if item.kind == "jwt" {
        row("details", AppLanguage.text("jwt"))
      } else if let details = item.displayMetadata {
        row("details", details)
      }
    }
    .font(.caption)
    .frame(maxWidth: .infinity, alignment: .leading)
    .task(id: item.content) {
      guard item.kind == "file" else { return }
      let files = item.fileURLs
      let bytes = await Task.detached(priority: .utility) { FileSummary(files).bytes }.value
      guard !Task.isCancelled else { return }
      measuredFile = FileMeasurement(content: item.content, bytes: bytes)
    }
  }

  private func row(_ label: LocalizedStringKey, _ value: String) -> some View {
    GridRow(alignment: .top) {
      Text(label).foregroundStyle(.secondary)
      Text(verbatim: value).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
    }
  }

  private struct FileMeasurement {
    let content: String
    let bytes: Int64?
  }
}

struct CalculationResultLabel: View {
  let result: String

  var body: some View {
    Label(
      AppLanguage.text("calculation_result") + ": " + result,
      systemImage: "function"
    )
    .font(.caption.weight(.semibold))
    .lineLimit(1)
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
  }
}

struct FilterMenu: View {
  @Binding var types: Set<String>
  var compact = false
  var otherFilterActive = false
  @AppStorage("accentColor") private var accentKey = "indigo"

  var body: some View {
    let active = !types.isEmpty || otherFilterActive
    let accent = Palette.accent(accentKey)
    let icon = compact ? "slider.horizontal.3"
      : active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
    Menu {
      Button("all_types") { types.removeAll() }
      Divider()
      ForEach(HistoryPolicy.kinds, id: \.self) { type in
        Toggle(
          LocalizedStringKey(type),
          isOn: Binding(
            get: { types.contains(type) },
            set: { on in if on { types.insert(type) } else { types.remove(type) } }))
      }
    } label: {
      Image(systemName: icon)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(active ? accent.foreground : .secondary)
        .frame(width: 27, height: 27)
        .background(active ? accent.background : .clear, in: RoundedRectangle(cornerRadius: 7))
    }
    .menuStyle(.borderlessButton).menuIndicator(compact ? .hidden : .visible).fixedSize()
    .frame(width: compact ? 32 : nil, height: compact ? 36 : nil)
    .accessibilityLabel(Text("filter_by_type"))
    .accessibilityValue(Text(active ? "filter_active" : "all_types"))
    .help(Text(active ? "filter_active" : "filter_by_type"))
  }
}
struct SyntaxField: View {
  @Binding var query: String
  var focused: FocusState<Bool>.Binding
  let sources: [String]
  let folders: [String]
  var compact = false
  var body: some View {
    VStack(spacing: 5) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("search_history_placeholder", text: $query).textFieldStyle(.plain).focused(
          focused)
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.buttonStyle(.plain).iconHint("clear_search")
        }
      }.padding(.horizontal, compact ? 11 : 7).frame(minHeight: compact ? 36 : 30)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: compact ? 11 : 8))
      if focused.wrappedValue && (!compact || !query.isEmpty) && !options.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack {
            ForEach(options, id: \.self) { value in
              Button(value) {
                insert(value)
              }.controlSize(.small)
            }
          }
        }
      }
    }
  }
  private static let operators = [
    "app:", "note:", "type:", "is:pinned", "after:", "before:", "folder:", "host:", "ext:",
    "has:", "urlkind:",
  ]

  private var fieldEditor: NSTextView? {
    guard focused.wrappedValue,
      let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor,
      editor.string == query
    else { return nil }
    return editor
  }

  private func insert(_ value: String) {
    let editor = fieldEditor
    let cursor = editor?.selectedRange().location ?? query.utf16.count
    let edit = Self.inserting(value, into: query, at: cursor)
    query = edit.text
    focused.wrappedValue = true
    if let editor {
      Task { @MainActor [weak editor] in
        guard let editor, editor.string == edit.text,
          editor.window?.firstResponder === editor
        else { return }
        editor.setSelectedRange(NSRange(location: edit.cursor, length: 0))
      }
    }
  }

  static func inserting(_ value: String, into text: String, at offset: Int) -> (
    text: String, cursor: Int
  ) {
    let string = text as NSString
    var cursor = max(0, min(offset, string.length))
    if cursor < string.length {
      cursor = string.rangeOfComposedCharacterSequence(at: cursor).location
    }
    let before = string.substring(to: cursor)
    let token = before.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
    let active = before.last?.isWhitespace == false ? token : ""
    let replace =
      active.isEmpty
      || operators.contains { $0.hasPrefix(active.lowercased()) }
      || (active.contains(":")
        && value.lowercased().replacingOccurrences(of: "\"", with: "").hasPrefix(
          active.lowercased()))
    let start = replace ? cursor - active.utf16.count : cursor
    let space = !replace && !active.isEmpty ? " " : ""
    let suffix = string.substring(from: cursor)
    let separator =
      !value.hasSuffix(":") && suffix.first?.isWhitespace != true ? " " : ""
    let inserted = space + value + separator
    return (string.substring(to: start) + inserted + suffix, start + inserted.utf16.count)
  }

  var options: [String] {
    let before = (query as NSString).substring(
      to: min(fieldEditor?.selectedRange().location ?? query.utf16.count, query.utf16.count))
    let token =
      before.last?.isWhitespace == true
      ? "" : String(before.split(whereSeparator: { $0.isWhitespace }).last ?? "").lowercased()
    let list: [String]
    if token.hasPrefix("type:") {
      list = HistoryPolicy.kinds.map { "type:" + $0 }
    } else if token.hasPrefix("app:") {
      list = sources.map { "app:\"" + $0 + "\"" }
    } else if token.hasPrefix("folder:") {
      list = folders.map { "folder:\"" + $0 + "\"" }
    } else if token.hasPrefix("has:") {
      list = ["has:ocr", "has:no-ocr", "has:url", "has:no-url"]
    } else if token.hasPrefix("urlkind:") {
      list = [
        "urlkind:webpage", "urlkind:image", "urlkind:video", "urlkind:download",
        "urlkind:repository",
      ]
    } else if token.hasPrefix("after:") {
      list = ["after:today", "after:yesterday"]
    } else if token.hasPrefix("before:") {
      list = ["before:today", "before:yesterday"]
    } else {
      return Self.operators
    }
    let matches = list.filter {
      $0.lowercased().replacingOccurrences(of: "\"", with: "").hasPrefix(token) && $0 != token
    }
    return matches.isEmpty ? Self.operators : matches
  }
}
enum Picture {
  static func rotate(_ data: Data, turns: Int) -> Data? {
    guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
      return nil
    }
    let orientation: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
    return CIContext().pngRepresentation(
      of: image.oriented(orientation[(turns % 4 + 4) % 4]), format: .RGBA8,
      colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
  }
}
extension Clip {
  var displayMetadata: String? {
    switch kind {
    case "text": return String(content.unicodeScalars.count) + " " + AppLanguage.text("chars_unit")
    case "image":
      return image.flatMap(PictureMetadata.init)?.display
    case "code": return CodeLanguage.detect(content)
    case "color":
      let raw = content.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      if raw.hasPrefix("L*") { return "LAB" }
      if raw.hasPrefix("X:") { return "XYZ" }
      if let stop = raw.firstIndex(of: "(") { return String(raw[..<stop]) }
      if raw.contains(",") { return raw.split(separator: ",").count == 4 ? "CMYK" : "HSV" }
      return "HEX"
    default: return nil
    }
  }
}
extension Store {
  @discardableResult func deleteConfirmed(_ expected: Clip) -> Bool {
    guard library.clips.contains(expected) else {
      showNotice(AppLanguage.text("clipboard_update_failed"))
      return false
    }
    guard update({ $0.clips.removeAll { $0.id == expected.id } }) else { return false }
    if selected == expected.id { selected = nil }
    return true
  }
}
