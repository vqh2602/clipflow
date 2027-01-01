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

  func folderIcon(_ name: String) -> String {
    guard let value = folderIcons?[name], CollectionIcon.valid(value) else { return "folder" }
    return value
  }

  mutating func setFolderIcon(_ icon: String, for name: String) {
    guard folders.contains(name), CollectionIcon.valid(icon) else { return }
    if icon == "folder" {
      folderIcons?.removeValue(forKey: name)
    } else {
      if folderIcons == nil { folderIcons = [:] }
      folderIcons?[name] = icon
    }
  }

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
    protection(name) != nil || folderIDs?[name] != nil || sharedNames?.values.contains(name) == true
  }

  mutating func changeFolder(_ old: String, to new: String?, preserveID: Bool = true) {
    let priorID = folderID(old)
    guard folders.remove(old) != nil else { return }
    if new == nil { collectionLocks?.removeValue(forKey: priorID) }
    folderIDs?.removeValue(forKey: old)
    let icon = folderIcons?.removeValue(forKey: old)
    let order = folderSortOrders?.removeValue(forKey: old)
    if let new {
      let isNew = folders.insert(new).inserted
      if isNew, let icon { setFolderIcon(icon, for: new) }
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

// Only ClipFlow's own destinations import this representation. External editors
// receive the file, image bytes, or text without a clip identifier.
struct ClipboardReference: Transferable {
  static let type = UTType(exportedAs: "com.clipflow.native.history-reference")
  let payload: String

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(contentType: type) { value in
      Data(value.payload.utf8)
    } importing: { data in
      Self(payload: String(decoding: data, as: UTF8.self))
    }.visibility(.ownProcess)
  }
}

// A receiving text field normally requests just one string, even if files
// occur between the selected lines. Never treat image captions or file paths as text.
struct ClipboardSelection {
  let textClips: [Clip]
  let attachments: [Clip]
  var text: String? { textClips.isEmpty ? nil : textClips.map(\.content).joined(separator: "\n") }

  enum Mode { case text, files, combined, chat }
  var mixed: Bool { !textClips.isEmpty && !attachments.isEmpty }

  func mode(paste: Bool, bundle: String?, name: String? = nil, chat: Bool) -> Mode {
    if attachments.isEmpty { return .text }
    if textClips.isEmpty { return .files }
    guard paste else { return .combined }
    let app = bundle?.lowercased() ?? ""
    if app == "com.apple.finder" { return .files }
    if chat || Self.chatApp(bundle: bundle, name: name) { return .chat }
    if ["com.apple.textedit", "com.coteditor.coteditor", "com.apple.terminal", "com.googlecode.iterm2",
        "com.apple.dt.xcode", "com.microsoft.vscode", "com.todesktop.230313mzl4w4u92"].contains(app) {
      return .text
    }
    return .combined
  }

  static func chatApp(bundle: String?, name: String?) -> Bool {
    let app = bundle?.lowercased() ?? ""
    return ["zalo", "telegram", "chatgpt", "codex"].contains(name?.lowercased() ?? "")
      || ["com.openai.codex", "com.openai.chat", "com.tinyspeck.slackmacgap",
                "com.hnc.discord", "org.telegram.desktop", "ru.keepcoder.telegram",
                "com.zing.zalo", "com.vng.zalo", "net.whatsapp.whatsapp"].contains(app)
  }

  init(_ items: [Clip]) {
    var lines = [Clip]()
    var media = [Clip]()
    for item in items {
      if item.image != nil || item.kind == "image" || item.kind == "file" {
        media.append(item)
      } else {
        lines.append(item)
      }
    }
    textClips = lines
    attachments = media
  }
}

struct MixedPasteMenu: View {
  let store: Store
  let items: [Clip]
  var finish: () -> Void = {}

  var body: some View {
    let selection = ClipboardSelection(items)
    if !items.isEmpty {
      Menu {
        ToolMenuActions(store: store, items: items, finish: finish)
        if selection.mixed {
          Divider()
          Button("paste_chat", systemImage: "message") {
            if store.reviewPaste(items, mode: .chat) { finish() }
          }
          Button("paste_text_only", systemImage: "text.alignleft") {
            if store.reviewPaste(items, mode: .text) { finish() }
          }
          Button("paste_attachments_only", systemImage: "paperclip") {
            if store.reviewPaste(items, mode: .files) { finish() }
          }
        }
      } label: {
        Image(systemName: "chevron.down.circle").frame(width: 24, height: 26)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("paste_options")
    }
  }
}

struct ClipboardDrag: Transferable {
  private static let prefix = "clipflow-item:"
  let reference: ClipboardReference
  var index = 0
  var dragID: String { index == 0 ? reference.payload : reference.payload + "-\(index)" }
  let file: URL?
  private let image: ImageAttachment?
  let text: String?

  static func payload(for item: Clip) -> String { prefix + item.id }

  static func items(for item: Clip) -> [Self] {
    let reference = ClipboardReference(payload: payload(for: item))
    if item.image != nil || item.kind == "image" {
      return [Self(reference: reference, file: nil, image: item.image.flatMap(ImageAttachment.init), text: nil)]
    }
    if item.kind == "file" {
      let files = FileSummary(item.fileURLs).available.filter { FileManager.default.isReadableFile(atPath: $0.path) }
      // Keep collection/vault drops usable when the original has disappeared.
      // Do not substitute a local path string for an attachment.
      if files.isEmpty { return [Self(reference: reference, file: nil, image: nil, text: nil)] }
      return files.enumerated().map { index, file in
        Self(reference: reference, index: index, file: file, image: nil, text: nil)
      }
    }
    return [Self(reference: reference, file: nil, image: nil, text: item.content)]
  }

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .fileURL) { value in
      // URL.dataRepresentation may contain literal "#" or "?" from a file path.
      // Pasteboard readers interpret those as a fragment or query.
      Data(try await value.attachmentURL().absoluteString.utf8)
    }.exportingCondition { $0.file != nil || $0.image != nil }
    DataRepresentation(exportedContentType: .png) { value in
      try await value.png()
    }.exportingCondition { $0.image != nil }
    DataRepresentation(exportedContentType: .utf8PlainText) { value in
      Data((value.text ?? "").utf8)
    }.exportingCondition { $0.text != nil }
    ProxyRepresentation(exporting: \.reference)
  }

  // A destination can ask for bytes and a file URL concurrently, more than once.
  // Keep one conversion and one temporary file per drag, never shared across drags.
  private actor ImageAttachment {
    let bytes: Data
    let type: UTType
    private var cachedPNG: Data?
    private var cachedURL: URL?

    init?(_ bytes: Data) {
      guard let type = PictureMetadata(bytes)?.type, type.conforms(to: .image) else { return nil }
      self.bytes = bytes
      self.type = type
    }

    func png() throws -> Data {
      if type == .png { return bytes }
      if let cachedPNG { return cachedPNG }
      guard let data = PictureMetadata.firstFramePNG(bytes) else { throw CocoaError(.fileReadCorruptFile) }
      cachedPNG = data
      return data
    }

    func fileURL() throws -> URL {
      if let cachedURL, FileManager.default.isReadableFile(atPath: cachedURL.path) { return cachedURL }
      let url = try ClipboardDrag.temporaryImage(bytes, type: type)
      cachedURL = url
      return url
    }
  }

  static func temporaryImage(_ bytes: Data, type: UTType) throws -> URL {
    let data: Data
    if type == .gif || type == .png { data = bytes }
    else if let png = PictureMetadata.firstFramePNG(bytes) { data = png }
    else { throw CocoaError(.fileReadCorruptFile) }
    let ext = type == .gif ? "gif" : "png"
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let url = directory.appending(path: "ClipFlow-\(UUID().uuidString).\(ext)")
    try data.write(to: url, options: .atomic)
    scheduleRemoval(url, after: 3600)
    return url
  }

  private func png() async throws -> Data {
    guard let image else { throw CocoaError(.fileReadCorruptFile) }
    return try await image.png()
  }

  private static let directory = FileManager.default.temporaryDirectory
    .appending(path: "com.clipflow.native.drag", directoryHint: .isDirectory)

  private static func scheduleRemoval(_ url: URL, after delay: TimeInterval) {
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) {
      try? FileManager.default.removeItem(at: url)
    }
  }

  static func removeExpiredImages() {
    let manager = FileManager.default
    guard let entries = try? manager.contentsOfDirectory(at: directory,
      includingPropertiesForKeys: [.creationDateKey, .isRegularFileKey]) else { return }
    for entry in entries where ["png", "gif"].contains(entry.pathExtension) {
      let name = entry.deletingPathExtension().lastPathComponent
      guard name.hasPrefix("ClipFlow-"), UUID(uuidString: String(name.dropFirst(9))) != nil,
            let values = try? entry.resourceValues(forKeys: [.creationDateKey, .isRegularFileKey]),
            values.isRegularFile == true, let created = values.creationDate else { continue }
      // A relaunch before the old timer fired must not leave an orphaned attachment.
      scheduleRemoval(entry, after: min(3600, max(0, 3600 + created.timeIntervalSinceNow)))
    }
  }

  func attachmentURL() async throws -> URL {
    if let file, FileManager.default.isReadableFile(atPath: file.path) { return file }
    guard let image else { throw CocoaError(.fileReadNoSuchFile) }
    return try await image.fileURL()
  }

  private static let batchPrefix = "clipflow-batch:"

  static func batch(_ clips: [Clip]) -> [Self] {
    let selection = ClipboardSelection(clips)
    var output = [Self]()
    if let text = selection.text {
      let ids = (try? JSONEncoder().encode(selection.textClips.map(\.id))) ?? Data()
      let reference = ClipboardReference(payload: batchPrefix + String(decoding: ids, as: UTF8.self))
      output.append(Self(reference: reference, file: nil, image: nil, text: text))
    }
    for clip in selection.attachments { output += items(for: clip) }
    return output
  }

  static func ids(from payloads: [String]) -> Set<String> {
    var ids = Set<String>()
    for payload in payloads {
      if payload.hasPrefix(prefix), payload.count > prefix.count {
        ids.insert(String(payload.dropFirst(prefix.count)))
      } else if payload.hasPrefix(batchPrefix),
                let group = try? JSONDecoder().decode([String].self, from: Data(payload.dropFirst(batchPrefix.count).utf8)) {
        ids.formUnion(group)
      }
    }
    return ids
  }
}

