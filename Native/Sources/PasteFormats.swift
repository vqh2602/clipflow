import AppKit

struct OriginalFormats: Codable, Equatable, Sendable {
  var html: Data?
  var rtf: Data?
  var size: Int { (html?.count ?? 0) + (rtf?.count ?? 0) }
  var plainText: String? {
    if let rtf, let rich = NSAttributedString(rtf: rtf, documentAttributes: nil) {
      return rich.string
    }
    guard let html, let text = String(data: html, encoding: .utf8) else { return nil }
    return PasteFormat.convertHTML(text, markdown: false)
  }
  init?(_ board: NSPasteboard) {
    guard let first = board.pasteboardItems?.first else { return nil }
    html = first.data(forType: .html)
    rtf = first.data(forType: .rtf)
    guard size > 0, size <= 2_097_152 else { return nil }
  }
}

enum PasteFormat: String, CaseIterable {
  case original, html, rtf, markdown
  var title: String {
    self == .original
      ? AppLanguage.text("tool_original") : self == .markdown ? "Markdown" : rawValue.uppercased()
  }

  static func escape(_ string: String) -> String {
    string.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
  }

  static func markdown(_ clip: Clip) -> String {
    if clip.kind == "url" { return "<" + clip.content + ">" }
    if ["code", "json"].contains(clip.kind) {
      let longest = clip.content.split(whereSeparator: { $0 != "\u{60}" }).map(\.count).max() ?? 0
      let fence = String(repeating: "\u{60}", count: max(3, longest + 1))
      return fence + (clip.kind == "json" ? "json" : "") + "\n" + clip.content + "\n" + fence
    }
    if let bytes = clip.originalFormats?.rtf,
      let rich = NSAttributedString(rtf: bytes, documentAttributes: nil)
    {
      var output = ""
      rich.enumerateAttributes(in: NSRange(location: 0, length: rich.length)) {
        attributes, range, _ in
        var fragment = (rich.string as NSString).substring(with: range)
        if let font = attributes[.font] as? NSFont {
          let traits = font.fontDescriptor.symbolicTraits
          if traits.contains(.bold) { fragment = "**" + fragment + "**" }
          if traits.contains(.italic) { fragment = "*" + fragment + "*" }
        }
        if let link = attributes[.link] { fragment = "[\(fragment)](\(link))" }
        output += fragment
      }
      return output
    }
    if let html = clip.originalFormats?.html.flatMap({ String(data: $0, encoding: .utf8) }) {
      let value = convertHTML(html, markdown: true)
      if !value.isEmpty { return value }
    }
    return clip.content
  }

  // No browser or remote assets. Preserve common inline styling, lists and links.
  static func convertHTML(_ html: String, markdown: Bool) -> String {
    var value = html
    func replace(_ pattern: String, _ replacement: String) {
      value = value.replacingOccurrences(
        of: pattern, with: replacement, options: .regularExpression)
    }
    replace(#"(?is)<!--.*?-->|<(head|script|style)\b[^>]*>.*?</\1>"#, "")
    if markdown {
      replace(#"(?is)<a\b[^>]*?\bhref\s*=\s*["'](https?://[^"']+)["'][^>]*>(.*?)</a>"#, "[$2]($1)")
      replace(#"(?i)</?(strong|b)\b[^>]*>"#, "**")
      replace(#"(?i)</?(em|i)\b[^>]*>"#, "*")
      replace(#"(?i)<li\b[^>]*>"#, "- ")
    }
    replace(#"(?i)<br\s*/?>|</(p|div|li|tr)>"#, "\n")
    replace(#"(?i)</(td|th)>"#, "\t")
    replace(#"<[^>]+>"#, "")
    for (key, replacement) in [
      ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&nbsp;", " "), ("&amp;", "&"),
    ] {
      value = value.replacingOccurrences(of: key, with: replacement)
    }
    return value.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  func payload(_ clip: Clip) -> NSPasteboardItem? {
    guard clip.image == nil, clip.kind != "file", clip.kind != "image" else { return nil }
    let item = NSPasteboardItem()
    let original = clip.originalFormats
    switch self {
    case .original:
      if let html = original?.html, !item.setData(html, forType: .html) { return nil }
      if let rtf = original?.rtf, !item.setData(rtf, forType: .rtf) { return nil }
    case .html:
      let encoding = clip.content.utf8.allSatisfy { $0 < 128 } ? "" : "<meta charset=\"utf-8\">"
      let html = original?.html ?? Data((encoding + "<pre>" + Self.escape(clip.content) + "</pre>").utf8)
      guard item.setData(html, forType: .html) else { return nil }
    case .rtf:
      let rich = NSAttributedString(string: clip.content)
      guard
        let data = original?.rtf
          ?? rich.rtf(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]),
        item.setData(data, forType: .rtf)
      else { return nil }
    case .markdown:
      let text = Self.markdown(clip)
      guard item.setString(text, forType: .init("net.daringfireball.markdown")),
        item.setString(text, forType: .string)
      else { return nil }
      return item
    }
    return item.setString(clip.content, forType: .string) ? item : nil
  }
}
