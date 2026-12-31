import CryptoKit
import Foundation

enum Transform: String, CaseIterable {
  case titleCase, md5Hash, calculate, uppercase, lowercase, prettyJSON, minifyJSON, encodeBase64,
    decodeBase64, encodeURL,
    decodeURL, cleanLink, sortLines, uniqueLines, unixTime
  case cleanSpaces, cleanSheet, cellsToList, removeBlankLines, singleLine, commaList,
    splitList, restoreList, stripBullets
  static let menuGroups: [[Self]] = [
    [.cleanSpaces, .cleanSheet, .cellsToList, .removeBlankLines],
    [.singleLine, .commaList, .splitList, .restoreList, .stripBullets],
    [.prettyJSON, .minifyJSON],
    [.encodeBase64, .decodeBase64, .encodeURL, .decodeURL],
    [.uppercase, .lowercase, .titleCase],
    [.unixTime, .md5Hash, .sortLines, .uniqueLines],
  ]

  func apply(_ text: String) -> String? {
    let data = Data(text.utf8)
    switch self {
    case .cleanSpaces, .cleanSheet, .cellsToList, .removeBlankLines, .singleLine,
         .commaList, .splitList, .restoreList, .stripBullets:
      return formatText(text)
    case .calculate: return Calculator.evaluate(text)
    case .titleCase:
      return text.replacing(#/\p{L}[\p{L}\p{M}\p{N}]*/#) { match in
        match.output.prefix(1).uppercased() + match.output.dropFirst().lowercased()
      }
    case .md5Hash: return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    case .uppercase: return text.uppercased()
    case .lowercase: return text.lowercased()
    case .prettyJSON, .minifyJSON:
      return OrderedJSON.format(data, pretty: self == .prettyJSON)
    case .encodeBase64: return data.base64EncodedString()
    case .decodeBase64:
      guard
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
          .removingPercentEncoding
      else { return nil }
      return Self.decode(normalized).flatMap {
        String(data: $0, encoding: .utf8)
      }
    case .encodeURL:
      return text.addingPercentEncoding(
        withAllowedCharacters: CharacterSet(
          charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"))
    case .decodeURL: return text.removingPercentEncoding
    case .cleanLink:
      return Self.cleanedLink(text)
    case .sortLines:
      return Self.lines(text).map { (line: $0, key: Array($0.lowercased().utf16)) }
        .sorted { $0.key.lexicographicallyPrecedes($1.key) }
        .map(\.line).joined(separator: "\n")
    case .uniqueLines:
      var seen = Set<Data>()
      return Self.lines(text).filter { seen.insert(Data($0.utf8)).inserted }.joined(separator: "\n")
    case .unixTime:
      return ClipboardTimestamp.format(text)
    }
  }
  private func formatText(_ input: String) -> String? {
    let text = input.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .replacingOccurrences(of: "\u{200B}", with: "")
      .replacingOccurrences(of: "\u{FEFF}", with: "")
    func tidy(_ value: String) -> String {
      value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    let lines = text.components(separatedBy: "\n")
    switch self {
    case .cleanSpaces:
      return lines.map(tidy).joined(separator: "\n")
    case .removeBlankLines:
      return lines.filter { !$0.allSatisfy(\.isWhitespace) }.joined(separator: "\n")
    case .singleLine:
      return tidy(text)
    case .commaList, .cellsToList, .cleanSheet:
      // Keep empty columns in TSV. Quoted cells may contain tabs, line breaks and escaped quotes.
      var rows = [[String]](), row = [String](), cell = ""
      let spreadsheet = text.contains("\t")
      var quoted = false
      func finishCell() {
        row.append(tidy(cell))
        cell = ""
      }
      func finishRow() {
        finishCell()
        if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
        row = []
      }
      var i = text.startIndex
      while i < text.endIndex {
        let ch = text[i]
        text.formIndex(after: &i)
        if ch == "\"", quoted {
          if i < text.endIndex, text[i] == "\"" {
            cell.append(ch)
            text.formIndex(after: &i)
          } else { quoted = false }
        } else if ch == "\"", cell.isEmpty, spreadsheet {
          quoted = true
        } else if !quoted && ch == "\t" { finishCell() }
        else if !quoted && ch == "\n" { finishRow() }
        else { cell.append(ch) }
      }
      guard !quoted else { return nil }
      finishRow()
      if self == .cleanSheet {
        return rows.map { row in
          row.map { value in
            value.contains("\"") ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : value
          }.joined(separator: "\t")
        }.joined(separator: "\n")
      }
      return rows.joined().filter { !$0.isEmpty }.joined(separator: self == .commaList ? ", " : "\n")
    case .splitList:
      return text.components(separatedBy: CharacterSet(charactersIn: ",;|\t\n，；"))
        .map(tidy).filter { !$0.isEmpty }.joined(separator: "\n")
    case .restoreList:
      return lines.map { line in
        tidy(line).replacingOccurrences(
          of: #" +(?=[•●▪◦‣]|(?:[-*–]|\d{1,3}[.)]) +)"#, with: "\n", options: .regularExpression)
      }.joined(separator: "\n")
    case .stripBullets:
      return lines.map { line in
        line.replacingOccurrences(of: #"^\h*(?:[•●▪◦‣]\h*|(?:[-*–]|\d{1,3}[.)])\h+)"#,
                                  with: "", options: .regularExpression)
      }.joined(separator: "\n")
    default: return nil
    }
  }

  private static let trackingParameters: Set<String> = [
    "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id",
    "utm_name", "gclid", "dclid", "fbclid", "msclkid", "mc_cid", "mc_eid", "igshid", "ref",
    "ref_src", "spm", "si", "_hsenc", "_hsmi", "vero_conv", "vero_id", "wickedid", "yclid",
    "twclid",
  ]

  private static let unreservedURLCharacters = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

  private static func cleanedLink(_ text: String) -> String? {
    guard var url = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
      let host = url.percentEncodedHost, !host.isEmpty
    else { return nil }

    url.scheme = scheme
    url.percentEncodedHost = canonicalEscapes(host.lowercased())
    if (scheme == "http" && url.port == 80) || (scheme == "https" && url.port == 443) {
      url.port = nil
    }

    var fields: [[String]] = []
    var positions: [Data: Int] = [:]
    for field in (url.percentEncodedQuery ?? "").split(separator: "&") {
      let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      guard let key = decodeQueryPart(pair[0]) else { return nil }
      let part = pair.count == 2 ? pair[1] : ""
      guard let value = decodeQueryPart(part) else { return nil }
      if trackingParameters.contains(key.lowercased()) { continue }
      guard let encodedKey = encodeQueryPart(key), let encodedValue = encodeQueryPart(value)
      else { return nil }
      let parameter = value.isEmpty ? encodedKey : encodedKey + "=" + encodedValue
      let identity = Data(key.utf8)
      if let position = positions[identity] {
        fields[position].append(parameter)
      } else {
        positions[identity] = fields.count
        fields.append([parameter])
      }
    }
    if let fragment = url.percentEncodedFragment {
      url.percentEncodedFragment = canonicalEscapes(fragment)
    }
    url.percentEncodedQuery = fields.isEmpty ? nil : fields.flatMap { $0 }.joined(separator: "&")
    url.percentEncodedPath = normalizedPath(url.percentEncodedPath)
    return url.string
  }

  private static func normalizedPath(_ path: String) -> String {
    guard !path.isEmpty else { return path }
    let segments = canonicalEscapes(path).split(separator: "/", omittingEmptySubsequences: false)
    var kept: [Substring] = []
    for segment in segments.dropFirst() {
      switch segment {
      case ".": continue
      case "..": _ = kept.popLast()
      default: kept.append(segment)
      }
    }
    if segments.last == "." || segments.last == ".." { kept.append("") }
    return "/" + kept.joined(separator: "/")
  }

  private static func decodeQueryPart(_ part: Substring) -> String? {
    part.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
  }

  private static func encodeQueryPart(_ part: String) -> String? {
    part.addingPercentEncoding(withAllowedCharacters: unreservedURLCharacters)?
      .replacingOccurrences(of: "%20", with: "+")
  }

  private static func canonicalEscapes(_ part: String) -> String {
    part.replacing(#/%[0-9A-Fa-f]{2}/#) { match in
      let escape = String(match.output)
      if let decoded = escape.removingPercentEncoding, let scalar = decoded.unicodeScalars.first,
        unreservedURLCharacters.contains(scalar)
      {
        return decoded
      }
      return escape.uppercased()
    }
  }

  private static func lines(_ text: String) -> [String] {
    text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }

  static func decode(_ value: String) -> Data? {
    let base = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(
      of: "_", with: "/")
    let remainder = base.utf8.count % 4
    if base.contains("=") && remainder != 0 { return nil }
    return Data(base64Encoded: base + String(repeating: "=", count: (4 - remainder) % 4))
  }
  static func jwt(_ value: String) -> Bool {
    let parts = value.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3, !parts.contains(where: { $0.isEmpty }),
      let first = decode(String(parts[0])), let second = decode(String(parts[1])),
      let header = try? JSONSerialization.jsonObject(with: first) as? [String: Any],
      (try? JSONSerialization.jsonObject(with: second)) is [String: Any]
    else { return false }
    return header["alg"] != nil || header["typ"] as? String == "JWT"
  }
}

// Keep object members in source order and use Foundation to decode and escape JSON strings.
private struct OrderedJSON {
  private let bytes: [UInt8]
  private let pretty: Bool
  private var index = 0

  static func format(_ data: Data, pretty: Bool) -> String? {
    var parser = Self(bytes: Array(data), pretty: pretty)
    guard let output = parser.value(depth: 0), parser.next == nil else { return nil }
    return output
  }

  private var next: UInt8? {
    mutating get {
      while index < bytes.count, [9, 10, 13, 32].contains(bytes[index]) { index += 1 }
      return index < bytes.count ? bytes[index] : nil
    }
  }

  private mutating func take(_ byte: UInt8) -> Bool {
    guard next == byte else { return false }
    index += 1
    return true
  }

  private mutating func value(depth: Int) -> String? {
    guard depth < 512, let byte = next else { return nil }
    switch byte {
    case 123: return object(depth: depth)
    case 91: return array(depth: depth)
    case 34: return string().flatMap(Self.quote)
    default:
      let start = index
      while index < bytes.count, ![9, 10, 13, 32, 44, 93, 125].contains(bytes[index]) {
        index += 1
      }
      let token = String(decoding: bytes[start..<index], as: UTF8.self)
      if ["true", "false", "null"].contains(token) { return token }
      return Self.number(token)
    }
  }

  private mutating func object(depth: Int) -> String? {
    index += 1
    if take(125) { return "{}" }
    var members: [String] = []
    var positions: [Data: Int] = [:]
    repeat {
      guard let key = string(), take(58),
        let quoted = Self.quote(key), let content = value(depth: depth + 1)
      else { return nil }
      let member = quoted + (pretty ? ": " : ":") + content
      let identity = Data(key.utf8)
      if let position = positions[identity] {
        members[position] = member
      } else {
        positions[identity] = members.count
        members.append(member)
      }
    } while take(44)
    guard take(125) else { return nil }
    return container(members, open: "{", close: "}", depth: depth)
  }

  private mutating func array(depth: Int) -> String? {
    index += 1
    if take(93) { return "[]" }
    var elements: [String] = []
    repeat {
      guard let element = value(depth: depth + 1) else { return nil }
      elements.append(element)
    } while take(44)
    guard take(93) else { return nil }
    return container(elements, open: "[", close: "]", depth: depth)
  }

  private mutating func string() -> String? {
    guard take(34) else { return nil }
    let start = index - 1
    while index < bytes.count {
      let byte = bytes[index]
      index += 1
      if byte == 92 {
        index += 1
      } else if byte == 34 {
        return
          (try? JSONSerialization.jsonObject(
            with: Data(bytes[start..<index]), options: .fragmentsAllowed)) as? String
      }
    }
    return nil
  }

  private static func quote(_ value: String) -> String? {
    guard
      let data = try? JSONSerialization.data(
        withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
    else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  private static func number(_ token: String) -> String? {
    guard token.wholeMatch(of: #/-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?/#) != nil
    else { return nil }
    if !token.contains("."), !token.contains("e"), !token.contains("E"),
      let integer = Int64(token)
    {
      return String(integer)
    }
    guard let value = Double(token), value.isFinite else { return nil }
    let spelling = String(value)
    let parts = spelling.split(separator: "e")
    guard parts.count == 2, let exponent = Int(parts[1]) else { return spelling }
    let mantissa = parts[0]
    if exponent < -6 || exponent >= 21 {
      return "\(mantissa)e\(exponent >= 0 ? "+" : "")\(exponent)"
    }
    let sign = mantissa.first == "-" ? "-" : ""
    let digits = Array(mantissa.filter { $0 != "." && $0 != "-" })
    let point = 1 + exponent
    if point <= 0 {
      return sign + "0." + String(repeating: "0", count: -point) + String(digits)
    }
    if point >= digits.count {
      return sign + String(digits) + String(repeating: "0", count: point - digits.count) + ".0"
    }
    return sign + String(digits.prefix(point)) + "." + String(digits.dropFirst(point))
  }

  private func container(_ values: [String], open: String, close: String, depth: Int) -> String {
    guard pretty else { return open + values.joined(separator: ",") + close }
    let indent = String(repeating: "  ", count: depth)
    let line = "\n" + indent + "  "
    return open + line + values.joined(separator: "," + line) + "\n" + indent + close
  }
}

private enum ClipboardTimestamp {
  private static let limit: Int64 = 8_640_000_000_000_000
  private static let daysInGregorianCycle: Int64 = 146_097
  private static let secondsPerCycle = daysInGregorianCycle * 86_400
  private static let startOfReferenceCycle: Int64 = 946_684_800  // 2000-01-01 UTC

  static func format(_ text: String) -> String? {
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let localZone = TimeZone.current
    let seconds: Int64
    let microseconds: Int
    if let integer = integer(input), integer.magnitude >= 100_000_000 {
      let milliseconds = integer.magnitude >= 100_000_000_000 ? integer : integer * 1000
      guard milliseconds.magnitude <= limit else { return nil }
      seconds = floorDivide(milliseconds, by: 1000)
      microseconds = Int(milliseconds - seconds * 1000) * 1000
    } else {
      guard let parsed = parseDate(input, localZone: localZone) else { return nil }
      (seconds, microseconds) = parsed
      guard (seconds * 1000).magnitude <= limit,
        seconds != limit / 1000 || microseconds == 0
      else { return nil }
    }

    let date = Date(timeIntervalSince1970: Double(seconds))
    let localSeconds = seconds + Int64(localZone.secondsFromGMT(for: date))
    let local = isoString(localSeconds, microseconds: microseconds)
    let utc = isoString(seconds, microseconds: microseconds)
    return "Local: \(local)\nUTC: \(utc)Z"
  }

  private static func integer(_ input: String) -> Int64? {
    if let decimal = Int64(input) { return decimal }
    let negative = input.first == "-"
    let digits = (negative || input.first == "+") ? input.dropFirst() : input[...]
    guard digits.lowercased().hasPrefix("0x"),
      let bits = UInt64(digits.dropFirst(2), radix: 16)
    else { return nil }
    let value = Int64(bitPattern: bits)
    return negative ? 0 &- value : value
  }

  private static func parseDate(_ input: String, localZone: TimeZone) -> (Int64, Int)? {
    let datePattern =
      #/([+-]?[0-9]{4,6})-?([0-9]{2})-?([0-9]{2})(?:[ T]([0-9]{2})(?::?([0-9]{2})(?::?([0-9]{2})(?:[.,]([0-9]+))?)?)?( ?[zZ]| ?([-+])([0-9]{2})(?::?([0-9]{2}))?)?)?/#
    guard let match = input.wholeMatch(of: datePattern) else { return nil }
    let fields = match.output
    let year = Int(fields.1)!
    let cycles = floorDivide(Int64(year) - 2000, by: 400)
    let hour = fields.4.flatMap { Int($0) } ?? 0
    let minute = fields.5.flatMap { Int($0) } ?? 0
    let second = fields.6.flatMap { Int($0) } ?? 0
    let fraction = fields.7?.prefix(6) ?? ""
    let microseconds = Int(fraction.padding(toLength: 6, withPad: "0", startingAt: 0)) ?? 0

    var calendar = Calendar(identifier: .gregorian)
    let isLocal = fields.8 == nil
    let useLocalCalendar = isLocal && year >= 1600 && year <= 9999
    calendar.timeZone = useLocalCalendar ? localZone : .gmt
    let calendarYear = useLocalCalendar ? year : year - Int(cycles * 400)
    guard
      let date = calendar.date(
        from: DateComponents(
          year: calendarYear, month: Int(fields.2), day: Int(fields.3),
          hour: hour, minute: minute, second: second
        ))
    else { return nil }
    var seconds = Int64(date.timeIntervalSince1970.rounded())
    if !useLocalCalendar { seconds += cycles * secondsPerCycle }
    if let sign = fields.9 {
      let offsetHour = fields.10.flatMap { Int($0) } ?? 0
      let offsetMinute = fields.11.flatMap { Int($0) } ?? 0
      let offset = Int64(offsetHour * 3600 + offsetMinute * 60)
      seconds += sign == "-" ? offset : -offset
    } else if isLocal && !useLocalCalendar {
      seconds -= Int64(localZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(seconds))))
    }
    return (seconds, microseconds)
  }

  private static func isoString(_ seconds: Int64, microseconds: Int) -> String {
    let cycles = floorDivide(seconds - startOfReferenceCycle, by: secondsPerCycle)
    let date = Date(timeIntervalSince1970: Double(seconds - cycles * secondsPerCycle))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    let year = (parts.year ?? 2000) + Int(cycles * 400)
    let sign = year < 0 ? "-" : year > 9999 ? "+" : ""
    let yearText = String(format: abs(year) > 9999 ? "%06d" : "%04d", abs(year))
    let rest = String(
      format: "-%02d-%02dT%02d:%02d:%02d.%03d",
      parts.month ?? 1, parts.day ?? 1, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0,
      microseconds / 1000)
    let precision = microseconds % 1000 == 0 ? "" : String(format: "%03d", microseconds % 1000)
    return sign + yearText + rest + precision
  }

  private static func floorDivide(_ value: Int64, by divisor: Int64) -> Int64 {
    let quotient = value / divisor
    return value % divisor < 0 ? quotient - 1 : quotient
  }
}
