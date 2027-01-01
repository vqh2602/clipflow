import SwiftUI

struct ItemRequest: Identifiable {
  enum Mode { case edit, note, preview, assistant, translate, vault, upload }
  let id = UUID()
  let itemID: String
  let mode: Mode
}
extension Clip {
  var plainCopy: Clip? {
    let value = kind == "image" ? ocrText ?? (content == "Image" ? "" : content) : content
    guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return Clip(id: id, content: value, kind: "text")
  }
  func validEdit(_ text: String) -> Bool {
    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (kind != "color" || Swatch.parse(text) != nil)
  }
  mutating func replaceImage(_ bytes: Data) {
    guard image != bytes else { return }
    image = bytes
    imageKey = nil
    cacheOCR(nil)
  }
  var openable: URL? {
    if let linkURL { return linkURL }
    guard kind != "image", kind != "file" else { return nil }
    return AgentQuery.detector.matches(
      in: content, range: NSRange(location: 0, length: content.utf16.count)
    ).compactMap(\.url).first(where: PreviewHTTP.allowedURL)
  }
}

extension Store {
  func request(_ mode: ItemRequest.Mode, for item: Clip) {
    guard library.clips.contains(where: { $0.id == item.id }) else { return }
    if mode == .preview, item.image != nil {
      PictureWindow.show(item: item, store: self)
      return
    }
    showMain()
    itemRequest = ItemRequest(itemID: item.id, mode: mode)
  }
  @discardableResult func saveEdit(
    _ clip: Clip, content: String? = nil, note: String? = nil, image: Data? = nil
  ) -> Bool {
    guard let index = library.clips.firstIndex(where: { $0.id == clip.id }) else { return false }
    let current = library.clips[index]
    if let content,
      !clip.validEdit(content) || current.content != clip.content || current.kind == "image"
    {
      return false
    }
    if note != nil && current.note != clip.note { return false }
    if let image,
      current.image != clip.image || current.kind != "image" || NSImage(data: image) == nil
    {
      return false
    }
    let changedImage = image != nil && image != current.image
    if content == nil && note == nil && !changedImage { return true }
    guard
      update({ data in
        var next = data.clips[index]
        if let note { next.note = note.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let content, content != next.content {
          next.content = content
          next.kind = Clip.classify(content)
          next.metadataJSON = nil
          next.originalFormats = nil
        }
        if let image { next.replaceImage(image) }
        data.clips[index] = next
      })
    else { return false }
    if content != nil || changedImage, policy.accepts(library.clips[index]) {
      sharing.broadcast(library.clips[index], metadata: true)
    }
    return true
  }
  @discardableResult func copyResult(_ value: String?, notice: String = "transformed_copied")
    -> Bool
  {
    guard let value, !value.isEmpty else {
      showNotice(AppLanguage.text("transform_failed"))
      return false
    }
    let result = Clip(content: value, kind: Clip.classify(value), source: "ClipFlow")
    if policy.accepts(result) {
      guard
        update({ data in
          data.record(result, mode: policy.effectiveDuplicateMode)
          policy.prune(&data)
        })
      else { return false }
      if sharing.active,
        let stored = library.clips.first(where: {
          $0.hasSameClipboardContent(as: result)
        })
      {
        sharing.broadcast(stored)
      }
    }
    guard writeClipboard(Clip(content: value, kind: "text")) else { return false }
    showNotice(AppLanguage.text(notice))
    return true
  }
}

struct TextFormatMenu: View {
  let store: Store
  let item: Clip