extension View {
  @ViewBuilder func clipboardDrag(_ item: Clip, group: [Clip] = [], store: Store) -> some View {
    if group.count > 1 && ClipboardSelection(group).mixed {
      self.background { BatchDragSource(clips: group, store: store) }
    } else if #available(macOS 26.0, *), group.count > 1 || (item.kind == "file" && item.content.contains(where: \.isNewline)) {
      self.draggable(containerItemID: ClipboardDrag.payload(for: item))
        .dragContainer(for: ClipboardDrag.self, itemID: \.dragID) { (_: String) in
          group.count > 1 ? ClipboardDrag.batch(group) : ClipboardDrag.items(for: item)
        }
    } else if group.count > 1 {
      self.background { BatchDragSource(clips: group, store: store) }
    } else {
      self.draggable(ClipboardDrag.items(for: item)[0])
    }
  }
}

// Mixed drops need AppKit's screen coordinates and source identity.
// On macOS 14–15 SwiftUI also exports only one Transferable per drag.
private struct BatchDragSource: NSViewRepresentable {
  let clips: [Clip]
  let store: Store
  func makeNSView(context: Context) -> Source { Source() }
  func updateNSView(_ view: Source, context: Context) { view.clips = clips; view.store = store }
  static func dismantleNSView(_ view: Source, coordinator: ()) { view.stop() }

