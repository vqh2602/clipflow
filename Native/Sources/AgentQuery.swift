import Foundation

struct AgentQuery {
  typealias W = AgentWords
  var kinds = Set<String>()
  var urls = false, imageLink = false, pinned = false
  var hosts = Set<String>(), apps = [String](), extensions = Set<String>(), terms = [String]()
  var start: Date?, end: Date?
  static let imageTypes: Set<String> = [
    "png", "jpg", "jpeg", "gif", "webp", "heic", "avif", "bmp", "ico", "svg",
  ]
  static let detector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
  var title: String {
    imageLink || urls
      ? "ai_result_url_count" : kinds == ["image"] ? "ai_result_image_count" : "ai_result_count"
  }
  init?(_ request: String, now: Date = Date(), allowSemanticAnalysis: Bool = false) {
    let raw = request.lowercased()
    func has(_ list: [String]) -> Bool {
      list.contains { token in
        guard raw.contains(token) else { return false }
        if token.range(of: #"^[a-zà-ỹ0-9 -]+$"#, options: .regularExpression) == nil { return true }
        let word = NSRegularExpression.escapedPattern(
          for: token.trimmingCharacters(in: .whitespaces))
        return raw.range(of: "\\b" + word + "(?:s|er|en|e)?\\b", options: .regularExpression) != nil
      }
    }
    guard allowSemanticAnalysis || (!has(W.explanationWords) && !has(W.compositionWords)) else { return nil }
    let groups = [
      "image": W.imageWords, "code": W.codeWords, "json": W.jsonWords, "phone": W.phoneWords,
      "email": W.emailWords, "file": W.fileWords,
    ]
    for (kind, list) in groups where has(list) { kinds.insert(kind) }
    pinned = has(W.pinnedWords)
    urls = has(W.urlWords)
    if kinds.contains("image") && kinds.contains("file") {
      kinds.remove("image")
      extensions = Self.imageTypes
      urls = false
    } else if urls && kinds.contains("image") {
      kinds.remove("image")
      imageLink = true
    }
    let periods = AgentIntent.Period.phrases
    let days = periods.map { $0.1 }
    if let period = periods.first(where: { has($0.1) })?.0, let range = period.bounds(at: now) {
      start = range.lowerBound
      end = range.upperBound
    }
    var subject = raw
    for match in raw.matches(of: #/[a-z0-9-]+(?:\.[a-z0-9-]+)+/#) {
      let name = String(match.output)
      if W.knownExtensions.contains(String(name.split(separator: ".").last!)) { continue }
      hosts.insert(name.hasPrefix("www.") ? String(name.dropFirst(4)) : name)
      subject = subject.replacingOccurrences(of: name, with: " ")
    }
    for host in ["github", "gitlab"] where subject.contains(host) {
      hosts.insert(host + ".com")
      subject = subject.replacingOccurrences(of: host, with: " ")
    }
    for ext in W.knownExtensions where raw.contains("." + ext) {
      extensions.insert(ext)
      subject = subject.replacingOccurrences(of: "." + ext, with: " ")
    }
    for name in [
      "chrome", "safari", "firefox", "edge", "arc", "slack", "discord", "xcode", "android studio",
    ] {
      let pattern = "\\b" + name + "\\b"
      if raw.range(of: pattern, options: .regularExpression) != nil {
        apps.append(name)
        subject = subject.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
      }
    }
    let filter =
      !kinds.isEmpty || urls || pinned || start != nil || has(W.clipboardWords)
      || !extensions.isEmpty
    let marker = has(W.searchWords) || has(W.retrievalMarkers)
    guard allowSemanticAnalysis || (marker && (filter || !hosts.isEmpty)) || (!hosts.isEmpty && urls) else {
      return nil
    }
    var noise = W.searchWords + W.clipboardWords + W.urlWords + W.pinnedWords
    if start != nil { noise += ["trong", "during", "within"] }
    noise +=
      W.retrievalMarkers + W.semanticPhrases + days.flatMap { $0 } + groups.values.flatMap { $0 }
    noise += [
      "https://", "http://", "bilder", "links", "images", "photos", "pictures", "files", "emails",
      "urls", "đoạn", "kopierten", "找", "复制", "包含",
    ]
    for word in noise.sorted(by: { $0.count > $1.count }) where subject.contains(word) {
      let token = word.trimmingCharacters(in: .whitespaces)
      if token.range(of: #"^[a-zà-ỹ ]+$"#, options: .regularExpression) != nil {
        subject = subject.replacingOccurrences(
          of: "\\b" + NSRegularExpression.escapedPattern(for: token) + "\\b", with: " ",
          options: .regularExpression)
      } else {
        subject = subject.replacingOccurrences(of: word, with: " ")
      }
    }
    terms = subject.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter {
      $0.range(of: #"^[ぁ-ヿ가-힣]$"#, options: .regularExpression) == nil
        && !W.fillerTokens.contains($0) && !["i", "s", "e", "clip", "a", "the"].contains($0)
    }
  }
  func matches(_ item: Clip) -> Bool {
    if !kinds.isEmpty && !kinds.contains(where: item.matchesFilterType) { return false }
    if pinned && !item.pinned { return false }
    if let start, item.date < start { return false }
    if let end, item.date >= end { return false }
    if !apps.isEmpty && !apps.contains(where: { item.source.localizedCaseInsensitiveContains($0) })
    {
      return false
    }
    if !extensions.isEmpty
      && !item.fileURLs.contains(where: { extensions.contains($0.pathExtension.lowercased()) })
    {
      return false
    }
    if urls || !hosts.isEmpty {
      let links = Self.detector.matches(
        in: item.content, range: NSRange(location: 0, length: item.content.utf16.count)
      ).compactMap(\.url)
      guard
        links.contains(where: { link in
          guard let host = link.host?.lowercased(),
            ["http", "https"].contains(link.scheme?.lowercased() ?? "")
          else { return false }
          return (!imageLink || link.isImageLink)
            && (hosts.isEmpty || hosts.contains { host == $0 || host.hasSuffix("." + $0) })
        })
      else { return false }
    }
    return terms.allSatisfy {
      item.content.localizedStandardContains($0) || item.note.localizedStandardContains($0)
        || item.extraText.localizedStandardContains($0)
    }
  }
}
extension Clip {
  var agentEligible: Bool {
    (ocrText.map { !Self.sensitive($0) } ?? true) && kind != "jwt"
      && !Self.sensitive(content.trimmingCharacters(in: .whitespacesAndNewlines))
      && !Self.sensitive(note.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}
