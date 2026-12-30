import Foundation

enum PhoneClassifier {
  private struct Region {
    let code: String
    let trunk: String
    let pattern: NSRegularExpression
    let prefix: NSRegularExpression?
    let replacement: String

    func nationalNumber(_ number: String) -> String {
      guard let prefix else {
        return !trunk.isEmpty && number.hasPrefix(trunk)
          ? String(number.dropFirst(trunk.count)) : number
      }
      let source = number as NSString
      guard
        let match = prefix.firstMatch(
          in: number, range: NSRange(location: 0, length: source.length))
      else { return number }
      let suffix = source.substring(from: NSMaxRange(match.range))
      guard !replacement.isEmpty, match.numberOfRanges > 1 else { return suffix }
      let groups = (1..<match.numberOfRanges).prefix { match.range(at: $0).location != NSNotFound }
      guard !groups.isEmpty else { return suffix }
      var transformed = replacement
      for index in groups.reversed() {
        if let range = transformed.range(of: "$" + String(index)) {
          transformed.replaceSubrange(range, with: source.substring(with: match.range(at: index)))
        }
      }
      return transformed + suffix
    }

    func matches(_ number: String) -> Bool {
      pattern.firstMatch(
        in: number, range: NSRange(number.startIndex..., in: number)) != nil
    }
  }

  // Numbering plans from the same phone_numbers_parser 9.0.28 tables as Flutter.
  private static let regions: [String: Region] = {
    guard let file = Bundle.main.url(forResource: "PhoneMetadata", withExtension: "json"),
      let data = try? Data(contentsOf: file),
      let table = try? JSONDecoder().decode([String: [String]].self, from: data)
    else { return [:] }
    return table.compactMapValues { fields in
      guard fields.count == 5,
        let regex = try? NSRegularExpression(pattern: "\\A(?:" + fields[2] + ")\\z")
      else { return nil }
      let prefix =
        fields[3].isEmpty
        ? nil
        : try? NSRegularExpression(pattern: "\\A(?:" + fields[3] + ")")
      return Region(
        code: fields[0], trunk: fields[1], pattern: regex,
        prefix: prefix, replacement: fields[4])
    }
  }()
  private static let international = Dictionary(grouping: regions.values, by: \.code)
  private static let common = """
    VN US CA GB FR DE ES IT AU NZ JP KR CN IN SG HK TH ID MY PH BR MX AR ZA RU AE SA
    """.split(separator: " ").compactMap { regions[String($0)] }
  private static let extensionPattern =
    #"(?i)(?:\s*(?:ext(?:ension)?\.?|x|#|máy\s*lẻ|nhánh|分機|内線|내선)\s*[:.=]?\s*|;ext=)\d{1,6}\s*$"#
  private static let dialCharacters = CharacterSet(charactersIn: "0123456789 +()./-\t")
  private static let nationalPrefix =
    #"^(?:0(?:2[0-9]{8,9}|[35789][0-9]{8})|[2-9][0-9]{2}[2-9][0-9]{6}|1[3-9][0-9]{9}|[6-9][0-9]{9}|[3689][0-9]{7}|[6789][0-9]{8}|0[0-9]{9,10})$"#

  static func matches(_ value: String) -> Bool {
    guard value.utf8.count <= 160, !value.contains(where: \.isNewline) else { return false }
    let compact = value.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? value
    var input = String(
      compact.map { character in
        if let digit = character.wholeNumberValue, (0...9).contains(digit),
          character.unicodeScalars.count == 1,
          character.unicodeScalars.first?.properties.numericType == .decimal
        {
          return Character(String(digit))
        }
        return character.isWhitespace ? " " : character
      }
    ).trimmingCharacters(in: .whitespaces)
    let explicit = input.lowercased().hasPrefix("tel:")
    if explicit { input = input.dropFirst(4).trimmingCharacters(in: .whitespaces) }
    input = input.replacingOccurrences(of: extensionPattern, with: "", options: .regularExpression)
    let plus = input.hasPrefix("+")
    let number = plus ? String(input.dropFirst()) : input
    guard !number.contains("+"), number.unicodeScalars.allSatisfy(dialCharacters.contains),
      number.first?.isASCII == true, number.first?.isNumber == true || number.hasPrefix("("),
      number.range(
        of:
          #"^(?:[0-9]{4}[-/.][0-9]{1,2}[-/.][0-9]{1,2}|[0-9]{1,2}[-/.][0-9]{1,2}[-/.][0-9]{2,4})$"#,
        options: .regularExpression) == nil
    else { return false }
    var open = false
    for char in number {
      if char == "(" {
        guard !open else { return false }
        open = true
      }
      if char == ")" {
        guard open else { return false }
        open = false
      }
    }
    let digits = number.filter(\.isNumber)
    guard !open, (7...15).contains(digits.count) else { return false }
    if plus || digits.hasPrefix("00") {
      let dial = plus ? digits : String(digits.dropFirst(2))
      for length in 1...min(3, dial.count) {
        let code = String(dial.prefix(length))
        guard let plans = international[code] else { continue }
        return plans.contains { $0.matches(String(dial.dropFirst(length))) }
      }
      return false
    }
    guard
      explicit || digits != number
        || digits.range(of: nationalPrefix, options: .regularExpression) != nil
    else { return false }
    return common.contains { plan in
      plan.matches(digits)
        || plan.matches(plan.nationalNumber(digits))
    }
  }
}
