import Translation
import AVFoundation
import NaturalLanguage
import SwiftUI

enum EnglishReading {
  // CMUdict (cmusphinx/cmudict), compressed with NSData.zlib. License bundled alongside.
  private static let words: [Substring: Substring] = {
    guard let path = Bundle.main.path(forResource: "CMUdict", ofType: "bin"),
      let data = try? NSData(contentsOfFile: path)?.decompressed(using: .zlib)
    else { return [:] }
    let source = String(decoding: data as Data, as: UTF8.self)
    var entries = [Substring: Substring]()
    entries.reserveCapacity(130000)
    for line in source.split(separator: "\n") {
      guard let split = line.firstIndex(of: " ") else { continue }
      entries[line[..<split]] = line[line.index(after: split)...].prefix { $0 != "#" }
    }
    return entries
  }()

  private static let symbols = [
    "AA": "ɑ", "AE": "æ", "AH": "ʌ", "AO": "ɔ", "AW": "aʊ", "AY": "aɪ", "CH": "tʃ", "DH": "ð",
    "EH": "ɛ", "ER": "ɝ", "EY": "eɪ", "HH": "h", "IH": "ɪ", "IY": "i", "JH": "dʒ", "NG": "ŋ",
    "OW": "oʊ", "OY": "ɔɪ", "R": "ɹ", "SH": "ʃ", "TH": "θ", "UH": "ʊ", "UW": "u", "Y": "j",
    "ZH": "ʒ",
  ]
  static func recognizesShortPhrase(_ text: String) -> Bool {
    guard text.utf8.count <= 80, text.utf8.allSatisfy({ $0 < 128 }) else { return false }
    let tokens = text.lowercased().split { !$0.isLetter }
    guard (1...4).contains(tokens.count) else { return false }
    return tokens.filter { words[$0] != nil }.count * 2 > tokens.count
  }

  static func transcribe(_ text: String) -> String? {
    var found = false
    let output = text.replacingOccurrences(of: "’", with: "'").replacing(
      #/[a-zA-Z]+(?:'[a-zA-Z]+)*/#
    ) { match in
      guard let sounds = words[match.output.lowercased()[...]] else { return String(match.output) }
      found = true
      let parts = sounds.split(separator: " ")
      let multi = parts.filter { $0.last?.isNumber == true }.count > 1
      var result = ""
      var consonants = ""
      for part in parts {
        let key = String(part.prefix { !$0.isNumber })
        let sound = part == "AH0" ? "ə" : part == "ER0" ? "ɚ" : symbols[key] ?? key.lowercased()
        if part.last?.isNumber == true {
          if multi && part.last == "1" { result += "ˈ" }
          result += consonants + sound
          consonants = ""
        } else {
          consonants += sound
        }
      }
      return result + consonants
    }
    return found ? "/" + output + "/" : nil
  }
}

struct SpokenTranslation: Sendable {
  let text: String
  let language: String
  let inputReading: String?
  let outputReading: String?

  static func parse(_ data: Data, input: String, source: String, target: String) throws -> Self {
    let text = try Translation.parse(data)
    let body = try JSONSerialization.jsonObject(with: data) as? [Any] ?? []
    let rows = body.first as? [Any] ?? []
    let detected = body.count > 2 ? body[2] as? String : nil
    let language = source == "auto" ? detected ?? detect(input) : source
    return make(text: text, input: input, language: language, target: target, rows: rows)
  }

  private static func make(text: String, input: String, language: String, target: String,
                           rows: [Any] = []) -> Self {
    func reading(_ value: String, code: String, column: Int) -> String? {
      if code == "en", let ipa = EnglishReading.transcribe(value) { return ipa }
      let roman = rows.compactMap { row -> String? in
        guard let fields = row as? [Any], fields.count > column else { return nil }
        return fields[column] as? String
      }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
      if !roman.isEmpty && roman != value { return roman }
      guard ["zh", "ja", "ko", "hi", "ru", "th"].contains(String(code.prefix(2))),
        let latin = value.applyingTransform(.toLatin, reverse: false), latin != value
      else { return nil }
      return latin
    }
    return Self(
      text: text, language: language, inputReading: reading(input, code: language, column: 3),
      outputReading: reading(text, code: target, column: 2))
  }

