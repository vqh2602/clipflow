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
  static func lexical(_ query: String, _ items: [(Int, String)]) -> [Int] {
    func normalize(_ s: String) -> String {
      s.folding(
        options: [.diacriticInsensitive, .caseInsensitive],
        locale: Locale(identifier: "en_US_POSIX"))
    }
    let phrase = normalize(HistorySearch(query).terms.joined(separator: " "))
    let terms = Set(phrase.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    if terms.isEmpty { return items.prefix(50).map { $0.0 } }
    var matches = [(Int, Int)]()
    for (i, text) in items {
      let body = normalize(text)
      let count = terms.filter { body.contains($0) }.count
      if count > 0 { matches.append((i, count + (body.contains(phrase) ? 2 : 0))) }
    }
    matches.sort { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
    return matches.prefix(50).map { $0.0 }
  }
  func search(_ query: String, clips: [Clip], limit: Int) throws -> String {
    let items = Self.candidates(query, clips)
    try Task.checkCancellation()
    let words = Self.lexical(query, items)
    let phrase = HistorySearch(query).terms.joined(separator: " ")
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
    let ids = Self.fuse(words, scores.prefix(30).map { $0.0 })
    return ChatText.excerpts(ids: ids, clips: clips, limit: limit)
  }
}
