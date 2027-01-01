import Foundation

struct Clip: Codable, Identifiable, Equatable, Sendable {
  var id = UUID().uuidString
  var content: String
  var kind: String
  var source = ""
  var date = Date()
  var pinned = false
  var note = ""
  var folders = Set<String>()
  var imageKey: String?
  var image: Data?
  var count = 1
  var metadataJSON: String?
  var originalFormats: OriginalFormats?

  static func classify(_ value: String) -> String {
    let s = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if let url = URL(string: s.hasPrefix("www.") ? "https://" + s : s),
      ["https", "http"].contains(url.scheme?.lowercased()),
      url.host != nil
    {
      return "url"
    }
    if Swatch.parse(s) != nil { return "color" }
    if s.first == "{" || s.first == "[",
      (try? JSONSerialization.jsonObject(with: Data(s.utf8))) != nil
    {
      return "json"
    }
    if s.range(
      of: #"^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#,
      options: [.regularExpression, .caseInsensitive]) != nil
    {
      return "email"
    }
    if isEmojiOnly(s) { return "emoji" }
    if Identity.contains(s) { return "text" }
    if PhoneClassifier.matches(s) { return "phone" }
    if Transform.jwt(s) {
      return "jwt"
    }
    let paths = pathLines(s)
    if !paths.isEmpty
      && paths.allSatisfy({ address in
        address.range(
          of: #"^(?:/[^\n]+|[A-Za-z]:[\\/][^\n]+|\\\\[^\\/\n]+[\\/][^\n]+|file://[^\n]+)$"#,
          options: .regularExpression) != nil
      })
    {
      return "file"
    }
    if CodeLanguage.looksLikeCode(s) { return "code" }
    return "text"
  }
  private static func isEmojiOnly(_ text: String) -> Bool {
    var hasEmoji = false
    var keycapPending = false
    for scalar in text.unicodeScalars {
      switch scalar.value {
      case 0x1F000...0x1FAFF, 0x2600...0x27BF, 0x2190...0x21FF, 0x2300...0x23FF,
        0x25A0...0x25FF, 0x00A9, 0x00AE, 0x203C, 0x2049, 0x2122, 0x2139, 0x3030,
        0x303D, 0x3297, 0x3299:
        if keycapPending { return false }
        hasEmoji = true
      case 0x23, 0x2A, 0x30...0x39:
        keycapPending = true
      case 0x20E3 where keycapPending:
        hasEmoji = true
        keycapPending = false
      case 0x200D, 0xFE0E, 0xFE0F, 0xE0020...0xE007F:
        continue
      case 0x20, 0x09, 0x0A, 0x0D:
        if keycapPending { return false }
      default: return false
      }
    }
    return hasEmoji && !keycapPending
  }

  private static func pathLines(_ text: String) -> [String] {
    text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }.filter { !$0.isEmpty }
  }

  private static func localFileURL(_ path: String) -> URL? {
    let file =
      path.hasPrefix("/") ? URL(fileURLWithPath: path, isDirectory: false) : URL(string: path)
    guard let file, file.isFileURL,
      file.host == nil || file.host == "" || file.host == "localhost",
      file.path.hasPrefix("/")
    else { return nil }
    return file
  }

  var fileURLs: [URL] {
    var seen = Set<String>()
    return Self.pathLines(content).compactMap(Self.localFileURL).filter {
      seen.insert($0.path).inserted
    }
  }

  var displayedFilePath: String? {
    guard kind == "file", let first = Self.pathLines(content).first else { return nil }
    return first.lowercased().hasPrefix("file://") ? Self.localFileURL(first)?.path ?? first : first
  }

  var pasteboardFileURLs: [URL] {
    let paths = Self.pathLines(content)
    let local = paths.compactMap(Self.localFileURL)
    guard local.count == paths.count else { return [] }
    var seen = Set<String>()
    return local.filter { seen.insert($0.path).inserted }
  }
  static let cards = try! NSRegularExpression(pattern: #"(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)"#)
  static func sensitive(_ s: String, otp: Bool = true, tokens: Bool = true, identity: Bool = true)
    -> Bool
  {
    if otp && s.range(of: #"^\d{4,8}$"#, options: .regularExpression) != nil { return true }
    if tokens && s.range(of: #"^[A-Za-z0-9_\-+.=/]{48,}$"#, options: .regularExpression) != nil {
      return true
    }
    guard identity else { return false }
    let matches = Self.cards.matches(in: s, range: NSRange(s.startIndex..., in: s))
    for match in matches {
      let digits = (s as NSString).substring(with: match.range).compactMap(\.wholeNumberValue)
      var sum = 0
      for (i, n) in digits.reversed().enumerated() {
        let value = i % 2 == 0 ? n : n * 2
        sum += value > 9 ? value - 9 : value
      }
      if sum % 10 == 0 { return true }
    }
    return Identity.contains(s)
  }
  func hasSameClipboardContent(as other: Clip) -> Bool {
    if let image { return image == other.image }
    return other.image == nil && normalized.utf8.elementsEqual(other.normalized.utf8)
  }

  func matches(_ query: String) -> Bool { HistorySearch(query).matches(self) }

}
struct Library: Codable {
  var sharedNames: [String: String]?
  var collectionLocks: [String: CollectionLock]?
  var vaultOptions: VaultOptions?
  var vault: Data?
  var privateIDs: Set<String>?
  var folderIcons: [String: String]?
  var folderIDs: [String: String]?
  var folderSortOrders: [String: Int]?
  mutating func removeForVault(_ id: String) {
    privateIDs = (privateIDs ?? []).union([id])
    clips.removeAll { $0.id == id }
  }
  @discardableResult mutating func mergeImportedHistory(_ source: Library) -> Int {
    for name in source.orderedFolders {
      includeImportedCollection(
        name, id: source.folderID(name), sortOrder: source.folderSortOrder(name), icon: source.folderIcon(name))
    }
    let added = importable(source.clips)
    clips += added
    clips.sort { $0.date > $1.date }
    return added.count
  }

  func importable(_ items: [Clip]) -> [Clip] {
    var known = Set(clips.map(\.id)).union(privateIDs ?? [])
    return items.filter { !$0.id.isEmpty && known.insert($0.id).inserted }
  }

  mutating func includeImportedCollection(_ name: String, id: String, sortOrder: Int = 0, icon: String = "folder") {
    guard !folders.contains(name) else { return }
    let used = Set(folders.map(folderID))
    let fallback = SharedClip.folderID(name)
    let resolved: String
    if !id.isEmpty, id != "vault", id.utf16.count <= 200, !used.contains(id) {
      resolved = id
    } else if !used.contains(fallback) {
      resolved = fallback
    } else {
      resolved = "collection-" + UUID().uuidString
    }
    folders.insert(name)
    setFolderIcon(icon, for: name)
    if folderIDs == nil { folderIDs = [:] }
    folderIDs?[name] = resolved
    setFolderSortOrder(sortOrder, for: name)
  }

  var clips: [Clip] = []
  var folders: Set<String> = []
  mutating func record(_ incoming: Clip, mode: Duplicate = .bringToTop) {
    var item = incoming
    if mode != .createNew, let i = clips.firstIndex(where: { $0.hasSameClipboardContent(as: item) })
    {
      if incoming.content == clips[i].content { clips[i].originalFormats = incoming.originalFormats }
      if mode == .keepPosition {
        clips[i].count += 1
        return
      }
      item = clips.remove(at: i)
      item.count += 1
      item.date = incoming.date
    }
    clips.insert(item, at: 0)
  }
}