  static func detect(_ input: String) -> String {
    let recognizer = NLLanguageRecognizer()
    recognizer.languageConstraints = Translation.languages.keys.map {
      $0 == "zh-CN" ? .simplifiedChinese : $0 == "zh-TW" ? .traditionalChinese : NLLanguage(rawValue: $0)
    }
    recognizer.processString(input)
    let language = recognizer.dominantLanguage ?? .english
    // Very short fragments give weak scores, especially with names and missing punctuation.
    if language != .english, (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0) < 0.5,
      EnglishReading.recognizesShortPhrase(input) { return "en" }
    let code = language.rawValue
    return code == "zh-Hans" ? "zh-CN" : code == "zh-Hant" ? "zh-TW" : code
  }

  static func local(input: String, source: String, target: String) async throws -> Self? {
    guard #available(macOS 26, *) else { return nil }
    let language = source == "auto" ? detect(input) : source
    guard language != target else { return nil }
    let from = Locale.Language(identifier: language)
    let to = Locale.Language(identifier: target)
    guard await LanguageAvailability().status(from: from, to: to) == .installed else { return nil }
    try Task.checkCancellation()
    let session = TranslationSession(installedSource: from, target: to)
    let result = try await session.translate(input)
    let text = result.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    return make(text: text, input: input, language: language, target: target)
  }

  static func fetch(input: String, source: String, target: String) async throws -> Self {
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, Translation.languages[target] != nil,
      source == "auto" || Translation.languages[source] != nil else { throw URLError(.badURL) }
    try Task.checkCancellation()
    if let result = try? await local(input: value, source: source, target: target) {
      return result
    }
    try Task.checkCancellation()
    return try await resolve(input: value, source: source, target: target) { request in
      try await TranslationNetwork.shared.load(request)
    }
  }

  static func resolve(input: String, source: String, target: String,
                      load: (URLRequest) async throws -> Data) async throws -> Self {
    func attempt(fallback: Bool) async throws -> Self {
      let request = try Translation.request(
        text: input, target: target, source: source, readings: !fallback, fallback: fallback)
      let data = try await load(request)
      try Task.checkCancellation()
      return try parse(data, input: input, source: source, target: target)
    }
    do {
      return try await attempt(fallback: false)
    } catch {
      try Task.checkCancellation()
      guard (error as? URLError)?.code == .cannotParseResponse ||
        (error as NSError).domain == NSCocoaErrorDomain else { throw error }
      // Keep translation available when the pronunciation request fails.
      return try await attempt(fallback: true)
    }
  }
}

@MainActor final class NotchTranslationSession: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
  @Published var input = "" { didSet { if oldValue != input { reset() } } }
  @Published var source = "auto" { didSet { if oldValue != source { reset() } } }
  @Published var target =
    UserDefaults.standard.string(forKey: "targetTranslationLanguage")
    .flatMap { Translation.languages[$0] == nil ? nil : $0 } ?? "vi"
  {
    didSet { if oldValue != target { reset() } }
  }
  @Published var result: SpokenTranslation?
  @Published var failure: LocalizedStringKey?
  @Published var speakingOutput: Bool?
  @Published private(set) var task: Task<Void, Never>?
  private lazy var speaker = AVSpeechSynthesizer()
  private var current: ObjectIdentifier?
  var inputLanguage: String {
    source == "auto" ? result?.language ?? SpokenTranslation.detect(input) : source
  }

  func reset() {
    task?.cancel()
    task = nil
    result = nil
    failure = nil
    stop()
  }

  func swap() {
    let from = inputLanguage
    let previous = result
    let original = input
    let destination = target
    guard Translation.languages[from] != nil else { return }
    target = from
    source = destination
    if let previous {
      input = previous.text
      result = SpokenTranslation(
        text: original, language: destination, inputReading: previous.outputReading,
        outputReading: previous.inputReading)
    }
  }

  func translate() {
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, task == nil else { return }
    reset()
    task = Task { [source, target] in
      defer { if !Task.isCancelled { task = nil } }
      do {
        let translated = try await SpokenTranslation.fetch(
          input: value, source: source, target: target)
        guard !Task.isCancelled else { return }
        result = translated
      } catch is TranslationNetwork.RateLimited {
        if !Task.isCancelled { failure = "translate_limited" }
      } catch {
        if !Task.isCancelled {
          failure = "\(AppLanguage.text("translate_failed")) · \(error.localizedDescription)"
        }
      }
    }
  }

  func stop() {
    guard current != nil else { return }
    current = nil
    speakingOutput = nil
    speaker.stopSpeaking(at: .immediate)
  }

  func speak(output: Bool) {
    let wasSpeaking = speakingOutput == output
    stop()
    guard !wasSpeaking else { return }
    let code = output ? target : inputLanguage
    let locale =
      ["en": "en-US", "vi": "vi-VN", "zh-TW": "zh-TW", "zh-CN": "zh-CN", "pt": "pt-BR"][code]
      ?? code
    let utterance = AVSpeechUtterance(string: output ? result?.text ?? "" : input)
    guard
      let voice = AVSpeechSynthesisVoice(language: locale)
        ?? AVSpeechSynthesisVoice.speechVoices().first(where: { $0.language.hasPrefix(code + "-") })
    else {
      failure = "notch_voice_missing"
      return
    }
    failure = nil
    utterance.voice = voice
    utterance.rate = 0.45
    current = ObjectIdentifier(utterance)
    speakingOutput = output
    speaker.delegate = self
    speaker.speak(utterance)
  }

  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    let id = ObjectIdentifier(utterance)
    Task { @MainActor in
      if self.current == id {
        self.current = nil
        self.speakingOutput = nil
      }
    }
  }
}

