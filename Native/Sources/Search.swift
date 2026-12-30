import Foundation

struct HistorySearch {
  var terms = [String]()
  var types = Set<String>()
  var pinned: Bool?
  var source: String?
  var note: String?
  var after: Date?
  var before: Date?
  var folder: String?
  var host: String?
  var ext: String?
  private var hasOCR: Bool?
  private var hasURL: Bool?
  private var urlKind: String?
  private static let urlKinds = ["webpage", "image", "video", "download", "repository"]
  private static let links = try! NSDataDetector(
    types: NSTextCheckingResult.CheckingType.link.rawValue)
  private static let tokens = try! NSRegularExpression(
    pattern:
      #"(?i)(?:(type|is|app|note|after|before|folder|host|ext|has|urlkind):\s*(?:\"([^\"]*)\"|(\S*)))|\"([^\"]+)\"|(\S+)"#
  )
  init(_ raw: String) {
    guard !raw.isEmpty else { return }
    let text = raw as NSString
    for match in Self.tokens.matches(in: raw, range: NSRange(location: 0, length: text.length)) {
      func part(_ i: Int) -> String? {
        let range = match.range(at: i)
        return range.location == NSNotFound ? nil : text.substring(with: range)
      }
      let value = part(2) ?? part(3) ?? ""
      switch part(1)?.lowercased() {
      case "type":
        if HistoryPolicy.kinds.contains(value.lowercased()) { types.insert(value.lowercased()) }
      case "is":
        if value.lowercased() == "pinned" {
          pinned = true
        } else if value.lowercased() == "unpinned" {
          pinned = false
        }
      case "app": source = value
      case "note": note = value
      case "folder": folder = value
      case "after": after = Self.date(value)
      case "before": before = Self.date(value)
      case "has":
        switch value.lowercased() {
        case "ocr": hasOCR = true
        case "no-ocr": hasOCR = false
        case "url": hasURL = true
        case "no-url": hasURL = false
        default: break
        }
      case "urlkind":
        let kind = value.lowercased()
        if Self.urlKinds.contains(kind) { urlKind = kind }
      case "host": if !value.isEmpty { host = value.lowercased() }
      case "ext": ext = value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
      default: if let term = part(4) ?? part(5) { terms.append(term) }
      }
    }
  }
  static func date(_ value: String) -> Date? {
    let calendar = Calendar.current
    if value == "today" { return calendar.startOfDay(for: Date()) }
    if value == "yesterday" {
      return calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))
    }
    let parts = value.components(separatedBy: "-").compactMap { Int($0) }
    guard parts.count == 3, (1...9999).contains(parts[0]), (1...12).contains(parts[1]),
      (1...31).contains(parts[2])
    else { return nil }
    let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
    return components.isValidDate(in: calendar) ? calendar.date(from: components) : nil
  }
  var hasFilters: Bool {
    !types.isEmpty || pinned != nil || source?.isEmpty == false || note != nil
      || after != nil || before != nil || folder != nil || host != nil || ext != nil
      || hasOCR != nil || hasURL != nil || urlKind != nil
  }

  func matches(_ item: Clip) -> Bool {
    if !types.isEmpty && !types.contains(where: item.matchesFilterType) { return false }
    if let pinned, item.pinned != pinned { return false }
    if let source, !source.isEmpty, !item.source.localizedStandardContains(source) { return false }
    if let note,
      note.isEmpty
        ? item.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        : !item.note.localizedStandardContains(note)
    {
      return false
    }
    if let after, item.date < after { return false }
    if let before, item.date >= before { return false }
    if let folder, !item.folders.contains(where: { $0.localizedStandardContains(folder) }) {
      return false
    }
    if let hasOCR, (item.ocrText != nil) != hasOCR { return false }
    if hasURL != nil || host != nil || urlKind != nil || ext != nil {
      let links = Self.links.matches(
        in: item.content, range: NSRange(item.content.startIndex..., in: item.content)
      ).compactMap(\.url).filter(PreviewHTTP.allowedURL)
      if let hasURL, !links.isEmpty != hasURL { return false }
      if host != nil || urlKind != nil || ext != nil {
        let matchedURL = links.contains { url in
          let domain = url.host?.lowercased() ?? ""
          if let host, domain != host && !domain.hasSuffix("." + host) { return false }
          if let urlKind, Self.kind(of: url) != urlKind { return false }
          return ext == nil || url.pathExtension.lowercased() == ext
        }
        let matchedFile =
          host == nil && urlKind == nil && ext != nil && item.kind == "file"
          && item.fileURLs.contains { $0.pathExtension.lowercased() == ext }
        if !matchedURL && !matchedFile { return false }
      }
    }
    let remaining = terms.filter { term in
      !item.content.localizedStandardContains(term)
        && !item.source.localizedStandardContains(term)
        && !item.note.localizedStandardContains(term)
    }
    if remaining.isEmpty { return true }
    let extra = item.extraText
    return remaining.allSatisfy { extra.localizedStandardContains($0) }
  }

  private static func kind(of url: URL) -> String {
    let host = url.host?.lowercased() ?? ""
    if ["github.com", "gitlab.com", "bitbucket.org"].contains(host) { return "repository" }
    if url.isImageLink { return "image" }
    switch url.pathExtension.lowercased() {
    case "mp4", "mov", "webm", "mkv", "m3u8": return "video"
    case "zip", "rar", "7z", "dmg", "exe", "msi", "apk", "pdf": return "download"
    default: return "webpage"
    }
  }

}
extension Clip {
  func matchesFilterType(_ type: String) -> Bool {
    kind == type || (type == "image" && kind == "url"
      && (linkURL?.isImageLink == true || preview?.directImage == true))
  }

  static func symbol(_ key: String) -> String {
    [
      "All": "tray.full", "Pinned": "pin", "image": "photo", "url": "link",
      "code": "chevron.left.forwardslash.chevron.right", "text": "text.alignleft",
      "color": "paintpalette", "file": "doc", "json": "curlybraces", "jwt": "key", "phone": "phone",
      "emoji": "face.smiling", "email": "envelope",
    ][key] ?? "doc"
  }
  static func title(_ kind: String) -> String {
    ["All": "all", "Pinned": "pinned", "image": "images", "url": "links"][kind] ?? kind
  }
}
