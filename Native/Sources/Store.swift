import ApplicationServices
import Carbon.HIToolbox
import Combine
import OSLog
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Store: ObservableObject {
  private static let pasteLog = Logger(subsystem: "com.clipflow.native", category: "QuickPaste")
  @Published private(set) var library = Library() {
    didSet { rebuildHistory() }
  }
  @Published var lockRequest: LockRequest?
  @Published var unlockedFolder: String? {
    didSet { rebuildHistory() }
  }
  private(set) var publicLibrary = Library()
  private var historyClips: [Clip] = []
  private func rebuildHistory() {
    historyRevision &+= 1
    publicLibrary = library.excludingProtected()
    if !queue.ids.isEmpty { queue.prune(Set(publicLibrary.clips.map(\.id))) }
    mcp.checkGrant(in: publicLibrary.clips)
    historyClips = publicLibrary.clips
    if let name = unlockedFolder, library.protection(name) != nil {
      historyClips = library.clips.filter { clip in
        clip.folders.contains(name) || !clip.folders.contains { library.protection($0) != nil }
      }
    }
    historyIndex = HistoryIndex(historyClips)
    if let review = pasteReview, !review.isCurrent { review.close() }
    historyFilters.removeAll(keepingCapacity: true)
  }
  private(set) var historyRevision = 0
  private var historyIndex = HistoryIndex()
  private var historyFilters: [QuickFilter: [Clip]] = [:]
  var historySources: [String] { historyIndex.sources }

  func historyItem(_ id: String) -> Clip? {
    historyIndex.position(of: id).map { historyClips[$0] }
  }

  func publicItem(_ id: String) -> Clip? {
    guard let item = historyItem(id),
          !item.folders.contains(where: { library.protection($0) != nil }) else { return nil }
    return item
  }

  func historyCount(in folder: String) -> Int {
    historyIndex.count(in: folder)
  }

  func filteredHistory(_ filter: QuickFilter) -> [Clip] {
    if filter == QuickFilter() { return publicLibrary.clips }
    if let cached = historyFilters[filter] { return cached }
    let result: [Clip]
    if let name = unlockedFolder, filter.section != .folder(name) {
      result = publicLibrary.clips.filter(filter.permits)
    } else {
      result = historyIndex.clips(matching: filter, in: historyClips)
    }
    if historyFilters.count >= 8 { historyFilters.removeAll(keepingCapacity: true) }
    historyFilters[filter] = result
    return result
  }

  func historyResults(for request: QuickSearchRequest, search: QuickSearchResults) -> [Clip] {
    if request.query.isEmpty { return filteredHistory(request.filter) }
    guard request.revision == historyRevision else { return [] }
    return search.displayed(for: request, in: publicLibrary.clips)
  }
  @Published var message: String? {
    didSet { pastePermissionNeeded = false }
  }
  private(set) var pastePermissionNeeded = false
  var vaultDestination: NSRunningApplication?
  @Published var showVault = false {
    didSet { if !showVault { vaultDestination = nil } }
  }
  @Published var deletion: Clip?
  @Published var itemRequest: ItemRequest?
  @Published var creatingCollection = false
  @Published private(set) var notice: String?
  private var noticeTask: Task<Void, Never>?
  var openMain: (() -> Void)?
  func showMain() {
    panel?.orderOut(nil)
    openMain?()
    NSApp.activate(ignoringOtherApps: true)
    keys.mainWindow?.makeKeyAndOrderFront(nil)
  }
  func showNotice(_ value: String) {
    noticeTask?.cancel()
    notice = value
    noticeTask = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(2)) } catch { return }
      self?.notice = nil
    }
  }
  @Published var policy: HistoryPolicy =
    UserDefaults.standard.data(forKey: "policy").flatMap {
      try? JSONDecoder().decode(HistoryPolicy.self, from: $0)
    } ?? HistoryPolicy()
  {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(policy), forKey: "policy") }
  }
  @Published private(set) var activeSmart: UUID?
  @Published var query = "" {
    didSet { if oldValue != query { activeSmart = nil } }
  }
  @Published var selected: String?
  @Published var typeFilters = Set<String>()
  @Published var filter = "All"
  @Published var folder: String? {
    didSet {
      if folder != nil { leaveSmart() }
      if folder != unlockedFolder { relock() }
    }
  }
  @Published var monitoring = UserDefaults.standard.bool(forKey: "monitoring") {
    didSet {
      UserDefaults.standard.set(monitoring, forKey: "monitoring")
      change = board.changeCount
    }
  }
  let transfers = TransferCenter()
  private let board: NSPasteboard
  var clipboardRevision: Int { board.changeCount }
  private var change = 0
  private var timer: Timer?
  let sharing: Sharing
  let mcp = MCPService()
  @Published var toolRequest: ToolRequest?
  @Published var queue = ClipQueue()
  @Published private(set) var tools = LocalTools()
  private var toolsFile: URL { storage.directory.appending(path: "clipboard-tools.plist") }

  @discardableResult func savePreset(_ preset: ClipPreset, smart: Bool, remove: Bool = false) -> Bool {
    var next = tools
    guard next.change(preset, smart: smart, remove: remove) else { return false }
    do {
      try FileManager.default.createDirectory(at: storage.directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      try PropertyListEncoder().encode(next).write(to: toolsFile, options: .atomic)
      tools = next
      if smart && activeSmart == preset.id {
        if remove { leaveSmart() } else { useSearch(preset) }
      }
      return true
    } catch { return false }
  }

  func openTool(_ action: ToolRequest.Action, items: [Clip] = [], preset: ClipPreset? = nil) {
    if Notch.shared.expanded { Notch.shared.expand(false) }
    showMain()
    toolRequest = ToolRequest(action: action, ids: items.map(\.id), preset: preset)
  }

  func useSearch(_ preset: ClipPreset) {
    applyQuickFilter(QuickFilter())
    query = preset.body
    activeSmart = preset.id
    selected = nil
  }

  func leaveSmart() {
    guard activeSmart != nil else { return }
    activeSmart = nil
    query = ""
  }

  func enqueue(_ items: [Clip]) {
    guard !items.isEmpty, items.allSatisfy({ publicItem($0.id) == $0 }) else { return }
    let ids = items.map(\.id)
    queue.append(ids)
    if Notch.isEnabled(), Notch.shared.config.tabs.contains(.clipboard) {
      Notch.shared.tab = .clipboard
      Notch.shared.expand(true)
    } else { openTool(.queue) }
  }

  func pasteNext() { pasteNext(to: pasteTarget) }

  func pasteNext(to target: NSRunningApplication?) {
    guard let id = queue.current, let item = publicItem(id),
          PasteAttempt.filesAvailable([item]) else { message = AppLanguage.text("preview_file_missing"); return }
    guard let target else { message = AppLanguage.text("paste_destination_missing"); return }
    sendPaste(to: target, queued: item)
  }

  @discardableResult func applyFormat(_ format: PasteFormat, clip: Clip, paste: Bool) -> Bool {
    guard historyItem(clip.id) == clip, let value = format.payload(clip), writeObjects([value]) else { return false }
    if paste { sendPaste(to: pasteTarget) } else { showNotice(AppLanguage.text("copied")) }
    return true
  }

  let keys = Shortcuts()
  @Published var focusSearch = false
  private let storage: Storage
  var chatFile: URL { storage.directory.appendingPathComponent("conversations.plist") }
  private var writable = true
  var visible: [Clip] {
    let candidates = filteredHistory(quickFilter)
    guard !query.isEmpty else { return candidates }
    return candidates.filter(HistorySearch(query).matches)
  }
  init(
    storage: Storage = Storage(
      directory: URL.applicationSupportDirectory.appending(path: "com.clipflow.native")),
    board: NSPasteboard = .general, sharing: Sharing? = nil
  ) {
    self.storage = storage
    self.board = board
    self.sharing = sharing ?? Sharing()
    self.sharing.store = self
    do { tools = try LocalTools.read(toolsFile) } catch { message = error.localizedDescription }
    guard NSClassFromString("XCTestCase") == nil,
      ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    else { return }
    do {
      try loadHistory()
    } catch {
      writable = false
      message = error.localizedDescription
      return
    }
    change = board.changeCount
    trackTarget(NSWorkspace.shared.frontmostApplication)
    activation = NSWorkspace.shared.notificationCenter.publisher(
      for: NSWorkspace.didActivateApplicationNotification
    )
    .receive(on: DispatchQueue.main).sink { [weak self] note in
      self?.trackTarget(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }
    Notch.shared.store = self
    if Notch.isEnabled() { Notch.shared.show(true) }
    timer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.poll() }
    }
    self.sharing.restart()
    if UserDefaults.standard.bool(forKey: "clipboardMCP") { mcp.setEnabled(true, store: self) }
    keys.install(self)
    if !keys.error.isEmpty { message = keys.error }
  }
  func loadHistory(now: Date = Date()) throws {
    library = try storage.load()
    if !FileManager.default.fileExists(atPath: storage.file.path) {
      library.folders = Set(Library.defaults)
      library.folderSortOrders = Dictionary(
        uniqueKeysWithValues: Library.defaults.enumerated().map { ($0.element, $0.offset) })
    }
    cleanHistory(now: now)
  }

  @discardableResult func cleanHistory(now: Date = Date()) -> Bool {
    var history = library
    policy.prune(&history, now: now)
    guard history.clips.count != library.clips.count else { return true }
    return update { $0.clips = history.clips }
  }

  @discardableResult func clearHistory(_ scope: HistoryClearScope) -> Bool {
    update { scope.remove(from: &$0) }
  }

  @discardableResult func update(remote: Bool = false, _ edit: (inout Library) -> Void) -> Bool {
    guard writable else {
      message = "History could not be opened. Writes are disabled."
      return false
    }
    let old = library
    var next = library
    edit(&next)
    do {
      try storage.save(&next)
      library = next
      if let selected, !next.clips.contains(where: { $0.id == selected }) { self.selected = nil }
      if let folder, !next.folders.contains(folder) { self.folder = nil }
      if !remote && (old.folders != next.folders || old.folderSortOrders != next.folderSortOrders
        || old.folderIcons != next.folderIcons) {
        sharing.foldersChanged(old: old, new: next)
      }
      return true
    } catch {
      message = error.localizedDescription
      return false
    }
  }
  func modify(_ clip: Clip, _ edit: (inout Clip) -> Void) {
    update { data in
      if let index = data.clips.firstIndex(where: { $0.id == clip.id }) { edit(&data.clips[index]) }
    }
    if let current = library.clips.first(where: { $0.id == clip.id }),
      current.pinned != clip.pinned || current.folders != clip.folders
    {
      sharing.broadcast(current, metadata: true)
    }
  }
  func poll() {
    guard board.changeCount != change else { return }
    change = board.changeCount
    guard monitoring else { return }
    let app = NSWorkspace.shared.frontmostApplication
    if policy.windows, let app, HistoryPolicy.isSensitiveContext(app) { return }
    let excluded = UserDefaults.standard.string(forKey: "excluded") ?? ExcludedApplications.defaults
    guard
      !ExcludedApplications.matches(app?.localizedName ?? "", exclusions: excluded),
      var item = Self.readClipboardForHistory(board, imageLimit: policy.imageByteLimit),
      board.changeCount == change
    else { return }
    item.source = app?.localizedName ?? ""
    guard policy.accepts(item) else { return }
    let saved = update { data in
      data.record(item, mode: policy.effectiveDuplicateMode)
      policy.prune(&data)
    }
    if saved, sharing.active,
      let current = library.clips.first(where: {
        $0.hasSameClipboardContent(as: item)
      })
    {
      sharing.broadcast(current)
    }
  }
  static func readClipboardForHistory(_ board: NSPasteboard, imageLimit: Int) -> Clip? {
    let types = Set(board.types ?? [])
    let ignoredTypes: Set<NSPasteboard.PasteboardType> = [
      .init("org.nspasteboard.ConcealedType"), .init("org.nspasteboard.TransientType"),
      .init("com.agilebits.onepassword"),
    ]
    guard types.isDisjoint(with: ignoredTypes),
      let clip = readClipboard(board, imageLimit: imageLimit)
    else { return nil }
    if clip.content.contains(ClipboardMCP.tokenPrefix) || clip.content.contains("CLIPFLOW_ACCESS_TOKEN") {
      return nil
    }
    if types.contains(.init("org.nspasteboard.AutoGeneratedType")), clip.kind != "image" {
      return nil
    }
    return clip
  }

  static func readClipboard(_ board: NSPasteboard, imageLimit: Int = .max) -> Clip? {
    let files = (board.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
      .filter(\.isFileURL)
    if files.isEmpty, let formats = OriginalFormats(board),
       let value = board.string(forType: .string) ?? formats.plainText,
       !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return Clip(content: value, kind: Clip.classify(value), originalFormats: formats)
    }
    let singleImageFile = files.count == 1
      && UTType(filenameExtension: files[0].pathExtension)?.conforms(to: .image) == true
    if (files.isEmpty || singleImageFile), let bytes = readImage(board, limit: imageLimit) {
      return Clip(content: board.string(forType: .string) ?? "Image", kind: "image", image: bytes)
    }
    if !files.isEmpty {
      let paths = files.map { file in
        let path = file.path
        if path.contains(where: \.isNewline)
          || path != path.trimmingCharacters(in: .whitespacesAndNewlines)
        {
          return file.absoluteString
        }
        return path
      }
      return Clip(content: paths.joined(separator: "\n"), kind: "file")
    }
    let text = board.string(forType: .string)
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return nil
    }
    return Clip(content: text, kind: Clip.classify(text))
  }

  private static func readImage(_ board: NSPasteboard, limit: Int) -> Data? {
    let preferred: [NSPasteboard.PasteboardType] = [
      .png, .init("Apple PNG pasteboard type"), .tiff, .init("NeXT TIFF v4.0 pasteboard type"),
    ]
    let items = board.pasteboardItems ?? []
    // The board can advertise synthesized TIFF even when the producer supplied JPEG.
    let advertised = items.isEmpty ? board.types ?? [] : items.flatMap(\.types)
    let otherFormats = advertised.filter {
      !preferred.contains($0) && UTType($0.rawValue)?.conforms(to: .image) == true
    }
    var oversized: Data?
    var largeTIFF: Data?
    for type in preferred + otherFormats where advertised.contains(type) {
      let bytes = items.isEmpty ? board.data(forType: type)
        : items.first(where: { $0.types.contains(type) })?.data(forType: type)
      guard let bytes, let metadata = PictureMetadata(bytes) else {
        continue
      }
      if bytes.count <= limit { return bytes }
      if oversized == nil { oversized = bytes }
      if largeTIFF == nil, metadata.type == .tiff { largeTIFF = bytes }
    }
    guard let largeTIFF, let png = PictureMetadata.pngFromTIFF(largeTIFF), png.count <= limit else {
      return oversized
    }
    return png
  }

  @discardableResult func copyPrivate(_ item: Clip) -> Bool {
    let payload = NSPasteboardItem()
    if let bytes = item.image, let data = NSImage(data: bytes)?.tiffRepresentation {
      guard payload.setData(data, forType: .tiff) else { return false }
    } else {
      guard item.kind != "image", payload.setString(item.content, forType: .string) else {
        return false
      }
    }
    guard payload.setString("", forType: .init("org.nspasteboard.ConcealedType")) else {
      return false
    }
    board.clearContents()
    guard board.writeObjects([payload]) else { return false }
    change = board.changeCount
    let revision = change
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
      if let self, self.board.changeCount == revision { self.board.clearContents() }
    }
    return true
  }
  private func pasteboardObjects(
    _ item: Clip, attachment: Bool = false, fileURLsOnly: Bool = false
  ) -> [NSPasteboardItem]? {
    let objects: [NSPasteboardItem]
    if item.kind == "image" || item.image != nil {
      guard let bytes = item.image, let metadata = PictureMetadata(bytes),
        let image = NSImage(data: bytes)
      else {
        message = AppLanguage.text("image_not_found")
        return nil
      }
      let payload = NSPasteboardItem()
      if attachment {
        guard let type = metadata.type, let url = try? ClipboardDrag.temporaryImage(bytes, type: type),
              payload.setString(url.absoluteString, forType: .fileURL) else {
          message = AppLanguage.text("copy_failed")
          return nil
        }
        // Some chat clients stop at the first bitmap and discard all remaining files.
        if fileURLsOnly { return [payload] }
      }
      var wroteImage = false
      if metadata.type == .png {
        wroteImage = payload.setData(bytes, forType: .png)
      }
      if let tiff = metadata.type == .tiff ? bytes : image.tiffRepresentation,
        payload.setData(tiff, forType: .tiff)
      {
        wroteImage = true
      }
      guard wroteImage else {
        message = AppLanguage.text("copy_failed")
        return nil
      }
      if !attachment, item.content != "Image",
        !item.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        guard payload.setString(item.content, forType: .string) else {
          message = AppLanguage.text("copy_failed")
          return nil
        }
      }
      objects = [payload]
    } else if item.kind == "file", case let files = item.pasteboardFileURLs, !files.isEmpty {
      var payloads: [NSPasteboardItem] = []
      for file in files {
        let payload = NSPasteboardItem()
        guard payload.setString(file.absoluteString, forType: .fileURL),
          attachment || !payloads.isEmpty || payload.setString(item.content, forType: .string)
        else {
          message = AppLanguage.text("copy_failed")
          return nil
        }
        payloads.append(payload)
      }
      objects = payloads
    } else if attachment {
      message = AppLanguage.text("preview_file_missing")
      return nil
    } else {
      let value = NSPasteboardItem()
      guard value.setString(item.content, forType: .string) else {
        message = AppLanguage.text("copy_failed")
        return nil
      }
      objects = [value]
    }
    return objects
  }

  @discardableResult func writeClipboard(_ item: Clip) -> Bool {
    guard let objects = pasteboardObjects(item) else { return false }
    return writeObjects(objects)
  }

  func attachmentPayloads(
    for selection: ClipboardSelection, mode: ClipboardSelection.Mode
  ) -> [NSPasteboardItem]? {
    guard mode != .text else { return [] }
    var attachments = [NSPasteboardItem]()
    for item in selection.attachments {
      guard let payload = pasteboardObjects(item, attachment: true,
        fileURLsOnly: selection.attachments.count > 1 || mode == .combined) else { return nil }
      attachments += payload
    }
    return attachments
  }

  @Published var pasteReview: PasteReview?

  @discardableResult func reviewPaste(_ items: [Clip], mode: ClipboardSelection.Mode? = nil,
                                    editor: ChatEditor? = nil) -> Bool {
    guard !items.isEmpty, items.allSatisfy({ historyItem($0.id) == $0 }) else { return false }
    pasteReview?.close()
    pendingPaste?.cancel()
    panel?.orderOut(nil)
    if Notch.shared.expanded { Notch.shared.expand(false) }
    let review = PasteReview(store: self, items: items, target: editor?.app ?? pasteTarget,
                             mode: mode, editor: editor)
    pasteReview = review
    review.present()
    return true
  }

  func pasteDrop(_ group: [Clip], into editor: ChatEditor) {
    reviewPaste(group, mode: .chat, editor: editor)
  }

  func submitReview(_ review: PasteReview, items: [Clip], copyOnly: Bool) {
    guard pasteReview === review, review.isCurrent, !items.isEmpty else { return }
    if copyOnly {
      if transferSelection(items, paste: false) { review.close() }
      else { review.error = "copy_failed" }
      return
    }
    guard let target = review.target, !target.isTerminated,
          target.processIdentifier != getpid(), board.name == NSPasteboard.general.name
    else { review.error = "paste_destination_missing"; return }
    guard PastePermissions.current.method(scopedAccess: PastePermissions.supportsScopedAccess) != nil
    else { review.error = "paste_permissions_missing"; return }
    let selection = ClipboardSelection(items)
    guard let files = attachmentPayloads(for: selection, mode: .chat) else {
      review.error = "preview_file_missing"
      return
    }
    let pid = target.processIdentifier
    let revision = board.changeCount
    let previous = NSWorkspace.shared.frontmostApplication?.processIdentifier
    if let previous, previous != getpid(), previous != pid {
      review.error = "paste_destination_inactive"
      return
    }
    review.begin(items)
    pendingPaste?.cancel()
    pendingPaste = Task { [weak self, weak review] in
      guard let self, let review else { return }
      defer { review.finish() }
      guard !Task.isCancelled, target.isActive || target.activate(options: []) else { return }
      var ready = false
      await PasteActivation.afterActivation {
        guard self.board.changeCount == revision, !target.isTerminated else { return .cancel }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if target.isActive && front == pid { return .ready }
        return front == nil || front == previous ? .waiting : .cancel
      } paste: { ready = true }
      guard ready, !Task.isCancelled, review.editor?.focus() ?? true else { return }
      var focus = review.editor?.element ?? Self.focusedElement(pid)
      if let previous = review.webFocus {
        guard let current = focus, previous.restore(from: current, pasted: review.deliveredText) else { return }
        // Chromium acknowledges AXFocused before the web composer accepts paste.
        // Require several consecutive focus samples without any clipboard change.
        var stable = 0
        var restored = false
        await PasteActivation.afterActivation {
          guard self.pasteReview === review, self.board.changeCount == revision,
                target.isActive, !target.isTerminated, !IsSecureEventInputEnabled(),
                NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return .cancel }
          guard let node = Self.focusedElement(pid), previous.matches(node, pasted: review.deliveredText) else {
            stable = 0
            return .waiting
          }
          focus = node
          stable += 1
          return stable >= 5 ? .ready : .waiting
        } paste: { restored = true }
        guard restored, !Task.isCancelled else { return }
        if let focus { review.webFocus = ChatEditor.WebFocus(focus) ?? previous }
      } else if review.editor == nil, let current = focus {
        review.webFocus = ChatEditor.WebFocus(current)
      }
      @MainActor func valid(_ expected: Int) -> Bool {
        guard !Task.isCancelled, self.pasteReview === review, review.isCurrent,
              !IsSecureEventInputEnabled(), !target.isTerminated,
              !(self.policy.windows && HistoryPolicy.isSensitiveContext(target, checkingPasteTarget: true))
        else { return false }
        if let focus {
          guard let current = Self.focusedElement(pid) else { return false }
          if let web = review.webFocus {
            let text = review.attempt?.sentText == true ? selection.text : review.deliveredText
            guard web.matches(current, pasted: text) else { return false }
            if !CFEqual(current, web.editor) { review.webFocus = ChatEditor.WebFocus(current) ?? web }
          } else if !CFEqual(current, focus) { return false }
        }
        return PasteAttempt.canContinue(expected: expected, actual: self.board.changeCount,
          active: target.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid)
      }
      let delay: Duration = review.webFocus == nil ? .milliseconds(400) : .milliseconds(750)
      await self.deliverReview(review, revision: revision, attachments: files, delay: delay, valid: valid) {
        guard let method = self.pasteMethod() else { return false }
        return self.postPaste(target, method: method, revision: self.change)
      }
    }
  }

  // Dispatch only the reviewed payload. Keep the revision of our own write across the
  // suspension so a copy from another application always wins.
  func deliverReview(_ review: PasteReview, revision: Int, attachments: [NSPasteboardItem],
                     delay: Duration = .milliseconds(400),
                     valid: @MainActor (Int) -> Bool, dispatch: @MainActor () -> Bool) async {
    guard let selection = review.attempt?.selection,
          selection.attachments.isEmpty == attachments.isEmpty else { return }
    var expected = revision
    if let text = selection.text {
      guard !Task.isCancelled, valid(expected), board.changeCount == expected,
            writeClipboard(Clip(content: text, kind: "text")), dispatch() else { return }
      expected = change
      review.attempt?.sentText = true
      if !attachments.isEmpty {
        do { try await Task.sleep(for: delay) } catch { return }
      }
    }
    if !attachments.isEmpty {
      guard !Task.isCancelled, PasteAttempt.filesAvailable(selection.attachments),
            valid(expected), board.changeCount == expected,
            writeObjects(attachments), dispatch() else { return }
      review.attempt?.sentFiles = true
    }
  }

  func dismissReview(_ review: PasteReview) {
    guard pasteReview === review else { return }
    if review.sending { pendingPaste?.cancel() }
    pasteReview = nil
  }

  private func pasteChat(_ selection: ClipboardSelection, attachments: [NSPasteboardItem],
                         to target: NSRunningApplication?, requiredFocus: AXUIElement? = nil) -> Bool {
    guard !attachments.isEmpty, let text = selection.text,
          writeClipboard(Clip(content: text, kind: "text")) else { return false }
    sendPaste(to: target, followUp: attachments, requiredFocus: requiredFocus)
    return true
  }

  @discardableResult func transferSelection(
    _ items: [Clip], paste: Bool, chat: Bool = false, attachmentsOnly: Bool = false
  ) -> Bool {
    guard let first = items.first else { return false }
    let target = pasteTarget
    if items.count == 1 && !attachmentsOnly {
      guard writeClipboard(first) else { return false }
    } else {
      let selection = ClipboardSelection(items)
      let mode = selection.mode(paste: paste, bundle: target?.bundleIdentifier,
                                name: target?.localizedName, chat: chat)
      guard let attachments = attachmentPayloads(for: selection, mode: mode) else { return false }
      switch mode {
      case .chat:
        return pasteChat(selection, attachments: attachments, to: target)
      case .text:
        guard let text = selection.text, writeClipboard(Clip(content: text, kind: "text")) else { return false }
      case .combined, .files:
        // Finder requires a file URL on every item. Offer the complete string
        // once, as an alternate representation, never a list of local paths.
        if mode == .combined, let text = selection.text {
          guard attachments.first?.setString(text, forType: .string) == true else { return false }
        }
        guard !attachments.isEmpty, writeObjects(attachments) else { return false }
      }
    }
    if paste { sendPaste(to: target) }
    else { showNotice(AppLanguage.text("copied")) }
    return true
  }

  private func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
    board.clearContents()
    let success = board.writeObjects(objects)
    change = board.changeCount
    if !success { message = AppLanguage.text("copy_failed") }
    return success
  }

  @discardableResult func copy(_ item: Clip) -> Bool {
    guard writeClipboard(item) else { return false }
    if board.name == NSPasteboard.general.name,
      UserDefaults.standard.object(forKey: "soundEnabled") as? Bool ?? true
    {
      NSSound(named: "Pop")?.play()
    }
    if UserDefaults.standard.bool(forKey: "closeAfterCopy") { keys.mainWindow?.orderOut(nil) }
    if library.clips.contains(where: { $0.id == item.id }) {
      update { data in
        guard let i = data.clips.firstIndex(where: { $0.id == item.id }) else { return }
        var original = data.clips.remove(at: i)
        original.date = Date()
        original.count += 1
        data.clips.insert(original, at: 0)
      }
    }
    return true
  }
  @Published private(set) var recognizing = Set<String>()
  func recognize(_ clip: Clip) {
    Task { await performOCR(clip) }
  }
  func performOCR(_ clip: Clip) async {
    guard let data = clip.image,
      let current = library.clips.first(where: { $0.id == clip.id && $0.image == data }),
      recognizing.insert(clip.id).inserted
    else { return }
    defer { recognizing.remove(clip.id) }
    if let text = current.ocrText {
      if writeClipboard(Clip(content: text, kind: "text")) { showNotice(AppLanguage.text("copied")) }
      return
    }
    do {
      let revision = board.changeCount
      let text = try await TextRecognition.extract(data)
      guard !Task.isCancelled,
        let index = library.clips.firstIndex(where: { $0.id == clip.id && $0.image == data })
      else { return }
      guard !text.isEmpty else {
        message = AppLanguage.text("ocr_empty")
        return
      }
      let result = Clip(content: text, kind: Clip.classify(text), source: "ClipFlow OCR")
      let accepted = policy.accepts(result)
      guard
        update({ history in
          history.clips[index].cacheOCR(text)
          if accepted {
            history.record(result, mode: policy.effectiveDuplicateMode)
            policy.prune(&history)
          }
        })
      else { return }
      guard board.changeCount == revision else {
        message = AppLanguage.text("ocr_preserved")
        return
      }
      guard writeClipboard(result) else { return }
      if accepted, sharing.active,
        let stored = library.clips.first(where: {
          $0.hasSameClipboardContent(as: result)
        })
      {
        sharing.broadcast(stored)
      }
      showNotice(AppLanguage.text(accepted ? "ocr_success" : "copied"))
    } catch { message = error.localizedDescription }
  }
  private var panel: NSPanel?
  @Published private var lastTarget: NSRunningApplication?
  private var activation: AnyCancellable?
  private func trackTarget(_ app: NSRunningApplication?) {
    if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
      app.activationPolicy == .regular
    {
      lastTarget = app
    }
  }
  var pasteTarget: NSRunningApplication? {
    guard let lastTarget, !lastTarget.isTerminated else { return nil }
    return lastTarget
  }
  func paste(_ item: Clip, to target: NSRunningApplication?) {
    guard copy(item) else { return }
    sendPaste(to: target)
  }
  @discardableResult func pastePrivate(_ item: Clip, to target: NSRunningApplication?) -> Bool {
    guard copyPrivate(item) else { return false }
    sendPaste(to: target)
    return true
  }
  private var pendingPaste: Task<Void, Never>?

  private func reportPasteFallback(_ key: String, permissionNeeded: Bool = false, copied: Bool = true) {
    message = AppLanguage.text(key) + (copied ? " " + AppLanguage.text("paste_manual_fallback") : "")
    pastePermissionNeeded = permissionNeeded
  }

  private func sendPaste(to target: NSRunningApplication?, queued: Clip? = nil, followUp: [NSPasteboardItem] = [],
                         requiredFocus: AXUIElement? = nil) {
    pendingPaste?.cancel()
    let revision = board.changeCount
    guard board.name == NSPasteboard.general.name else { return }
    guard let target, !target.isTerminated,
      target.processIdentifier != ProcessInfo.processInfo.processIdentifier
    else {
      reportPasteFallback("paste_destination_missing", copied: queued == nil)
      return
    }
    guard pasteMethod(copied: queued == nil) != nil else { return }
    let targetPID = target.processIdentifier
    let currentPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
    if !target.isActive, !target.activate(options: []) {
      reportPasteFallback("paste_destination_inactive", copied: queued == nil)
      return
    }
    pendingPaste = Task { [weak self] in
      await PasteActivation.afterActivation {
        guard let self, self.board.changeCount == revision else { return .cancel }
        if target.isTerminated {
          self.reportPasteFallback("paste_destination_inactive", copied: queued == nil)
          return .cancel
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if target.isActive && frontPID == targetPID {
          if let requiredFocus {
            guard let focus = Self.focusedElement(targetPID), CFEqual(focus, requiredFocus) else { return .waiting }
          }
          return .ready
        }
        return frontPID == nil || frontPID == currentPID ? .waiting : .cancel
      } paste: {
        guard let self, self.board.changeCount == revision, target.isActive else { return }
        guard let currentMethod = self.pasteMethod(copied: queued == nil) else { return }
        if self.policy.windows && HistoryPolicy.isSensitiveContext(target, checkingPasteTarget: true) {
          self.reportPasteFallback("paste_protected_destination", copied: queued == nil)
          return
        }
        let focus = followUp.isEmpty && requiredFocus == nil ? nil : Self.focusedElement(targetPID)
        if let requiredFocus {
          guard let focus, CFEqual(focus, requiredFocus) else { return }
        }
        var expected = revision
        if let queued {
          guard self.queue.current == queued.id, self.publicItem(queued.id) == queued,
                PasteAttempt.filesAvailable([queued]), !IsSecureEventInputEnabled(),
                self.board.changeCount == revision, target.isActive,
                self.writeClipboard(queued) else { return }
          expected = self.change
        }
        guard self.postPaste(target, method: currentMethod, revision: expected) else { return }
        if let queued { self.queue.advance(queued.id) }
        guard !followUp.isEmpty else { return }
        // Let the editor consume the string before offering the attachments.
        // Never reactivate an app the user switched away from.
        self.pendingPaste = Task { [weak self] in
          do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
          guard let self, self.board.changeCount == revision, target.isActive, !target.isTerminated,
                NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID,
                !IsSecureEventInputEnabled() else { return }
          if let focus {
            guard let current = Self.focusedElement(targetPID), CFEqual(current, focus) else { return }
          }
          guard self.board.changeCount == revision, target.isActive, self.writeObjects(followUp) else { return }
          self.sendPaste(to: target, requiredFocus: requiredFocus)
        }
      } timedOut: {
        self?.reportPasteFallback("paste_destination_inactive", copied: queued == nil)
      }
    }
  }

  private func postPaste(_ target: NSRunningApplication, method: PastePermissions.Method, revision: Int) -> Bool {
    let targetPID = target.processIdentifier
    switch method {
    case .menu:
      switch PasteMenu.perform(in: targetPID, while: {
        self.board.changeCount == revision
          && NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID
      }) {
      case .success: break
      case .cancelled: return false
      case .permissionDenied:
        let permissions = PastePermissions.current
        let targetID = target.bundleIdentifier ?? "unknown"
        Self.pasteLog.error("macOS denied AX Paste for \(targetID, privacy: .public). Accessibility: \(permissions.accessibility), all apps: \(permissions.systemWideAccessibility), keyboard posting: \(permissions.keyboardEvents).")
        self.reportPasteFallback("paste_target_permission_missing", permissionNeeded: true)
        return false
      case .unavailable:
        self.reportPasteFallback("paste_menu_unavailable")
        return false
      }
    case .keyboard:
      guard self.board.changeCount == revision,
        NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID
      else { return false }
      guard let down = CGEvent(
        keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
        let up = CGEvent(
          keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
      else {
        self.reportPasteFallback("paste_keyboard_unavailable")
        return false
      }
      down.flags = .maskCommand
      up.flags = .maskCommand
      down.postToPid(targetPID)
      up.postToPid(targetPID)
    }
    return true
  }

  private static func focusedElement(_ pid: pid_t) -> AXUIElement? {
    guard AXIsProcessTrusted() || PastePermissions.supportsScopedAccess else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.2)
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &result) == .success,
          let result, CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
    return (result as! AXUIElement)
  }

  private func pasteMethod(copied: Bool = true) -> PastePermissions.Method? {
    let permissions = PastePermissions.current
    if let method = permissions.method(scopedAccess: PastePermissions.supportsScopedAccess) {
      return method
    }
    let reason: String
    if permissions.accessibility { reason = "paste_keyboard_permission_missing" }
    else { reason = "paste_permissions_missing" }
    reportPasteFallback(reason, permissionNeeded: true, copied: copied)
    return nil
  }
  func quick() {
    if let panel, panel.isVisible {
      panel.orderOut(nil)
      return
    }
    let front = NSWorkspace.shared.frontmostApplication
    if policy.windows, let front, HistoryPolicy.isSensitiveContext(front) { return }
    trackTarget(front)
    let target = pasteTarget
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    let frame = QuickPanelPlacement.frame(
      visible: screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768),
      screenWidth: screen?.frame.width ?? 1024)
    let p = PastePanel(
      contentRect: frame, styleMask: [.nonactivatingPanel, .borderless],
      backing: .buffered, defer: false)
    p.appearance = Appearance.nativeAppearance(
      Appearance.preferredScheme(UserDefaults.standard.string(forKey: "themeMode") ?? "system"))
    p.titleVisibility = .hidden
    p.titlebarAppearsTransparent = true
    p.level = .floating
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    p.searchText = query
    p.onHide = { [weak self, weak p] in
      guard let self, let p, self.panel === p else { return }
      self.panel = nil
      if self.query != p.searchText { self.query = p.searchText }
    }
    let content = NSHostingView(
      rootView: QuickView(
        store: self, register: { [weak p] in p?.handle = $0 },
        searchChanged: { [weak p] in p?.searchText = $0 }
      ) {
        [weak p, weak self] item in
        p?.orderOut(nil)
        if let item {
          self?.query = ""
          self?.paste(item, to: target)
        }
      }.modifier(GlassTheme()).modifier(Appearance()))
    content.sizingOptions = []
    p.contentView = content
    panel = p
    p.presentedAt = Date()
    let animated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      && UserDefaults.standard.string(forKey: "glassMotion") != "off"
    if animated { p.alphaValue = 0 }
    p.orderFrontRegardless()
    p.makeKey()
    if animated {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.18
        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
        p.animator().alphaValue = 1
      }
    }
    if p.frame != frame { p.setFrame(frame, display: true) }
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) { [weak p] in
      if let p, p.isVisible, p.frame != frame { p.setFrame(frame, display: true) }
    }
  }
}