  final class Source: NSView, NSDraggingSource {
    var clips = [Clip]()
    weak var store: Store?
    private var chatDrop: ChatDrop?
    private var monitor: Any?
    private var origin: NSPoint?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
      origin = nil
      chatDrop?.hide()
      chatDrop = nil
    }
    override func viewDidMoveToWindow() {
      stop()
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
        [weak self] event in
        guard let self, event.window === self.window else { return event }
        let point = self.convert(event.locationInWindow, from: nil)
        switch event.type {
        case .leftMouseDown: self.origin = self.visibleRect.contains(point) ? point : nil
        case .leftMouseUp: self.origin = nil
        case .leftMouseDragged:
          if let start = self.origin, hypot(start.x - point.x, start.y - point.y) > 4 {
            self.origin = nil
            self.begin(event, at: point)
            return nil
          }
        default: break
        }
        return event
      }
    }
    private func begin(_ event: NSEvent, at point: NSPoint) {
      let images = Dictionary(clips.compactMap { clip in clip.image.map { (ClipboardDrag.payload(for: clip), $0) } },
                              uniquingKeysWith: { a, _ in a })
      let items = ClipboardDrag.batch(clips).map { value in
        let payload = NSPasteboardItem()
        if let text = value.text { payload.setString(text, forType: .string) }
        if let file = value.file { payload.setString(file.absoluteString, forType: .fileURL) }
        if let bytes = images[value.reference.payload], let tiff = NSImage(data: bytes)?.tiffRepresentation {
          if let type = PictureMetadata(bytes)?.type,
             let url = try? ClipboardDrag.temporaryImage(bytes, type: type) {
            payload.setString(url.absoluteString, forType: .fileURL)
          }
          payload.setData(tiff, forType: .tiff)
        }
        payload.setString(value.reference.payload, forType: .init(ClipboardReference.type.identifier))
        let drag = NSDraggingItem(pasteboardWriter: payload)
        drag.setDraggingFrame(NSRect(origin: point, size: NSSize(width: 36, height: 36)),
                              contents: NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil))
        return drag
      }
      guard !items.isEmpty else { return }
      if let store, ClipboardSelection(clips).mixed {
        chatDrop = ChatDrop(store: store, clips: clips, source: self)
      }
      beginDraggingSession(with: items, event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
      chatDrop?.moved(to: session.draggingLocation)
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
      chatDrop?.hide()
      chatDrop = nil
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
  }
}

