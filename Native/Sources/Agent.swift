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
    guard valid(store.publicLibrary) else { return false }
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
      for item in store.publicLibrary.clips where ids.contains(item.id) {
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
struct AgentIntent: Decodable, Sendable {
  enum Operation: String, Decodable {
    case chat, search, analyze, showResult, explainResult, extractResult, command
  }

  enum Period: String, Decodable {
    case today, yesterday, last7Days, last30Days, previousWeek

    static let phrases: [(Period, [String])] = [
      (.yesterday, AgentWords.yesterdayWords), (.today, AgentWords.todayWords),
      (.last7Days, AgentWords.last7Words), (.last30Days, AgentWords.last30Words),
      (.previousWeek, AgentWords.previousWeekWords),
    ]

    func bounds(at now: Date) -> Range<Date>? {
      let calendar = Calendar.current
      let today = calendar.startOfDay(for: now)
      if self == .previousWeek {
        guard let end = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
          let start = calendar.date(byAdding: .day, value: -7, to: end) else { return nil }
        return start..<end
      }
      let offset = self == .last30Days ? -29 : self == .last7Days ? -6 : self == .yesterday ? -1 : 0
      guard let start = calendar.date(byAdding: .day, value: offset, to: today),
        let end = calendar.date(byAdding: .day, value: self == .yesterday ? 0 : 1, to: today)
      else { return nil }
      return start..<end
    }
  }

  var operation: Operation
  var topic: String?
  var literal: String?
  var kind: String?
  var period: Period?
  var source: String?
  var excludedSource: String?
  var host: String?
  var pinned: Bool?
  var ordinal: Int?
  var limit: Int?
  var extractLinks: Bool?

  static func decode(_ text: String) -> Self? {
    var json = ChatText.visible(text)
    if json.hasPrefix("```"), json.hasSuffix("```"),
      let newline = json.firstIndex(of: "\n")
    {
      json = String(json[json.index(after: newline)...].dropLast(3))
    }
    guard json.utf8.count <= 4096,
      let intent = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)),
      intent.kind.map({ HistoryPolicy.kinds.contains($0) || $0 == "imageLink" }) ?? true,
      [intent.topic, intent.literal, intent.host, intent.source, intent.excludedSource].compactMap({ $0 }).allSatisfy({
        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 240
      }),
      intent.limit.map({ (1...30).contains($0) }) ?? true,
      intent.ordinal.map({ (1...30).contains($0) }) ?? true
    else { return nil }
    if let host = intent.host {
      guard host.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil
      else { return nil }
    }
    return intent
  }

  // Resolve explicit constraints against the original request, even when the planner
  // returns malformed JSON. Never synthesize a write from a partial interpretation.
  static func resolve(_ model: Self?, question: String, hasSelection: Bool) -> Self? {
    let text = question.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    func says(_ pattern: String) -> Bool {
      text.range(of: pattern, options: .regularExpression) != nil
    }
    if says(#"^(?:clipboard (?:nghĩa )?là gì|what is (?:a |the )?clipboard|define clipboard)[ ?.]*$"#) {
      return Self(operation: .chat)
    }
    if says(#"^(?:(?:tính|calculate|compute|what is)\s+)?[\d\s.,()+*/×÷−-]*\d\s*[-+*/×÷−]\s*\d"#),
      !AgentSession.referencesClipboard(text), !says(#"\b(?:mục|kết quả|items?|results?)\b"#)
    { return Self(operation: .chat) }
    if hasSelection && (model == nil || model?.operation == .chat) { return model }
    let negatedCommand = says(#"\b(?:đừng|không|do not|don't)\s+(?:xoá|xóa|ghim|delete|pin)\b"#)
    if model?.operation == .command && !negatedCommand { return model }
    if negatedCommand && !says(#"\b(?:tìm|cho xem|find|show)\b"#) { return Self(operation: .chat) }
    if let match = text.firstMatch(of: #/\b(hai|ba|bốn|năm|[2-9]|[12][0-9]|30) mục đầu\b/#),
      says(#"khác nhau|so sánh|giống nhau"#)
    {
      let number = Int(match.1) ?? ["hai": 2, "ba": 3, "bốn": 4, "năm": 5][String(match.1)]
      return Self(operation: .explainResult, limit: number)
    }
    if let match = text.firstMatch(of: #/\b(?:mục|kết quả|item|result)\s+(?:(?:thứ|số)\s+)?(\d+|nhất|hai|ba|bốn|năm)\b/#),
      let index = Int(match.1) ?? ["nhất": 1, "hai": 2, "ba": 3, "bốn": 4, "năm": 5][String(match.1)]
    {
      if says(#"\b(?:trích|lấy|extract|get)\s+(?:các |the )?(?:links?|urls?|đường dẫn|liên kết)\b"#) {
        return Self(operation: .extractResult, ordinal: index)
      }
      if says(#"giải thích|nói gì|tóm tắt|explain|summari[sz]e"#) {
        return Self(operation: .explainResult, ordinal: index)
      }
    }
    let subset = says(#"\b(?:trong số đó|trong các kết quả đó|among those|of those)\b"#)
    let lookup = says(#"\b(?:tìm|cho xem|liệt kê|find|show|list)\b"#)
    let negative = says(#"\b(?:chưa ghim|không ghim|unpinned|not pinned)\b"#)
    let positive = says(#"\b(?:đã ghim|pinned)\b"#)
    let exclusion = says(#"\b(?:bỏ qua|ngoại trừ|trừ|except|excluding)\b"#)
    var plan = model ?? Self(operation: .search)
    if subset {
      plan = Self(operation: model?.operation == .explainResult ? .explainResult : .showResult)
    } else if lookup && (negative || positive || exclusion || negatedCommand
      || says(#"\b(?:chính xác|nguyên văn|exactly)\b"#)) {
      if plan.operation != .analyze { plan.operation = .search }
    } else if model == nil { return nil }
    guard [.search, .analyze, .showResult, .explainResult].contains(plan.operation) else { return plan }
    if let exact = question.firstMatch(of: #/(?i)\b(?:chứa(?: chính xác)?|chính xác|nguyên văn|exactly|containing)\s+["“]([^"”]+)["”]/#) {
      plan.literal = String(exact.1)
      plan.topic = nil
    }
    if let exact = question.firstMatch(of: #/(?i)\b(?:chính xác|nguyên văn|exactly)\s+([\p{L}0-9_./-]+)\s*$/#) {
      plan.literal = String(exact.1)
      plan.topic = nil
    }
    if plan.literal == nil {
      if negative || positive { plan.pinned = !negative }
      if says(#"\b(?:tính tổng|nhóm theo|group by|calculate|sum up)\b"#) {
        plan.operation = subset ? .explainResult : .analyze
      }
      if says(#"\b(?:links?|urls?|đường dẫn|liên kết)\s+(?:github|gitlab)\b"#) {
        plan.host = text.contains("github") ? "github.com" : "gitlab.com"
        plan.kind = "url"
        plan.topic = nil
      }
      if plan.kind == nil && says(#"\b(?:tìm|xem|lấy|lọc) (?:các )?ảnh\b"#) { plan.kind = "image" }
      if plan.kind == nil && says(#"\b(?:tìm|xem|lấy|lọc) (?:các )?(?:links?|urls?|đường dẫn|liên kết)\b"#) {
        plan.kind = "url"
      }
      if let topic = plan.topic?.lowercased(),
        ["mục đã ghim", "đã ghim", "ghim", "chưa ghim", "pinned", "unpinned", "ảnh chưa ghim"].contains(topic)
      { plan.topic = nil }
    }
    if let literal = plan.literal {
      if question.localizedCaseInsensitiveContains(literal) { return plan.grounded(in: question) }
      plan.literal = nil
    }
    let apps = ["safari", "chrome", "firefox", "edge", "arc", "slack", "discord", "xcode", "android studio", "vivaldi"]
    if let source = plan.source, !text.contains(source.lowercased()) { plan.source = nil }
    if !exclusion || !text.contains(plan.excludedSource?.lowercased() ?? "") { plan.excludedSource = nil }
    for app in apps {
      if says(#"\b(?:bỏ qua|ngoại trừ|trừ|except|excluding)\s+(?:[^,.;]{0,35}\s+)?"# + app + #"\b"#) {
        plan.excludedSource = app
        if plan.source?.lowercased().contains(app) == true { plan.source = nil }
      } else if says(#"\b(?:từ|from|trên|trong)\s+(?:ứng dụng |app )?"# + app + #"\b"#) {
        plan.source = app
      }
    }
    return plan.grounded(in: question)
  }

  func grounded(in question: String) -> Self {
    var plan = self
    let lower = question.lowercased()
    func says(_ pattern: String) -> Bool {
      lower.range(of: pattern, options: .regularExpression) != nil
    }
    // A search followed by an explicit read-only question still needs an answer phase.
    if plan.operation == .search && says(
      #"\b(?:rồi|sau đó|then|và|and)\s+(?:hãy\s+)?(?:cho biết|tóm tắt|giải thích|phân tích|so sánh|tell me|summari[sz]e|explain|compare|analy[sz]e)\b"#
    ) {
      plan.operation = .analyze
    }
    if plan.extractLinks == true && !says(#"\b(?:links?|urls?|liên kết|đường dẫn)\b|链接|リンク"#) {
      plan.extractLinks = nil
    }
    if let literal = plan.literal,
      !says(#"\b(?:có chữ|có chứa|chứa|nguyên văn|chính xác|containing|contains|exactly|verbatim)\b"#)
      && !question.contains("\"" + literal + "\"") && !question.contains("“" + literal + "”")
    {
      plan.literal = nil
    }
    // A time window isn't a request to cap the result list.
    if [.search, .analyze, .showResult, .explainResult].contains(plan.operation) {
      // Models sometimes return a type name as the entire search topic.
      if let topic = plan.topic?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
        plan.literal == nil, plan.extractLinks != true,
        !says(#"\b(?:về|liên quan|about|related to|chứa|containing)\b"#)
      {
        let types = [
          ("imageLink", ["link ảnh", "đường dẫn ảnh", "liên kết ảnh", "image links"]),
          ("url", AgentWords.urlWords + ["urls", "links"]),
          ("image", AgentWords.imageWords + ["hình ảnh", "images", "photos", "pictures"]),
          ("file", AgentWords.fileWords + ["files"]),
        ]
        if let (kind, _) = types.first(where: { $0.1.contains(topic) }),
          plan.kind == nil || plan.kind == kind
        {
          plan.kind = kind
          plan.topic = nil
        }
      }
      let periods = Period.phrases.filter { _, words in
        words.contains { word in
          says(#"(?<![\p{Latin}0-9])"# + NSRegularExpression.escapedPattern(for: word) + #"(?![\p{Latin}0-9])"#)
        }
      }
      if periods.count == 1, plan.literal == nil { plan.period = periods[0].0 }
      if plan.literal == nil,
        let count = lower.firstMatch(of: #/\b([1-9][0-9]?)\s+(?:ảnh|hình|mục|đoạn|tệp|liên kết|links?|urls?|files?|items?|images?|photos?)\b/#),
        let value = Int(count.1), value <= 30
      {
        plan.limit = value
      }
    }
    if plan.operation == .search && plan.limit == nil && says(#"\b(?:cái|mục|đoạn|tệp)\b.*\bvừa (?:copy|sao chép)\b"#) {
      plan.limit = 1
    }
    if let limit = plan.limit {
      let counts = lower.replacingOccurrences(
        of: #"\b\d+\s*(?:ngày|tuần|tháng|năm|days?|weeks?|months?|years?)\b"#,
        with: "", options: .regularExpression)
      let words = [1: "một|one|first", 2: "hai|two", 3: "ba|three", 4: "bốn|four", 5: "năm|five"]
      let number = words[limit].map { "\(limit)|" + $0 } ?? String(limit)
      let explicit = counts.range(
        of: #"\b(?:"# + number + #")\b"#, options: .regularExpression) != nil
      if !explicit && !(limit == 1 && says(#"\b(?:gần nhất|mới nhất|cuối cùng|vừa copy|vừa sao chép|latest|most recent|last(?=\s+(?:item|image|file|link|photo)))\b"#)) {
        plan.limit = nil
      }
    }
    if plan.pinned != nil && !says(#"\b(?:ghim|pinned|unpinned|angeheftet)\b|置顶|ピン留め|고정"#) {
      plan.pinned = nil
    }
    return plan
  }

  func matches(_ item: Clip, now: Date) -> Bool {
    guard item.agentEligible else { return false }
    if let kind {
      if kind == "imageLink" {
        guard item.kind == "url", item.matchesFilterType("image") else { return false }
      } else if !item.matchesFilterType(kind) { return false }
    }
    if let pinned, item.pinned != pinned { return false }
    if let excludedSource, item.source.localizedCaseInsensitiveContains(excludedSource) { return false }
    if let source, !item.source.localizedCaseInsensitiveContains(source) { return false }
    if let literal,
      ![item.content, item.note, item.extraText].contains(where: { $0.localizedStandardContains(literal) })
    { return false }
    if let host {
      let expected = host.lowercased()
      guard AgentEvidence.links(item).contains(where: {
        guard let candidate = URL(string: $0)?.host?.lowercased() else { return false }
        return candidate == expected || candidate.hasSuffix("." + expected)
      }) else { return false }
    }
    if let period, period.bounds(at: now)?.contains(item.date) != true { return false }
    return true
  }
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
  private mutating func clearResult() {
    evidence = nil
    receipt = nil
    page = nil
    plan = nil
    failure = nil
  }

  mutating func run(_ request: String, library: Library, now: Date = Date()) -> Bool {
    clearResult()
    let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = text.lowercased()
    if Self.injection.contains(where: lower.contains) {
      failure = "ai_error_generic"
      return true
    }
    return pipeline(text, library: library, now: now) || runSingle(text, library: library, now: now)
  }
  mutating func execute(
    _ intent: AgentIntent, original: String, library: Library, now: Date = Date()
  ) async -> Bool {
    clearResult()
    guard !Self.injection.contains(where: original.lowercased().contains) else {
      failure = "ai_error_generic"
      return true
    }
    switch intent.operation {
    case .chat:
      return false
    case .command:
      // The model cannot supply an action or a target. Only the existing confirmation path can edit.
      guard original.range(of: Self.actionPattern, options: .regularExpression) != nil else {
        return false
      }
      return run(original, library: library, now: now)
    case .showResult, .explainResult, .extractResult:
      if let number = intent.ordinal, !(1...30).contains(number) {
        failure = "ai_error_reference_not_found"
        return true
      }
      let ids = intent.ordinal.map { number in
        active.indices.contains(number - 1) ? [active[number - 1]] : []
      } ?? active
      let indexed = Dictionary(library.clips.filter(\.agentEligible).map { ($0.id, $0) },
                               uniquingKeysWith: { first, _ in first })
      let items = ids.compactMap { indexed[$0] }
      guard !items.isEmpty, items.count == ids.count else {
        failure = "ai_error_reference_not_found"
        return true
      }
      if intent.operation == .explainResult, let required = intent.limit, required > items.count {
        failure = "ai_error_reference_not_found"
        return true
      }
      let filtered = items.filter { intent.matches($0, now: now) }
      show(filtered, intent: intent)
      return true
    case .search, .analyze:
      let candidates = library.clips.filter { intent.matches($0, now: now) }.sorted { $0.date > $1.date }
      let items: [Clip]
      if let topic = intent.topic, intent.literal == nil {
        let records = Retrieval.candidates("", candidates)
        guard let indices = try? await Retrieval.shared.ranked(topic, items: records),
          !Task.isCancelled else { return false }
        items = indices.map { candidates[$0] }
      } else {
        items = candidates
      }
      show(items, intent: intent)
      active = page?.ids ?? []
      return true
    }
  }

  private mutating func show(_ items: [Clip], intent: AgentIntent) {
    let extracted = intent.extractLinks == true || intent.operation == .extractResult
    let matches = extracted ? items.filter { !AgentEvidence.links($0).isEmpty } : items
    let visible = Array(matches.prefix(intent.limit ?? 30))
    let imageGrid = intent.kind == "image"
    let title = extracted || intent.kind == "url" || intent.kind == "imageLink"
      ? "ai_result_url_count" : imageGrid ? "ai_result_image_count" : "ai_result_count"
    page = AgentPage(ids: visible.map(\.id), title: title, grid: imageGrid, total: matches.count,
                     extracted: extracted)
    if (intent.operation == .analyze || intent.operation == .explainResult), !visible.isEmpty {
      evidence = AgentEvidence(items: visible, extracted: extracted, total: intent.limit == nil ? matches.count : visible.count)
    }
  }

  mutating func route(_ request: String, library: Library, now: Date = Date()) async -> Bool {
    let question = request.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = question.lowercased()
    // Semantic ranking is read-only. Mutations continue through the exact command parser.
    guard !Self.injection.contains(where: lower.contains),
      question.range(of: Self.actionPattern, options: .regularExpression) == nil
    else { return run(question, library: library, now: now) }

    clearResult()
    if explainReference(question, library: library) { return true }

    let analytical = Self.asksForAnalysis(question)
    let searchVerb = AgentWords.searchWords.first { lower.hasPrefix($0 + " ") }
    let literalSearch = lower.range(
      of: #"(?i)\b(?:có chữ|có chứa|chứa|containing|contains|exactly|chính xác)\b"#,
      options: .regularExpression) != nil || question.contains("\"") || question.contains("“")
    let externalSearch = lower.range(
      of: #"(?i)\b(?:tìm cách|tìm trên (?:web|mạng|google)|search (?:the )?(?:web|internet)|look up online)\b"#,
      options: .regularExpression) != nil
    guard !literalSearch, !externalSearch else { return run(question, library: library, now: now) }

    var lead: String
    var subject: String
    if let topic = Retrieval.topic(in: question),
      Self.referencesClipboard(topic.lead) || searchVerb != nil
    {
      lead = topic.lead
      subject = topic.subject
    } else if let query = AgentQuery(question, now: now), !query.terms.isEmpty {
      lead = question
      subject = query.terms.joined(separator: " ")
    } else if let searchVerb, !analytical, AgentQuery(question, now: now) == nil {
      lead = searchVerb
      subject = String(question.dropFirst(searchVerb.count)).trimmingCharacters(in: .whitespaces)
    } else {
      return run(question, library: library, now: now)
    }
    for time in AgentIntent.Period.phrases.flatMap({ $0.1 }) {
      if let range = subject.range(of: " " + time, options: .caseInsensitive),
        range.upperBound == subject.endIndex
      {
        lead += " " + time
        subject.removeSubrange(range)
        break
      }
    }
    guard !subject.isEmpty,
      var query = AgentQuery(lead, now: now, allowSemanticAnalysis: true)
    else { return run(question, library: library, now: now) }
    query.terms = []
    let items = Retrieval.candidates(subject, library.clips).filter { query.matches(library.clips[$0.0]) }
    guard let ids = try? await Retrieval.shared.ranked(subject, items: items), !Task.isCancelled
    else { return false }
    active = ids.prefix(30).map { library.clips[$0].id }
    page = AgentPage(
      ids: active, title: query.title, grid: query.kinds == ["image"], total: ids.count)
    if analytical && !ids.isEmpty {
      evidence = AgentEvidence(items: ids.prefix(30).map { library.clips[$0] }, extracted: false, total: ids.count)
    }
    return true
  }

  static func referencesClipboard(_ text: String) -> Bool {
    let lower = text.lowercased()
    if lower.range(
      of: #"\b(?:clipboard là gì|clipboard nghĩa là gì|what is (?:a |the )?clipboard|define clipboard)\b"#,
      options: .regularExpression) != nil { return false }
    return lower.range(
      of: #"\b(?:clipboard|lịch sử sao chép|lịch sử copy|đã copy|vừa copy|đã sao chép|vừa sao chép|i copied)\b"#,
      options: .regularExpression) != nil
  }

  private static func asksForAnalysis(_ text: String) -> Bool {
    let lower = text.lowercased()
    return AgentWords.explanationWords.contains(where: lower.contains)
      || lower.range(
        of: #"(?i)\b(?:tóm tắt|phân tích|nói về gì|nói gì|summari[sz]e|analys[ei]s|compare)\b"#,
        options: .regularExpression) != nil
  }

  private mutating func explainReference(_ question: String, library: Library) -> Bool {
    guard Self.asksForAnalysis(question),
      let match = question.lowercased().firstMatch(
        of: #/(?:^|\s)(?:mục|kết quả|đoạn|cái|item|result)(?: thứ| số)?\s+#?([0-9]+|nhất|hai|ba|tư|bốn|năm|đầu tiên)\b/#)
    else { return false }
    let ordinals = ["nhất": 1, "đầu tiên": 1, "hai": 2, "ba": 3, "tư": 4, "bốn": 4, "năm": 5]
    guard let number = Int(match.1) ?? ordinals[String(match.1)],
      number > 0, active.indices.contains(number - 1),
      let item = library.clips.first(where: { $0.id == active[number - 1] && $0.agentEligible })
    else {
      failure = "ai_error_reference_not_found"
      return true
    }
    evidence = AgentEvidence(items: [item], extracted: false)
    return true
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