struct NotchTranslation: View {
  @ObservedObject var session: NotchTranslationSession
  let store: Store
  @AppStorage("accentColor") private var key = "indigo"
  @Environment(\.accessibilityReduceMotion) private var reduce
  @FocusState private var focused: Bool
  @State private var copied = false
  @State private var rotation = 0.0
  @State private var appeared = false
  private var accent: Color { Palette.color(key) }
  private var busy: Bool { session.task != nil }
  private var empty: Bool { session.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    VStack(spacing: 9) {
      HStack(spacing: 8) {
        card(output: false)
        Button {
          rotation += 180
          session.swap()
        } label: {
          Image(systemName: "arrow.left.arrow.right")
            .rotationEffect(.degrees(reduce ? 0 : rotation))
            .animation(.spring(duration: 0.46, bounce: 0.24), value: rotation)
            .frame(width: 30, height: 30).background(.primary.opacity(0.1), in: Circle())
        }.disabled(busy || (empty && session.source == "auto")).iconHint("notch_swap")
        card(output: true)
      }
      HStack(spacing: 10) {
        if let failure = session.failure {
          Text(failure).foregroundStyle(.orange).lineLimit(2)
        } else {
          Text("translation_privacy")
            .foregroundStyle(.secondary).lineLimit(2)
        }
        Spacer(minLength: 0)
        Button {
          if let value = NSPasteboard.general.string(forType: .string) { session.input = value }
          focused = true
        } label: {
          Label("notch_paste", systemImage: "doc.on.clipboard")
        }
        Button {
          if busy { session.reset() } else { session.translate() }
        } label: {
          Label(busy ? "cancel" : "translate_text", systemImage: busy ? "stop.fill" : "sparkles")
            .font(.subheadline.bold()).foregroundStyle(Palette.accent(key).foreground)
            .padding(.horizontal, 15).frame(height: 31)
            .background(accent.gradient, in: Capsule())
            .shadow(color: accent.opacity(empty ? 0 : 0.38), radius: 7)
        }.keyboardShortcut(.return, modifiers: .command).disabled(empty).opacity(empty ? 0.5 : 1)
      }.font(.caption)
    }.buttonStyle(NotchPress())
      .onAppear {
        withAnimation(reduce ? nil : .spring(duration: 0.45, bounce: 0.18)) { appeared = true }
      }
      .onDisappear { session.stop() }
      .onChange(of: session.result?.text) { copied = false }
      .animation(reduce ? nil : .smooth(duration: 0.28), value: session.result?.text)
      .animation(reduce ? nil : .smooth(duration: 0.23), value: busy)
  }