  var body: some View {
    Menu("text_transform", systemImage: "arrow.triangle.2.circlepath") {
      ForEach(Transform.menuGroups.indices, id: \.self) { index in
        if index > 0 { Divider() }
        ForEach(Transform.menuGroups[index], id: \.self) { op in
          Button(LocalizedStringKey(op.rawValue)) { store.copyResult(op.apply(item.content)) }
        }
      }
    }.help("text_transform")
  }
}

struct Actions: View {
  @ObservedObject var store: Store
  let item: Clip
  var finish: ((Clip?) -> Void)? = nil
  var confirmRemoval: ((Clip) -> Void)? = nil
  @AppStorage("aiEnabled") var aiEnabled = true
  @AppStorage("accentColor") private var collectionAccent = "indigo"
  var body: some View {
    if let url = item.openable {
      Button("open_link", systemImage: "arrow.up.right.square") {
        finish?(nil)
        NSWorkspace.shared.open(url)
      }.help("open_link")
    }
    Button("review_paste", systemImage: "eye") {
      if store.reviewPaste([item]) { finish?(nil) }
    }.help("review_paste")
    if item.kind != "image", item.kind != "file", item.image == nil {
      Menu("tool_format", systemImage: "doc.richtext") {
        ForEach(PasteFormat.allCases, id: \.self) { format in
          Button(format.title) {
            if store.applyFormat(format, clip: item, paste: true) { finish?(nil) }
          }
        }
        Divider()
        Menu("copy") {
          ForEach(PasteFormat.allCases, id: \.self) { format in
            Button(format.title) {
              if store.applyFormat(format, clip: item, paste: false) { finish?(nil) }
            }
          }
        }
      }
    }
    ToolMenuActions(store: store, items: [item]) { finish?(nil) }
    if let plain = item.plainCopy {
      Button("paste_as_plain_text", systemImage: "text.alignleft") {
        if let finish { finish(plain) } else { store.paste(plain, to: store.pasteTarget) }
      }.help("paste_as_plain_text")
    }
    if let finish {
      Button("copy_and_paste", systemImage: "doc.on.doc") { finish(item) }.help("copy_and_paste")
    } else {
      Button("copy", systemImage: "doc.on.doc") { store.copy(item) }.help("copy")
    }
    Divider()
    if item.kind == "color", let swatch = Swatch.parse(item.content) {
      Menu("convert_color", systemImage: "paintpalette") {
        ForEach(swatch.formats, id: \.self) { value in Button(value) { store.copyResult(value) } }
      }.help("convert_color")
    } else if item.kind != "file", item.kind != "image", item.plainCopy != nil {
      TextFormatMenu(store: store, item: item)
    }
    if item.kind == "url" {
      Button("link_cleaner", systemImage: "wand.and.stars") {
        store.copyResult(Transform.cleanLink.apply(item.content), notice: "link_cleaned")
      }.help("link_cleaner")
    }
    Button("edit_clipboard", systemImage: "pencil") { store.request(.edit, for: item) }
      .help("edit_clipboard")
    let noteAction = LocalizedStringKey(item.note.isEmpty ? "add_note" : "edit_note")
    Button(noteAction, systemImage: "note.text") { store.request(.note, for: item) }.help(noteAction)
    FileUploadButton(store: store, item: item)
    if item.image != nil {
      Button("extract_ocr", systemImage: "text.viewfinder") { store.recognize(item) }.disabled(
        store.recognizing.contains(item.id)).help("extract_ocr")
      Button("upload_cloud", systemImage: "icloud.and.arrow.up") {
        store.request(.upload, for: item)
      }.help("upload_cloud")
    } else {
      Button("translate_text", systemImage: "globe") { store.request(.translate, for: item) }
        .help("translate_text")
    }
    if aiEnabled {
      Button("ask_ai", systemImage: "sparkles") { store.request(.assistant, for: item) }
        .help("ask_ai")
    }
    Divider()
    let pinAction = LocalizedStringKey(item.pinned ? "unpin" : "pin")
    Button(
      pinAction,
      systemImage: item.pinned ? "pin.slash" : "pin"
    ) { store.modify(item) { $0.pinned.toggle() } }.help(pinAction)
    if store.library.folders.isEmpty && store.library.vault == nil {
      Button("add_to_collection", systemImage: "folder.badge.plus") {
        if finish != nil {
          store.showNotice(AppLanguage.text("no_collections"))
        } else {
          store.creatingCollection = true
        }
      }.help("add_to_collection")
    } else {
      Menu("add_to_collection", systemImage: "folder.badge.plus") {
        ForEach(store.library.orderedFolders, id: \.self) { name in
          Toggle(isOn: Binding(
              get: {
                store.library.clips.first(where: { $0.id == item.id })?.folders.contains(name)
                  == true
              },
              set: { on in
                if on {
                  _ = store.addToCollection(name, ids: [item.id])
                } else if let current = store.library.clips.first(where: { $0.id == item.id }),
                  current.folders.contains(name)
                {
                  store.modify(current) { $0.folders.remove(name) }
                }
              })) {
            Label { Text(verbatim: Library.display(name)) } icon: {
              CollectionGlyph(icon: store.library.folderIcon(name), tint: Palette.color(collectionAccent))
            }
          }
        }
        if store.library.vault != nil {
          if !store.library.folders.isEmpty { Divider() }
          Button("vault_title", systemImage: "lock") { store.request(.vault, for: item) }
            .help("Move to Vault")
        }
      }.help("add_to_collection")
    }
    Divider()
    Button("preview", systemImage: "eye") {
      if item.image != nil { finish?(nil) }
      store.request(.preview, for: item)
    }.help("preview")
    ClipShareButton(item: item)
    SendToPeer(sharing: store.sharing, item: item)
    Button("delete", systemImage: "trash", role: .destructive) {
      if let confirmRemoval { confirmRemoval(item) } else { store.deletion = item }
    }.help("delete")
  }
}

struct DetailQuickActions: View {
  @ObservedObject var store: Store
  let item: Clip
  let translate: () -> Void

