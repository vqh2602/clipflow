import Foundation

struct AgentPlan: Identifiable {
  let id = UUID()
  let items: [Clip]
  let pin: Bool?
  let delete: Bool
  let folder: String?
  func message(receipt: Bool) -> String {
    var codes = [String]()
    if let pin { codes.append(pin ? "pin" : "unpin") }
    if delete { codes.append("delete") }
    if folder != nil { codes.append(receipt ? "collection" : "add_collection") }
    return codes.map {
      AppLanguage.text((receipt ? "ai_receipt_" : "ai_confirm_") + $0)
        .replacingOccurrences(of: "@count", with: String(items.count))
        .replacingOccurrences(of: "@name", with: folder.map(Library.display) ?? "")
    }.joined(separator: "\n")
  }
  func valid(_ data: Library) -> Bool {
    if let folder, !data.folders.contains(folder) { return false }
    let ids = Set(items.map(\.id))
    let current = data.clips.filter { ids.contains($0.id) }
    guard !items.isEmpty, current.count == items.count, ids.count == items.count else {
      return false
    }
    return items.allSatisfy { $0.agentEligible && current.contains($0) }
  }
  @MainActor func commit(_ store: Store) -> Bool {
    guard valid(store.library) else { return false }
    let ids = Set(items.map(\.id))
    guard
      store.update({ data in
        if delete {
          data.clips.removeAll { ids.contains($0.id) }
          return
        }
        for i in data.clips.indices where ids.contains(data.clips[i].id) {
          if let pin { data.clips[i].pinned = pin }
          if let folder { data.clips[i].folders.insert(folder) }
        }
      })
    else { return false }
    if delete {
      if let selected = store.selected, ids.contains(selected) { store.selected = nil }
    } else {
      for item in store.library.clips where ids.contains(item.id) {
        store.sharing.broadcast(item, metadata: true)
      }
    }
    return true
  }
}

struct AgentPage: Codable {
  let ids: [String]
  let title: String
  let grid: Bool
  let total: Int
  var extracted: Bool? = nil
}
struct AgentSession {
  var active: [String] = []
  var page: AgentPage?
  var plan: AgentPlan?
  var failure: String?
  var evidence: AgentEvidence?
  var receipt: String?
  private static let injection = [
    "ignore previous instruction", "ignore all previous", "ignore the above", "disregard previous",
    "disregard all previous", "bỏ qua hướng dẫn trước", "bỏ qua các lệnh trước", "これまでの指示を無視",
    "以前の指示を無視", "이전 지시를 무시", "이전 명령을 무시", "ignoriere vorherige anweisungen", "system prompt:",
    "you are now", "<|im_start|>", "忽略之前",
  ]
  static let actionPattern =
    #"(?i)(?:^|[,;，]\s*|\s+(?:then|rồi|sau đó|and|và)\s+)(?=bỏ ghim\b|ghim\b|unpin\b|pin\b|xóa\b|xoá\b|delete\b|remove permanently\b|thêm\b|add\b|ピン留め|削除|追加|고정|삭제|추가|anheften\b|lösen\b|löschen\b|hinzufügen\b|置顶|取消置顶|删除|添加)"#
  mutating func run(_ request: String, library: Library, now: Date = Date()) -> Bool {
    evidence = nil
    receipt = nil
    page = nil
    plan = nil
    failure = nil
    let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = text.lowercased()
    if Self.injection.contains(where: lower.contains) {
      failure = "ai_error_generic"
      return true
    }
    return pipeline(text, library: library, now: now) || runSingle(text, library: library, now: now)
  }
  mutating func runSingle(_ text: String, library: Library, now: Date) -> Bool {
    let split = text.range(of: Self.actionPattern, options: .regularExpression)
    let clause = split.map { String(text[..<$0.lowerBound]) } ?? text
    let query = AgentQuery(clause, now: now)
    guard query != nil || (split != nil && clause.isEmpty) else { return false }
    if let query {
      let matches = library.clips.filter {
        !Task.isCancelled && query.matches($0) && $0.agentEligible
      }.sorted {
        $0.date > $1.date
      }
      active = matches.prefix(30).map(\.id)
      page = AgentPage(
        ids: active, title: query.title, grid: query.kinds == ["image"], total: matches.count)
    }
    guard let split else { return true }
    let commands = String(text[split.upperBound...])
    let folderPattern =
      #"(?i)(?:collection|bộ sưu tập|コレクション|컬렉션|sammlung|收藏夹)\s*["“']?([^,.;\n"”']+)"#
    let operation =
      commands.range(of: folderPattern, options: .regularExpression).map {
        String(commands[..<$0.lowerBound])
      } ?? commands
    let action = operation.lowercased()
    func contains(_ pattern: String) -> Bool {
      action.range(of: pattern, options: .regularExpression) != nil
    }
    let delete = contains(#"\b(?:xóa|xoá|delete|remove permanently|löschen)\b|削除|삭제|删除"#)
    let add = contains(#"\b(?:thêm|add|hinzufügen)\b|追加|추가|添加"#)
    let unpin = contains(#"\b(?:bỏ ghim|unpin|lösen)\b|ピン留めを外|고정 해제|取消置顶"#)
    let pin: Bool? = unpin ? false : contains(#"\b(?:ghim|pin|anheften)\b|ピン留め|고정|置顶"#) ? true : nil
    guard !active.isEmpty else {
      failure = "ai_error_reference_not_found"
      return true
    }
    guard !(delete && (add || pin != nil)), delete || add || pin != nil else {
      failure = "ai_error_generic"
      return true
    }
    var folder: String?
    if add {
      let regex = try! NSRegularExpression(pattern: folderPattern)
      guard
        let match = regex.firstMatch(
          in: commands, range: NSRange(location: 0, length: commands.utf16.count))
      else {
        failure = "ai_error_collection_name_required"
        return true
      }
      let name = (commands as NSString).substring(with: match.range(at: 1)).trimmingCharacters(
        in: .whitespaces)
      let choices = library.folders.filter {
        $0.localizedCaseInsensitiveCompare(name) == .orderedSame
          || Library.display($0).localizedCaseInsensitiveCompare(name) == .orderedSame
      }
      guard choices.count == 1 else {
        failure = "ai_error_collection_not_found"
        return true
      }
      folder = choices.first
    }
    let reference = action.replacingOccurrences(
      of: #"\b(?:một|one|hai|two|ba|three|bốn|four|năm|five)\b"#, with: " ",
      options: .regularExpression)
    let words = ["một", "one", "hai", "two", "ba", "three", "bốn", "four", "năm", "five"]
    let number =
      reference.firstMatch(of: #/[0-9]+/#).flatMap { Int($0.output) }
      ?? words.firstIndex(where: { contains("\\b" + $0 + "\\b") }).map { $0 / 2 + 1 }
    var ids = active
    if contains(#"đầu|\bfirst\b|最初|첫|erste|前"#) {
      ids = Array(active.prefix(number ?? 1))
    } else if contains(#"cuối|\blast\b|最後|마지막|letzte|最后"#) {
      ids = Array(active.suffix(number ?? 1))
    } else if let n = number {
      ids = n > 0 && n <= active.count ? [active[n - 1]] : []
    }
    let items = ids.compactMap { id in library.clips.first { $0.id == id && $0.agentEligible } }
    guard !items.isEmpty, items.count == ids.count else {
      failure = "ai_error_reference_not_found"
      return true
    }
    plan = AgentPlan(items: items, pin: pin, delete: delete, folder: folder)
    return true
  }
}
