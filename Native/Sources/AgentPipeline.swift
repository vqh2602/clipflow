import Foundation

struct AgentEvidence {
  let items: [Clip]
  let extracted: Bool
  var total: Int? = nil

  static func links(_ item: Clip) -> [String] {
    let text = (item.content + "\n" + (item.ocrText ?? "")).replacingOccurrences(
      of: #"\/"#, with: "/")
    var seen = Set<String>()
    return AgentQuery.detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
      .compactMap { match in
        guard let url = match.url, PreviewHTTP.allowedURL(url),
          let range = Range(match.range, in: text)
        else { return nil }
        let raw = String(text[range])
        guard raw.lowercased().hasPrefix("https://") || raw.lowercased().hasPrefix("http://"),
          seen.insert(raw).inserted
        else { return nil }
        return raw
      }
  }
  func context(limit: Int) -> String { prepare(limit: limit).text }

  func prepare(limit: Int) -> (text: String, warning: String?) {
    var records = [String]()
    var remaining = max(256, limit) - 80
    var partial = false
    for (index, item) in items.enumerated() {
      let budget = min(remaining, max(160, remaining / (items.count - index)))
      let content = item.content + "\n" + (item.ocrText ?? "")
      var row = ["clip_id": item.id, "step:1": ""]
      if extracted { row["step:2"] = Self.links(item).joined(separator: "\n") }
      var count = min(1600, budget)
      while count >= 0 {
        row["step:1"] = String(content.prefix(count))
        guard let data = try? JSONSerialization.data(
          withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes]) else { break }
        if data.count <= budget && (count > 0 || extracted) {
          records.append(String(decoding: data, as: UTF8.self))
          remaining -= data.count + 1
          if content.count > count { partial = true }
          break
        }
        if count == 0 { break }
        count = count == 1 ? 0 : count / 2
      }
    }
    guard !records.isEmpty else { return ("", nil) }
    let expected = total ?? items.count
    let coverage = partial || records.count < expected ? "partial" : "complete"
    let text = "Coverage: \(coverage), records: \(records.count)/\(expected)\n" + records.joined(separator: "\n")
    let warning = coverage == "partial" ? AppLanguage.text("ai_partial_evidence")
      .replacingOccurrences(of: "@read", with: String(records.count))
      .replacingOccurrences(of: "@total", with: String(expected)) : nil
    return (text, warning)
  }
  func verified(_ answer: String) -> String {
    var text = answer
    let ids = Set(items.map(\.id))
    for match in answer.matches(of: #/\[clip:([^\]\s]+)\]/#).reversed()
    where !ids.contains(String(match.1)) {
      text.removeSubrange(match.range)
    }
    let links = Set(items.flatMap(Self.links))
    let original = text
    for match in original.matches(of: #/https?:\/\/[^\s<>"\])]+/#).reversed() {
      let raw = String(match.output)
      if links.contains(raw) { continue }
      var base = raw
      while let end = base.last, ".,;!…".contains(end) { base.removeLast() }
      let suffix = String(raw.dropFirst(base.count))
      let truncated = suffix.contains("…") || suffix.contains("...")
      guard !links.contains(base), let url = URL(string: base), PreviewHTTP.allowedURL(url) else {
        continue
      }
      let candidates = links.filter { link in
        link.hasPrefix(base)
          && (truncated
            || (!url.path.isEmpty
              && ["/", "?", "&", "#"].contains(String(link.dropFirst(base.count).prefix(1)))))
      }
      if candidates.count == 1, let link = candidates.first {
        text.replaceSubrange(match.range, with: link + (truncated ? "" : suffix))
      }
    }
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

extension AgentSession {
  mutating func pipeline(_ text: String, library: Library, now: Date) -> Bool {
    func has(_ value: String, _ pattern: String) -> Bool {
      value.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    if has(
      text,
      #"^(?:(?:show|list|liệt kê|hiển thị|zeige) (?:my |meine |các )?(?:collections|bộ sưu tập|sammlungen)|コレクション一覧|컬렉션 목록|显示收藏夹)[.?!]?$"#
    ) {
      let names = library.folders.map(Library.display).sorted()
      receipt = names.isEmpty ? AppLanguage.text("no_collections") : names.joined(separator: "\n")
      return true
    }
    let separator =
      #"(?i)\s*(?:[,;，、]|\s+(?:then|and|rồi|và|sau đó|und|dann)\s+)\s*(?=trích|lấy (?:url|link)|extract|giải thích|tóm tắt|explain|summari[sz]e|erkläre|extrahiere|説明|要約|URLを抽出|설명|요약|提取|解释|总结|ghim|pin\b|add\b|thêm|delete\b|xóa|hefte|ピン留め)"#
    let parts = text.replacingOccurrences(of: separator, with: "\u{0}", options: .regularExpression)
      .components(separatedBy: "\u{0}")
    let extract =
      #"^(?:(?:trích(?: xuất)?|lấy|extract|extrahiere)\s+(?:all |các |alle )?(?:urls?|links?|đường dẫn)\b|URLを抽出|URL 추출|提取(?:URL|链接))"#
    let explain = #"^(?:giải thích|tóm tắt|explain|summari[sz]e|erkläre|説明|要約|설명|요약|解释|总结)"#
    let get = #"^(?:get item|show item|lấy mục|xem mục|mục thứ)\s*#?[0-9]+[.?]?$"#
    if has(text, #"^lấy (?:link|url)\b"#) && !has(text, #"kết quả|vừa tìm|mục thứ"#) {
      return false
    }
    let follow =
      has(text, extract) || has(text, get)
      || (has(text, explain) && has(text, #"kết quả|vừa rồi|results?|item #?\d|ergebnis|結果|결과|结果"#))
    guard
      follow
        || parts.count > 1
          && parts.dropFirst().contains(where: {
            has($0, extract) || has($0, explain) || has($0, #"^(?:hefte|ピン留め)"#)
          })
    else { return false }
    guard parts.count <= 4 else {
      failure = "ai_error_generic"
      return true
    }
    var stages = parts[...]
    if !follow {
      let search = stages.removeFirst()
      guard AgentQuery(search, now: now) != nil else { return false }
      _ = runSingle(search, library: library, now: now)
      guard plan == nil, failure == nil, !active.isEmpty else {
        plan = nil
        return true
      }
    }
    var items = active.compactMap { id in library.clips.first { $0.id == id && $0.agentEligible } }
    guard !items.isEmpty, items.count == active.count else {
      failure = "ai_error_reference_not_found"
      return true
    }
    var extracted = false
    while let step = stages.popFirst() {
      if let match = step.lowercased().firstMatch(
        of: #/(?:#|(?:item|result|mục|kết quả)(?: thứ)?\s+)([0-9]+)/#), let n = Int(match.1)
      {
        guard n > 0, n <= items.count else {
          failure = "ai_error_reference_not_found"
          return true
        }
        items = [items[n - 1]]
      }
      if has(step, extract) {
        extracted = true
        items.removeAll { AgentEvidence.links($0).isEmpty }
      } else if has(step, explain) && stages.isEmpty {
        evidence = AgentEvidence(items: items, extracted: extracted)
      } else if !has(step, get) {
        let command = has(step, #"^hefte\b"#) ? "pin" : step
        guard stages.isEmpty,
          command.range(of: Self.actionPattern, options: .regularExpression)?.lowerBound
            == command.startIndex
        else {
          failure = "ai_error_generic"
          return true
        }
        return runSingle(command, library: library, now: now)
      }
      active = items.map(\.id)
      page = AgentPage(
        ids: active, title: extracted ? "ai_result_url_count" : "ai_result_count", grid: false,
        total: items.count, extracted: extracted)
      if items.isEmpty { return true }
    }
    return true
  }
}
