import SwiftUI

struct ToolRequest: Identifiable {
  enum Action { case smart, template, diff, access, queue }
  let id = UUID()
  let action: Action
  var ids: [String] = []
  var preset: ClipPreset?
}

struct ClipPreset: Codable, Identifiable, Equatable {
  var id = UUID()
  var name = ""
  var body = ""
  var cleaned: Self? {
    var next = self
    next.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !next.name.isEmpty, next.name.count <= 100,
      !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return next
  }
}

struct LocalTools: Codable, Equatable {
  var searches = [ClipPreset]()
  var templates = [ClipPreset]()
  static func read(_ url: URL) throws -> Self {
    guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
    return try PropertyListDecoder().decode(Self.self, from: Data(contentsOf: url))
  }
  mutating func change(_ preset: ClipPreset, smart: Bool, remove: Bool = false) -> Bool {
    var list = smart ? searches : templates
    if remove {
      list.removeAll { $0.id == preset.id }
    } else {
      guard let value = preset.cleaned,
        !list.contains(where: {
          $0.id != value.id && $0.name.localizedCaseInsensitiveCompare(value.name) == .orderedSame
        })
      else { return false }
      if let i = list.firstIndex(where: { $0.id == value.id }) {
        list[i] = value
      } else {
        list.append(value)
      }
    }
    if smart { searches = list } else { templates = list }
    return true
  }
}

struct ClipQueue {
  private(set) var ids = [String]()
  private(set) var index = 0
  var current: String? { ids.indices.contains(index) ? ids[index] : nil }
  var progress: String { "\(min(index + 1, ids.count))/\(ids.count)" }
  mutating func append(_ input: [String]) {
    if !input.isEmpty && current == nil && input.contains(where: ids.contains) {
      self = ClipQueue()
    }
    var seen = Set(ids)
    ids += input.filter { seen.insert($0).inserted }
  }
  mutating func advance(_ id: String) {
    if current == id { index += 1 }
  }
  mutating func back() { index = max(0, index - 1) }
  mutating func move(_ source: Int, by offset: Int) {
    let destination = source + offset
    guard source >= index, destination >= index, ids.indices.contains(source),
      ids.indices.contains(destination)
    else { return }
    ids.swapAt(source, destination)
  }
  mutating func remove(_ id: String) {
    guard let position = ids.firstIndex(of: id) else { return }
    if position < index { index -= 1 }
    ids.remove(at: position)
  }
  mutating func prune(_ allowed: Set<String>) {
    index = ids.prefix(index).filter(allowed.contains).count
    ids.removeAll { !allowed.contains($0) }
  }
}

enum DynamicReply {
  static let tokens = ["{name}", "{address}", "{date}", "{clipboard}", "{image}"]
  static func render(
    _ body: String, name: String, address: String, items: [Clip], date: Date = Date()
  ) -> [Clip]? {
    let group = ClipboardSelection(items)
    let images = group.attachments.filter { $0.image != nil }
    let day = DateFormatter()
    day.locale = Locale(identifier: "en_US_POSIX")
    day.dateFormat = "yyyy-MM-dd"
    let values = [name, address, day.string(from: date), group.text ?? "", ""]
    var text = ""
    var tail = body[...]
    var includeImages = false
    // Parse the template once. Text supplied by a clip never becomes another placeholder.
    while let start = tail.firstIndex(of: "{") {
      text += tail[..<start]
      tail = tail[start...]
      guard let i = tokens.firstIndex(where: { tail.hasPrefix($0) }) else {
        text.append(tail.removeFirst())
        continue
      }
      if tokens[i] == "{image}" {
        guard !images.isEmpty, !items.contains(where: { $0.kind == "image" && $0.image == nil }) else { return nil }
        includeImages = true
      } else {
        guard !values[i].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        text += values[i]
      }
      tail = tail.dropFirst(tokens[i].count)
    }
    text += tail
    var output = [Clip]()
    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      output.append(Clip(content: text, kind: "text"))
    }
    if includeImages { output += images }
    return output.isEmpty ? nil : output
  }
}

struct ClipComparison {
  struct Line: Equatable {
    let mark: String
    let value: String
  }
  let json: Bool
  let lines: [Line]
  var changes: String {
    lines.filter { $0.mark != " " }.map { $0.mark + " " + $0.value }.joined(separator: "\n")
  }

  init?(_ lhs: String, _ rhs: String, normalize: Bool) {
    guard lhs.utf8.count + rhs.utf8.count <= 512_000 else { return nil }
    func formatted(_ text: String) -> String? {
      guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
        let data = try? JSONSerialization.data(
          withJSONObject: object,
          options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
      else { return nil }
      return String(decoding: data, as: UTF8.self)
    }
    let a: String
    let b: String
    if normalize, let left = formatted(lhs), let right = formatted(rhs) {
      a = left
      b = right
      json = true
    } else {
      a = lhs
      b = rhs
      json = false
    }
    let old = a.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    let new = b.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    guard old.count + new.count <= 4000 else { return nil }
    let diff = new.difference(from: old)
    var deleted = Set<Int>()
    var added = Set<Int>()
    for change in diff {
      switch change {
      case .remove(let i, _, _): deleted.insert(i)
      case .insert(let i, _, _): added.insert(i)
      }
    }
    var rows = [Line]()
    var i = 0
    var j = 0
    while i < old.count || j < new.count {
      if deleted.contains(i) {
        rows.append(Line(mark: "-", value: old[i]))
        i += 1
      } else if added.contains(j) {
        rows.append(Line(mark: "+", value: new[j]))
        j += 1
      } else {
        rows.append(Line(mark: " ", value: old[i]))
        i += 1
        j += 1
      }
    }
    lines = rows
  }
}