  private func card(output: Bool) -> some View {
    let reading = output ? session.result?.outputReading : session.result?.inputReading
    let talking = session.speakingOutput == output
    let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
    let active = talking || (busy && output)
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Menu {
          if !output {
            Button("translation_auto") { session.source = "auto" }
            Divider()
          }
          ForEach(Translation.languages.keys.sorted(), id: \.self) { code in
            Button(Translation.languages[code] ?? code) {
              if output { session.target = code } else { session.source = code }
            }
          }
        } label: {
          let code = output ? session.target : session.source
          HStack(spacing: 5) {
            Image(systemName: output ? "globe" : "character.bubble")
            Text(
              verbatim: Translation.languages[code] ?? session.result.flatMap {
                Translation.languages[$0.language]
              } ?? AppLanguage.text("translation_auto")
            )
            .font(.subheadline.bold()).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption2)
          }
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          .disabled(busy)
        Spacer(minLength: 1)
        if output {
          Button {
            if let text = session.result?.text {
              copied = store.writeClipboard(Clip(content: text, kind: "text"))
            }
          } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc").contentTransition(
              .symbolEffect(.replace))
          }.disabled(session.result == nil).iconHint(copied ? "copied" : "copy")
        } else if !empty {
          Button {
            session.input = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.iconHint("clear")
        }
        Button {
          session.speak(output: output)
        } label: {
          Image(systemName: talking ? "stop.fill" : "speaker.wave.2.fill")
            .contentTransition(.symbolEffect(.replace)).font(.system(size: 12))
            .frame(width: 28, height: 28)
            .foregroundStyle(talking ? Palette.accent(key).foreground : Color.primary)
            .background(talking ? accent : .primary.opacity(0.11), in: Circle())
        }.disabled(output ? session.result == nil : empty)
          .iconHint(talking ? "notch_stop_voice" : "notch_speak")
      }
      Group {
        if !output {
          TextEditor(text: $session.input).scrollContentBackground(.hidden).focused($focused)
            .disableAutocorrection(true)
            .overlay(alignment: .topLeading) {
              if session.input.isEmpty {
                Text("notch_translate_hint").foregroundStyle(.secondary).padding(.leading, 5)
                  .allowsHitTesting(false)
              }
            }
        } else if let result = session.result {
          ScrollView {
            Text(verbatim: result.text).textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }.id(result.text).transition(.opacity.combined(with: .offset(y: reduce ? 0 : 5)))
        } else {
          VStack(spacing: 4) {
            Image(systemName: "sparkles").font(.title2)
              .symbolEffect(.pulse, isActive: busy && !reduce)
            Text(busy ? "notch_translating" : "notch_translate_result").font(.caption)
          }.frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.secondary)
        }
      }.font(.system(size: 15, weight: output ? .medium : .regular))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      if let reading {
        Divider()
        ScrollView {
          Text(verbatim: reading).font(.system(size: 12, design: .rounded))
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: 31).foregroundStyle(.primary.opacity(0.82))
      }
    }.padding(.horizontal, 12).padding(.vertical, 10)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        shape.fill(.primary.opacity(0.065))
        shape.fill(
          LinearGradient(
            colors: [accent.opacity(output ? 0.23 : 0.09), .clear],
            startPoint: .topTrailing, endPoint: .bottomLeading))
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduce || !active)) { tick in
          let phase = active && !reduce ? tick.date.timeIntervalSinceReferenceDate * 2 : 0
          let glow = AngularGradient(
            colors: [accent, .white, accent.opacity(0.2), .clear, accent],
            center: .center, angle: .radians(phase))
          shape.strokeBorder(glow, lineWidth: active ? 2 : 1).opacity(active ? 0.9 : 0.26)
          if active {
            shape.strokeBorder(glow, lineWidth: 4).blur(radius: 6).opacity(0.6)
            ForEach(0..<6, id: \.self) { i in
              let p = phase + Double(i) * 1.7
              Image(systemName: "sparkle").font(.system(size: CGFloat(5 + i % 3 * 2)))
                .foregroundStyle(.white).opacity(0.5 + 0.4 * sin(p))
                .offset(x: cos(p * 0.6) * 116, y: sin(p) * 56)
            }
          }
        }.allowsHitTesting(false)
      }
      .overlay {
        if !reduce {
          TranslationGlint(color: accent)
            .id(session.result?.text)
            .clipShape(shape).allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .offset(y: appeared || reduce ? 0 : output ? 10 : 5)
      .opacity(appeared || reduce ? 1 : 0)
  }
}

private struct TranslationGlint: View {
  let color: Color
  @State private var swept = false
  var body: some View {
    GeometryReader { frame in
      ZStack {
        LinearGradient(colors: [.clear, color.opacity(0.12), .white.opacity(0.13), .clear],
                       startPoint: .leading, endPoint: .trailing)
          .frame(width: 100, height: frame.size.height * 1.6).rotationEffect(.degrees(23))
        ForEach(0..<7, id: \.self) { i in
          Image(systemName: "sparkle").font(.system(size: CGFloat(5 + i % 3 * 3)))
            .foregroundStyle(.white.opacity(0.75)).shadow(color: color, radius: 4)
            .rotationEffect(.degrees(swept ? 125 : 0))
            .offset(x: CGFloat(i * 23 % 83) - 41, y: CGFloat(i * 47 % 137) - 68)
        }
      }
      .position(x: swept ? frame.size.width + 115 : -115, y: frame.size.height / 2)
    }.onAppear { withAnimation(.easeInOut(duration: 0.95)) { swept = true } }
  }
}