@MainActor enum PasteActivation {
  enum State { case ready, waiting, cancel }

  static func afterActivation(
    status: () -> State, paste: () -> Void,
    delay: Duration = .milliseconds(30), timedOut: () -> Void = {}
  ) async {
    for _ in 0..<24 {
      do { try await Task.sleep(for: delay) } catch { return }
      guard !Task.isCancelled else { return }
      switch status() {
      case .ready:
        paste()
        return
      case .cancel: return
      case .waiting: continue
      }
    }
    timedOut()
  }
}

private enum PasteMenu {
  enum Result { case success, permissionDenied, unavailable, cancelled }
  private struct PermissionDenied: Error {}

  static func perform(in pid: pid_t, while isCurrent: () -> Bool) -> Result {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    do {
      guard let value = try attribute(kAXMenuBarAttribute, on: app),
        CFGetTypeID(value) == AXUIElementGetTypeID()
      else { return .unavailable }
      let menuBar = value as! AXUIElement
      // Match the standard shortcut so localized menu titles work too.
      for topLevel in try children(of: menuBar) {
        guard isCurrent() else { return .cancelled }
        for menu in try children(of: topLevel) {
          for item in try children(of: menu) where try isPasteItem(item) {
            guard try attribute(kAXEnabledAttribute, on: item) as? Bool == true else { continue }
            guard isCurrent() else { return .cancelled }
            switch AXUIElementPerformAction(item, kAXPressAction as CFString) {
            case .success: return .success
            case .apiDisabled: return .permissionDenied
            default: return .unavailable
            }
          }
        }
      }
    } catch {
      return .permissionDenied
    }
    return .unavailable
  }

  private static func isPasteItem(_ item: AXUIElement) throws -> Bool {
    let shortcut = try attribute(kAXMenuItemCmdCharAttribute, on: item) as? String
    guard shortcut?.lowercased() == "v" else { return false }
    return try attribute(kAXMenuItemCmdModifiersAttribute, on: item) as? Int == 0
  }

  private static func children(of element: AXUIElement) throws -> [AXUIElement] {
    try attribute(kAXChildrenAttribute, on: element) as? [AXUIElement] ?? []
  }

  private static func attribute(_ key: String, on element: AXUIElement) throws -> CFTypeRef? {
    var value: CFTypeRef?
    switch AXUIElementCopyAttributeValue(element, key as CFString, &value) {
    case .success: return value
    case .apiDisabled: throw PermissionDenied()
    default: return nil
    }
  }
}