  var body: some View {
    Button("edit_clipboard", systemImage: "pencil") { store.request(.edit, for: item) }
      .help("edit_clipboard")
    if item.kind == "url", let url = item.linkURL {
      Button("open_in_browser", systemImage: "arrow.up.right.square") {
        NSWorkspace.shared.open(url)
      }.help("open_in_browser")
    }
    if item.kind == "file" {
      let files = FileSummary(item.fileURLs).available
      Button("show_in_folder", systemImage: "folder") {
        let existing = FileSummary(files).available
        if !existing.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(existing) }
      }.disabled(files.isEmpty).help("show_in_folder")
    } else if item.kind != "image" && item.image == nil {
      Button("translate_text", systemImage: "globe", action: translate).help("translate_text")
    }
    let label = LocalizedStringKey(item.pinned ? "unpin" : "pin")
    Button(label, systemImage: item.pinned ? "pin.fill" : "pin") {
      store.modify(item) { $0.pinned.toggle() }
    }.help(label)
  }
}

enum ClipSharePayload {
  case image(Data)
  case url(URL)
  case files([URL])
  case text(String)

  init?(_ item: Clip) {
    let content = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
    switch item.kind {
    case "image":
      if let data = item.image, PictureMetadata(data) != nil {
        self = .image(data)
        return
      }
      if let url = URL(string: content), PreviewHTTP.allowedURL(url) {
        self = .url(url)
        return
      }
      if content == "Image" { return nil }
    case "url":
      if let url = item.linkURL {
        self = .url(url)
        return
      }
    case "file":
      let files = FileSummary(item.fileURLs).available
      if !files.isEmpty {
        self = .files(files)
        return
      }
    default: break
    }
    guard !content.isEmpty else { return nil }
    self = .text(content)
  }
}

struct ClipShareButton: View {
  let item: Clip

  var body: some View {
    Group { shareLink }.help("share_clipboard")
  }

  @ViewBuilder private var shareLink: some View {
    switch ClipSharePayload(item) {
    case .image(let data):
      if let image = NSImage(data: data) {
        ShareLink(
          item: Image(nsImage: image),
          preview: SharePreview("ClipFlow", image: Image(nsImage: image))
        ) { label }
      }
    case .url(let url): ShareLink(item: url) { label }
    case .files(let urls): ShareLink(items: urls) { label }
    case .text(let text): ShareLink(item: text) { label }
    case nil: EmptyView()
    }
  }

  private var label: some View {
    Label("share_clipboard", systemImage: "square.and.arrow.up")
  }
}

