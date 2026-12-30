import CryptoKit
import NaturalLanguage

actor Retrieval {
  static let shared = Retrieval()
  private var cache = [Data: [Double]]()
  static func similarity(_ a: [Double], _ b: [Double]) -> Double {
    guard a.count == b.count else { return 0 }
    var dot = 0.0
    var aa = 0.0
    var bb = 0.0
    for (x, y) in zip(a, b) {
      dot += x * y
      aa += x * x
      bb += y * y
    }
    return aa > 0 && bb > 0 ? dot / sqrt(aa * bb) : 0
  }
  static func fuse(_ words: [Int], _ vectors: [Int]) -> [Int] {
    var score = [Int: Double]()
    for list in [words, vectors] {
      for (rank, id) in list.enumerated() { score[id, default: 0] += 1 / Double(61 + rank) }
    }
    return score.keys.sorted { a, b in
      score[a] == score[b] ? a < b : score[a]! > score[b]!
    }
  }
  static func candidates(_ query: String, _ clips: [Clip]) -> [(Int, String)] {
    var filters = HistorySearch(query)
    filters.terms = []
    return clips.prefix(5000).enumerated().compactMap { i, item in
      guard filters.matches(item), item.agentEligible else { return nil }
      let body = item.kind == "image" ? "" : String(item.content.prefix(4000))
      let value = [
        body, item.note, item.extraText, item.source, item.folders.sorted().joined(separator: " "),
      ]
      .joined(separator: " ")
      return (i, value)
    }
  }
  // These phrase groups help when the OS has no sentence embedding for Vietnamese.
  private static let concepts = [
    ["hoa don", "invoice", "billing", "bill"],
    ["bien lai", "receipt", "chung tu thanh toan", "payment receipt"],
    ["thanh toan", "payment", "chi tra", "pay"],
    ["hop dong", "contract", "thoa thuan", "agreement"],
    ["bao gia", "quotation", "price quote", "de xuat gia"],
    ["don hang", "purchase order", "order confirmation", "phieu dat hang"],
    ["phan quyen", "quyen truy cap", "kiem soat truy cap", "access control", "authorization", "rbac"],
    ["dang nhap", "login", "sign in", "xac thuc", "authentication"],
    ["bao loi", "loi phan mem", "su co", "bug report", "software issue", "incident"],
    ["hoa don dien tu", "e invoice", "electronic invoice"],
  ]
  private static let commonWords: Set<String> = [
    "the", "a", "an", "is", "are", "and", "or", "to", "of", "in", "on", "for", "with", "i",
    "my", "me", "you", "can", "please", "show", "find", "search", "look", "about", "what",
    "how", "tell", "summarize", "this", "that", "these", "those", "clipboard", "history", "copied",
    "toi", "minh", "cho", "co", "cua", "ve", "va", "la", "thi", "trong", "nhung", "cac",
    "tim", "kiem", "nay", "do", "gi", "nao", "da", "duoc", "hay", "giup", "voi", "muc", "doan",
    "noi", "dung", "tom", "tat", "copy", "luu", "vua", "sao", "chep",
  ]

  private static func normalized(_ value: String) -> [String] {
    value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
      .replacingOccurrences(of: "đ", with: "d")
      .split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  static func topic(in question: String) -> (lead: String, subject: String)? {
    guard let marker = question.range(
      of: #"(?i)\s+(?:có liên quan đến|liên quan (?:đến|tới)|nói về|về(?: chủ đề)?|related to|about|regarding)\s+"#,
      options: .regularExpression)
    else { return nil }
    let subject = question[marker.upperBound...].trimmingCharacters(
      in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?.!")))
    guard !subject.isEmpty else { return nil }
    return (String(question[..<marker.lowerBound]), subject)
  }

  static func lexical(_ query: String, _ items: [(Int, String)]) -> [Int] {
    let phrase = normalized(topic(in: query)?.subject ?? HistorySearch(query).terms.joined(separator: " "))
    if phrase.isEmpty { return items.prefix(50).map { $0.0 } }
    let terms = Set(phrase).subtracting(commonWords)
    guard !terms.isEmpty else { return [] }
    func bounded(_ tokens: [String]) -> String { " " + tokens.joined(separator: " ") + " " }
    let boundaryPhrase = bounded(phrase)
    let aliases = concepts.filter { group in
      group.contains { boundaryPhrase.contains(" " + $0 + " ") }
    }
    let documents = items.map { ($0.0, normalized($0.1)) }
    var frequency = [String: Int]()
    for (_, tokens) in documents {
      for term in terms.intersection(tokens) { frequency[term, default: 0] += 1 }
    }
    let weights = Dictionary(uniqueKeysWithValues: terms.map { term in
      (term, 1 + log(Double(documents.count + 1) / Double(frequency[term, default: 0] + 1)))
    })
    var matches = [(Int, Double)]()
    for (id, tokens) in documents {
      let matchesTerms = terms.intersection(tokens)
      let body = bounded(tokens)
      let matchesPhrase = body.contains(boundaryPhrase)
      let related = aliases.filter { group in group.contains { body.contains(" " + $0 + " ") } }
      guard matchesPhrase || !related.isEmpty
        || (!matchesTerms.isEmpty && (terms.count <= 2 || matchesTerms.count >= 2
             || matchesTerms.contains(where: { $0.count > 5 })))
      else { continue }
      let score = matchesTerms.sorted().reduce(0.0) { $0 + (weights[$1] ?? 1) }
        + (matchesPhrase ? 5 : 0) + Double(related.count) * 4
      matches.append((id, score))
    }
    matches.sort { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
    return matches.prefix(50).map { $0.0 }
  }

  func search(_ query: String, clips: [Clip], limit: Int) throws -> String {
    let ids = try ranked(query, items: Self.candidates(query, clips))
    return ChatText.excerpts(ids: ids, clips: clips, limit: limit)
  }

  func ranked(_ query: String, items: [(Int, String)]) throws -> [Int] {
    try Task.checkCancellation()
    let phrase = Self.topic(in: query)?.subject ?? HistorySearch(query).terms.joined(separator: " ")
    let tokens = Set(Self.normalized(phrase)).subtracting(Self.commonWords)
    if tokens.isEmpty {
      if phrase.isEmpty { return items.prefix(50).map { $0.0 } }
      let normalized = Self.normalized(query).joined(separator: " ")
      let asksForLatest = ["vua copy", "vua sao chep", "just copied"].contains(where: normalized.contains)
      return asksForLatest ? items.prefix(1).map { $0.0 } : []
    }
    let words = Self.lexical(query, items)
    var scores = [(Int, Double)]()
    if !items.isEmpty, !phrase.isEmpty,
      let language = NLLanguageRecognizer.dominantLanguage(for: phrase),
      let model = NLEmbedding.sentenceEmbedding(for: language),
      let target = model.vector(for: String(phrase.prefix(512)))
    {
      let priority = Set(words)
      var next = [Data: [Double]]()
      for (offset, entry) in items.enumerated() where offset < 120 || priority.contains(entry.0) {
        try Task.checkCancellation()
        let text = String(entry.1.prefix(512))
        let key = Data(SHA256.hash(data: Data((language.rawValue + "\n" + text).utf8)))
        guard let vector = next[key] ?? cache[key] ?? model.vector(for: text) else { continue }
        next[key] = vector
        let similarity = Self.similarity(target, vector)
        if similarity > 0.4 { scores.append((entry.0, similarity)) }
      }
      cache = next
    }
    scores.sort { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
    return Self.fuse(words, scores.prefix(30).map { $0.0 })
  }
}