extension Store {
  func createCollection(_ rawName: String, icon: String = "folder") -> Bool {
    guard CollectionIcon.valid(icon) else { return false }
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
      $0.setFolderIcon(icon, for: name)
      let lastOrder = $0.folderSortOrders?.values.max() ?? 0
      $0.setFolderSortOrder(lastOrder < Int.max ? lastOrder + 1 : lastOrder, for: name)
    }
  }

  func renameCollection(_ old: String, to rawName: String) -> Bool {
    let new = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard library.protection(old) == nil, old != new, !new.isEmpty, new.utf16.count <= 200,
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
    guard library.protection(name) == nil, library.folders.contains(name) else { return false }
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
  @Environment(\.clipboardGlass) private var glass
  @ObservedObject var store: Store
  @Binding var adding: Bool
  @Binding var vault: Bool
  @State private var iconTarget: String?
  @State private var editing: String?
  @State private var removing: String?
  @State private var replacement = ""
  @State private var target: String?
  @State private var vaultTargeted = false
  @AppStorage("accentColor") var accent = "indigo"
  @Environment(\.colorScheme) private var colorScheme
  var body: some View {
    let colors = ClipboardColors(scheme: colorScheme, onGlass: glass.liquid)
    List {
      Section("library") {
        ForEach(["All", "Pinned", "image", "url", "code"], id: \.self) { key in
          let selected = store.activeSmart == nil && store.folder == nil && store.filter == key
          Button {
            store.leaveSmart()
            store.folder = nil
            store.filter = key
            store.typeFilters.removeAll()
          } label: {
            Label {
              Text(LocalizedStringKey(Clip.title(key)))
            } icon: {
              Image(systemName: Clip.symbol(key)).foregroundStyle(Palette.color(accent))
            }.frame(
              maxWidth: .infinity, alignment: .leading
            ).foregroundStyle(colors.text).padding(7).contentShape(Rectangle())
              .background {
                if selected {
                  if glass.enabled {
                    GlassControl().overlay(Capsule().fill(Palette.color(accent).opacity(0.14)))
                  } else {
                    RoundedRectangle(cornerRadius: 8).fill(Palette.color(accent).opacity(0.16))
                  }
                }
              }
          }.buttonStyle(.plain).help(LocalizedStringKey(Clip.title(key)))
            .waterBounce(selected, enabled: glass.motion == .spring, amount: 0.075)
        }
      }
      ToolSidebar(store: store, service: store.mcp)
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
          .dropDestination(for: ClipboardReference.self) { values, _ in
            store.receiveVaultDrop(values.map(\.payload))
          } isTargeted: {
            vaultTargeted = $0
          }
        ForEach(store.library.orderedFolders, id: \.self) { name in
          HStack(spacing: 4) {
            Button {
              store.openCollection(name)
            } label: {
              HStack {
                Label {
                  Text(verbatim: Library.display(name))
                } icon: {
                  CollectionGlyph(icon: store.library.folderIcon(name))
                    .foregroundStyle(Palette.color(accent))
                    .symbolVariant(store.folder == name ? .fill : .none)
                }.lineLimit(1)
                Spacer()
                if store.library.protection(name) != nil {
                  Image(systemName: store.unlockedFolder == name ? "lock.open" : "lock.fill")
                } else {
                  Text(String(store.historyCount(in: name)))
                    .font(.caption).foregroundStyle(colors.secondaryText)
                }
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
          .dropDestination(for: ClipboardReference.self) { values, _ in
            store.addToCollection(name, ids: ClipboardDrag.ids(from: values.map(\.payload)))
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
    .tint(Palette.color(accent))
    .scrollContentBackground(glass.enabled || glass.scene != .none ? .hidden : .automatic)
    .navigationSplitViewColumnWidth(min: 165, ideal: 205, max: 290)
    .sheet(isPresented: Binding(get: { iconTarget != nil }, set: { if !$0 { iconTarget = nil } })) {
      if let name = iconTarget { CollectionEditor(store: store, existing: name) }
    }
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
    if store.library.protection(name) != nil {
      if store.unlockedFolder == name {
        Button("collection_relock", systemImage: "lock.fill") { store.folder = nil }
      } else {
        Button("vault_unlock", systemImage: "lock.open") { store.openCollection(name) }
      }
      Button("collection_unprotect", systemImage: "lock.slash") {
        store.lockRequest = LockRequest(name: name, action: .remove)
      }
    } else {
      Button("collection_lock", systemImage: "lock") {
        store.lockRequest = LockRequest(name: name, action: .create)
      }
      Button("collection_icon", systemImage: "square.grid.3x3") { iconTarget = name }
      Button("rename", systemImage: "pencil") {
        replacement = name
        editing = name
      }.help("rename")
      Button("delete_collection", systemImage: "trash", role: .destructive) { removing = name }
        .help("delete_collection")
    }
  }

}
struct HistoryListCard: View {
  @Environment(\.clipboardGlass) private var glass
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
            .background(colors.panel.opacity(glass.insetOpacity), in: thumbnailShape)
            .clipShape(thumbnailShape)
            .overlay { thumbnailShape.strokeBorder(colors.border).allowsHitTesting(false) }
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            PreviewAddress(item: item)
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
          if let url = item.linkURL, let info = item.preview {
            VStack(alignment: .leading, spacing: 3) {
              Text(verbatim: info.display(url)).fontWeight(.medium).lineLimit(1)
              PreviewAddress(item: item)
            }
          } else {
            Text(verbatim: item.cardText)
              .font(
                .system(size: 13, weight: .medium,
                        design: ["code", "json"].contains(item.kind) ? .monospaced : .default)
              )
              .lineSpacing(2).lineLimit(2)
              .foregroundStyle(item.kind == "url" ? colors.link : colors.text)
          }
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
      shape.fill(colors.card.opacity(glass.cardOpacity(in: colors.scheme))).overlay {
        if selected { shape.fill(accent.opacity(0.10)) }
      }
    }
    .overlay {
      let stroke = glass.enabled && !selected ? AnyShapeStyle(glass.edge) : AnyShapeStyle(selected ? accent : colors.border)
      shape.strokeBorder(stroke, lineWidth: selected ? 1.5 : 1)
        .allowsHitTesting(false)
    }
    .shadow(color: glass.enabled && selected ? accent.opacity(0.14) : .clear, radius: 5, y: 2)
    .animation(glass.enabled ? glass.animation : nil, value: selected)
    .waterBounce(selected, enabled: glass.motion == .spring, amount: 0.044)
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
  @AppStorage("accentColor") private var accentKey = "indigo"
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
    .background(Palette.color(accentKey).opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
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
        .symbolRenderingMode(.monochrome)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(active ? accent.foreground : accent.background)
        .frame(width: 27, height: 27)
        .background(active ? accent.background : .clear, in: Circle())
    }
    .menuStyle(.borderlessButton).menuIndicator(compact ? .hidden : .visible).fixedSize()
    .frame(width: compact ? 36 : nil, height: compact ? 36 : nil)
    .tint(active ? accent.foreground : accent.background)
    .background { if compact { GlassControl() } }
    .accessibilityLabel(Text("filter_by_type"))
    .accessibilityValue(Text(active ? "filter_active" : "all_types"))
    .help(Text(active ? "filter_active" : "filter_by_type"))
  }
}
struct SyntaxField: View {
  @Environment(\.clipboardGlass) private var glass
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
        .background {
          if glass.enabled { GlassControl(focused: focused.wrappedValue) }
          else { RoundedRectangle(cornerRadius: compact ? 11 : 8).fill(.quaternary) }
        }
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

enum CollectionIcon {
  static let symbols = [
    "folder", "tray.full", "archivebox", "bookmark", "star", "heart", "flag", "pin",
    "briefcase", "person", "person.2", "house", "graduationcap", "book", "doc.text", "note.text",
    "chevron.left.forwardslash.chevron.right", "terminal", "curlybraces", "cpu", "desktopcomputer",
    "iphone", "link", "globe", "bubble.left", "envelope", "phone", "calendar", "clock",
    "checkmark.circle", "list.bullet", "lightbulb", "photo", "camera", "film", "music.note",
    "paintbrush", "paintpalette", "pencil", "sparkles", "bolt", "flame", "leaf", "airplane",
    "cart", "creditcard", "gift", "gamecontroller",
  ]

  static func isEmoji(_ value: String) -> Bool {
    guard value.utf8.count <= 64, value.count == 1, let first = value.unicodeScalars.first else {
      return false
    }
    return first.properties.isEmojiPresentation
      || (first.properties.isEmoji && (first.value > 127 || value.unicodeScalars.contains("\u{FE0F}")))
  }

  static func valid(_ value: String) -> Bool {
    value.utf8.count <= 64 && (symbols.contains(value) || isEmoji(value))
  }
}

struct CollectionGlyph: View {
  let icon: String
  var tint: Color? = nil
  var body: some View {
    if CollectionIcon.isEmoji(icon) {
      Text(verbatim: icon)
    } else if let tint {
      Image(systemName: icon).symbolRenderingMode(.monochrome).foregroundStyle(tint)
    } else {
      Image(systemName: icon)
    }
  }
}

struct CollectionEditor: View {
  @AppStorage("accentColor") private var accentKey = "indigo"
  private var accent: Color { Palette.color(accentKey) }
  @ObservedObject var store: Store
  let existing: String?
  @Environment(\.dismiss) private var dismiss
  @State private var title = ""
  @State private var symbol: String
  @State private var emoji: String
  @FocusState private var field: Field?
  private enum Field { case title, emoji }

  init(store: Store, existing: String? = nil) {
    self.store = store
    self.existing = existing
    let icon = existing.map { store.library.folderIcon($0) } ?? "folder"
    _symbol = State(initialValue: CollectionIcon.isEmoji(icon) ? "folder" : icon)
    _emoji = State(initialValue: CollectionIcon.isEmoji(icon) ? icon : "")
  }

  private var icon: String { emoji.isEmpty ? symbol : emoji }
  private var validInput: Bool { emoji.isEmpty || CollectionIcon.isEmoji(emoji) }
  private var name: String { existing ?? title.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var duplicate: Bool { existing == nil && store.library.folders.contains(name) }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 12) {
        CollectionGlyph(icon: validInput ? icon : "folder")
          .font(.system(size: 25, weight: .medium)).foregroundStyle(accent)
          .frame(width: 50, height: 50)
          .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        VStack(alignment: .leading, spacing: 5) {
          Text(existing == nil ? LocalizedStringKey("new_collection") : "collection_icon")
            .font(.headline)
          if let existing {
            Text(verbatim: Library.display(existing)).lineLimit(1).foregroundStyle(.secondary)
          } else {
            TextField("collection_name", text: $title).focused($field, equals: .title)
              .textFieldStyle(.roundedBorder).controlSize(.large)
          }
        }
        Spacer(minLength: 0)
      }
      if duplicate { Text("collection_duplicate").font(.caption).foregroundStyle(.red) }
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(39), spacing: 6), count: 8), spacing: 6) {
        ForEach(CollectionIcon.symbols, id: \.self) { value in
          let selected = value == icon
          Button {
            symbol = value
            emoji = ""
          } label: {
            Image(systemName: value).font(.system(size: 17, weight: .medium))
              .foregroundStyle(selected ? accent : .primary)
              .frame(width: 39, height: 36)
              .background(selected ? accent.opacity(0.15) : Color.primary.opacity(0.05),
                          in: RoundedRectangle(cornerRadius: 9))
              .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? accent : .clear)
              }
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      HStack {
        TextField("collection_emoji", text: $emoji).focused($field, equals: .emoji)
          .textFieldStyle(.roundedBorder).controlSize(.large)
        Button {
          field = .emoji
          DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
        } label: {
          Label("Emoji", systemImage: "face.smiling")
        }
      }
      if !validInput {
        Text("collection_emoji_invalid").font(.caption).foregroundStyle(.red)
      }
      Divider()
      HStack {
        Spacer()
        Button("cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button(existing == nil ? LocalizedStringKey("create") : "save") {
          let saved: Bool
          if let existing {
            saved = store.update { $0.setFolderIcon(icon, for: existing) }
          } else {
            saved = store.createCollection(name, icon: icon)
          }
          if saved { dismiss() }
        }.keyboardShortcut(.defaultAction)
          .disabled(!validInput || name.isEmpty || name.utf16.count > 200 || duplicate
            || (existing != nil && !store.library.folders.contains(name)))
      }
    }
    .padding(22).frame(width: 402).tint(accent)
    .onAppear { if existing == nil { field = .title } }
  }
}

struct HistorySelection {
  var ids = Set<String>()
  var anchor: String?

  mutating func choose(
    _ id: String, modifiers: NSEvent.ModifierFlags, visible: [Clip], current: String?
  ) {
    let toggle = modifiers.contains(.command)
    if ids.isEmpty, let current, visible.contains(where: { $0.id == current }) {
      ids.insert(current)
      anchor = current
    }
    if modifiers.contains(.shift),
       let start = visible.firstIndex(where: { $0.id == anchor }),
       let end = visible.firstIndex(where: { $0.id == id }) {
      let range = visible[min(start, end)...max(start, end)].map(\.id)
      if toggle { ids.formUnion(range) } else { ids = Set(range) }
    } else if toggle && ids.remove(id) != nil {
      anchor = visible.first { ids.contains($0.id) }?.id
    } else {
      if !toggle { ids.removeAll() }
      ids.insert(id)
      anchor = id
    }
  }
}
