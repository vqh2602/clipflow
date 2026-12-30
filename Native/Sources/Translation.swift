import SwiftUI

enum Translation {
  static let languages = [
    "vi": "Tiếng Việt", "en": "English", "ja": "日本語", "zh-CN": "简体中文", "zh-TW": "繁體中文", "ko": "한국어",
    "de": "Deutsch", "fr": "Français", "es": "Español", "ru": "Русский", "it": "Italiano",
    "pt": "Português", "th": "ไทย", "id": "Indonesia", "hi": "हिन्दी",
  ]
  static func request(text: String, target: String, source: String = "auto", readings: Bool = false, fallback: Bool = false) throws -> URLRequest {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, languages[target] != nil, source == "auto" || languages[source] != nil
    else { throw URLError(.badURL) }
    var parts = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
    if fallback { parts.host = "translate.google.com" }
    var query = [("client", "gtx"), ("sl", source), ("tl", target), ("dt", "t")]
    if readings { query.append(("dt", "rm")) }
    query.append(("q", value))
    parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    guard let url = parts.url else { throw URLError(.badURL) }
    var request = URLRequest(url: url, timeoutInterval: 25)
    request.setValue(
      "Mozilla/5.0 (Macintosh; Intel Mac OS X) AppleWebKit/537.36 Safari/537.36",
      forHTTPHeaderField: "User-Agent")
    return request
  }
  static func parse(_ data: Data) throws -> String {
    guard let body = try JSONSerialization.jsonObject(with: data) as? [Any],
      let lines = body.first as? [Any]
    else { throw URLError(.cannotParseResponse) }
    let text = lines.compactMap { ($0 as? [Any])?.first as? String }.joined().trimmingCharacters(
      in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw URLError(.cannotParseResponse) }
    return text
  }
  static func translate(text: String, target: String, source: String = "auto") async throws
    -> String
  {
    try await SpokenTranslation.fetch(input: text, source: source, target: target).text
  }
}

actor TranslationNetwork {
  static let shared = TranslationNetwork()
  struct RateLimited: Error {}
  private var retryAfter = Date.distantPast
  private let session: URLSession

  init(session: URLSession = URLSession(configuration: .ephemeral)) {
    self.session = session
  }

  func load(_ request: URLRequest) async throws -> Data {
    try Task.checkCancellation()
    guard Date() >= retryAfter else { throw RateLimited() }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    if http.statusCode == 429 {
      let now = Date()
      retryAfter = max(retryAfter, Self.retryDate(http.value(forHTTPHeaderField: "Retry-After"), now: now))
      throw RateLimited()
    }
    guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
    return data
  }

  static func retryDate(_ header: String?, now: Date) -> Date {
    if let header {
      if let seconds = Int(header), seconds > 0 { return now.addingTimeInterval(Double(seconds)) }
      let parser = DateFormatter()
      parser.locale = Locale(identifier: "en_US_POSIX")
      parser.timeZone = TimeZone(secondsFromGMT: 0)
      parser.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
      if let date = parser.date(from: header), date > now { return date }
    }
    return now.addingTimeInterval(60)
  }
}

struct TranslationView: View {
  let source: String
  @ObservedObject var store: Store
  @AppStorage("targetTranslationLanguage") var target = "vi"
  @Environment(\.dismiss) var dismiss
  @State private var task: Task<Void, Never>?
  private var busy: Bool { task != nil }
  @State private var sourceLanguage = "auto"
  @State var result = ""
  @State private var failure: LocalizedStringKey?
  @State private var copyFailed = false
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("translate_text").font(.title2.bold())
        Spacer()
        Picker("translation_language", selection: $target) {
          ForEach(Translation.languages.keys.sorted(), id: \.self) { code in
            Text(Translation.languages[code] ?? code).tag(code)
          }
        }.frame(width: 185).disabled(busy)
        Button("Close") { dismiss() }
      }
      Picker("translation_source", selection: $sourceLanguage) {
        Text("translation_auto").tag("auto")
        ForEach(Translation.languages.keys.sorted(), id: \.self) { code in
          Text(Translation.languages[code] ?? code).tag(code)
        }
      }.disabled(busy)
      Text(source).lineLimit(4).foregroundStyle(.secondary)
      Text("translation_privacy").font(.caption)
      Button("translate_text") { translate() }
        .disabled(busy || source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .buttonStyle(.borderedProminent)
      if busy { ProgressView() }
      if let failure { Text(failure).foregroundStyle(.red) }
      if copyFailed { Text("copy_failed").foregroundStyle(.red) }
      ScrollView {
        Text(result).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      }
      if !result.isEmpty {
        HStack {
          Button("copy") {
            apply(result)
          }
          ShareLink(item: result).help("share_clipboard")
        }
      }
    }.padding().frame(width: 520, height: 405)
      .onAppear { if Translation.languages[target] == nil { target = "vi" } }
      .onChange(of: [target, sourceLanguage]) { _, _ in
        result = ""
        failure = nil
        copyFailed = false
      }
      .onDisappear { task?.cancel() }
  }

  private func translate() {
    guard !busy else { return }
    failure = nil
    copyFailed = false
    result = ""
    let language = target
    let inputLanguage = sourceLanguage
    let revision = store.clipboardRevision
    task = Task {
      defer { task = nil }
      do {
        let translated = try await Translation.translate(
          text: source, target: language, source: inputLanguage)
        guard !Task.isCancelled else { return }
        result = translated
        if store.clipboardRevision == revision { apply(translated) }
      } catch {
        if !Task.isCancelled { failure = error is TranslationNetwork.RateLimited ? "translate_limited" : "translate_failed" }
      }
    }
  }

  private func apply(_ translated: String) {
    if store.copyResult(translated, notice: "translate_success") {
      dismiss()
    } else {
      copyFailed = true
    }
  }
}
