import SwiftUI

enum Translation {
  static let languages = [
    "vi": "Tiếng Việt", "en": "English", "ja": "日本語", "zh-CN": "简体中文", "zh-TW": "繁體中文", "ko": "한국어",
    "de": "Deutsch", "fr": "Français", "es": "Español", "ru": "Русский", "it": "Italiano",
    "pt": "Português", "th": "ไทย", "id": "Indonesia", "hi": "हिन्दी",
  ]
  static func request(text: String, target: String, source: String = "auto", readings: Bool = false) throws -> URLRequest {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, languages[target] != nil, source == "auto" || languages[source] != nil
    else { throw URLError(.badURL) }
    var parts = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
    parts.queryItems = ["client": "gtx", "sl": source, "tl": target, "dt": "t", "q": value].map {
      URLQueryItem(name: $0.key, value: $0.value)
    }
    if readings { parts.queryItems?.append(URLQueryItem(name: "dt", value: "rm")) }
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
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(
      for: request(text: text, target: target, source: source))
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    return try parse(data)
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
  @State var failed = false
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
      Text("Google Translate receives this text when you press Translate.").font(.caption)
      Button("translate_text") { translate() }
        .disabled(busy || source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .buttonStyle(.borderedProminent)
      if busy { ProgressView() }
      if failed { Text("translate_failed").foregroundStyle(.red) }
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
        failed = false
        copyFailed = false
      }
      .onDisappear { task?.cancel() }
  }

  private func translate() {
    guard !busy else { return }
    failed = false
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
        if !Task.isCancelled { failed = true }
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