struct ItemSheet: View {
  @ObservedObject var store: Store
  let request: ItemRequest
  @Environment(\.dismiss) var dismiss
  var body: some View {
    if let item = store.library.clips.first(where: { $0.id == request.itemID }) {
      switch request.mode {
      case .vault: VaultView(store: store, incoming: item)
      case .assistant:
        Assistant(
          store: store, clip: item, text: item.image == nil ? item.content : item.imageContext)
      case .translate:
        TranslationView(source: item.content, store: store)
      case .upload:
        VStack(spacing: 16) {
          if let bytes = item.image, let image = NSImage(data: bytes) {
            Image(nsImage: image).resizable().scaledToFit()
          }
          HStack {
            Button("cancel") { dismiss() }
            UploadButton(store: store, item: item, onFinish: { dismiss() })
          }
        }.padding().frame(width: 460, height: 330)
      case .preview: ItemPreview(store: store, item: item)
      case .note: NoteEditor(store: store, item: item)
      case .edit:
        if item.kind == "image" {
          ImageEditor(item: item) { original, bytes in
            guard store.saveEdit(original, image: bytes) else { return false }
            store.showNotice(AppLanguage.text("clipboard_updated"))
            return true
          }
        } else {
          ItemEditor(store: store, item: item)
        }
      }
    } else {
      VStack {
        Text("clipboard_update_failed")
        Button("Close") { dismiss() }
      }.padding()
    }
  }
}
struct ItemEditor: View {
  @ObservedObject var store: Store
  let item: Clip
  @State private var draft = ""
  @State private var original: Clip?
  @State private var failed = false
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("edit_clipboard").font(.title2.bold())
      if item.kind == "color" {
        if let swatch = Swatch.parse(draft) {
          RoundedRectangle(cornerRadius: 12).fill(swatch.color)
          SwatchEditor(swatch: swatch, draft: $draft)
        } else {
          Text("invalid_color_code").foregroundStyle(.red)
        }
        TextField("color", text: $draft)
      } else {
        TextEditor(text: $draft).font(
          .system(size: 15, design: ["code", "json"].contains(item.kind) ? .monospaced : .default)
        ).disableAutocorrection(true)
      }
      if item.kind != "color" {
        HStack {
          Menu("Transform") {
            ForEach(Transform.allCases, id: \.self) { operation in
              Button(LocalizedStringKey(operation.rawValue)) {
                if let result = operation.apply(draft) {
                  draft = result
                  failed = false
                } else {
                  store.message = AppLanguage.text("Invalid input.")
                }
              }
            }
          }
          if let result = Calculator.evaluate(draft) {
            CalculationResultLabel(result: result).textSelection(.enabled)
            Button("Use result") { draft = result }
          }
        }
      }
      ItemStats(value: draft)
      if failed { Text("clipboard_update_failed").foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("save") {
          guard let original,
            store.saveEdit(original, content: draft)
          else {
            failed = true
            return
          }
          store.showNotice(AppLanguage.text("clipboard_updated"))
          dismiss()
        }.disabled(!item.validEdit(draft)).keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 550, height: 435).onAppear {
      original = item
      draft = item.content
    }
  }
}
struct ItemStats: View {
  let value: String
  var body: some View {
    HStack(spacing: 12) {
      Text(String(value.count) + " " + AppLanguage.text("characters"))
      Text(
        String(value.split(whereSeparator: \.isWhitespace).count) + " " + AppLanguage.text("words"))
      Text(String(value.components(separatedBy: "\n").count) + " " + AppLanguage.text("lines"))
    }.font(.caption).foregroundStyle(.secondary)
  }
}
struct ItemPreview: View {
  @ObservedObject var store: Store
  let item: Clip
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label(item.typeLabel, systemImage: Clip.symbol(item.kind)).font(.headline)
        Text(item.source).lineLimit(1).foregroundStyle(.secondary)
        Spacer()
        Button("copy") { store.copy(item) }.disabled(item.kind == "image" && item.image == nil)
        Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      if item.kind == "image" {
        ContentUnavailableView("image_not_found", systemImage: "photo.badge.exclamationmark")
      } else {
        if let url = item.linkURL { WebCard(store: store, item: item, url: url, expanded: true, requested: true) }
        if item.kind == "file" { FileCard(item: item, expanded: true) }
        if item.kind == "color", let swatch = Swatch.parse(item.content) {
          RoundedRectangle(cornerRadius: 10).fill(swatch.color).frame(height: 140)
        }
        ScrollView {
          Text(item.content).textSelection(.enabled).font(
            .system(
              size: 16, design: ["code", "json"].contains(item.kind) ? .monospaced : .default)
          ).frame(maxWidth: .infinity, alignment: .leading)
        }
        ItemStats(value: item.content)
      }
      if !item.note.isEmpty {
        Label("note", systemImage: "note.text").font(.headline)
        ScrollView {
          Text(verbatim: item.note).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }.frame(idealHeight: 84, maxHeight: 112)
      }
    }.padding(20).frame(width: 660, height: 490)
  }
}
