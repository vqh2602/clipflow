import Foundation

struct Calculator {
  private var input: ArraySlice<Character>
  private enum Failure: Error { case invalid }
  static func evaluate(_ raw: String) -> String? {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard s.utf16.count <= 300, !s.utf8.contains(10),
      s.range(of: #"[+\-*/%^()]|\b(?:sqrt|abs|sin|cos|tan|log|ln)\b"#, options: .regularExpression)
        != nil
    else { return nil }
    let normalized = s.replacingOccurrences(of: "×", with: "*")
      .replacingOccurrences(of: "÷", with: "/")
    var parser = Calculator(input: ArraySlice(normalized))
    guard let value = try? parser.expression(), parser.input.isEmpty, value.isFinite else {
      return nil
    }
    if abs(value - value.rounded()) < 1e-12 {
      let rounded = value.rounded()
      if rounded >= Double(Int64.max) { return String(Int64.max) }
      if rounded <= Double(Int64.min) { return String(Int64.min) }
      return String(Int64(rounded))
    }
    return precisionString(value)
  }

  private static func precisionString(_ value: Double) -> String {
    let parts = String(format: "%.11e", value)
      .split(separator: "e")
    guard parts.count == 2, let exponent = Int(parts[1]) else { return String(value) }
    let result: String
    if exponent < -6 || exponent >= 12 {
      result = "\(parts[0])e\(exponent >= 0 ? "+" : "")\(exponent)"
    } else {
      result = String(
        format: "%.*f", 11 - exponent, value)
    }
    return result.replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
  }
  private mutating func consume(_ c: Character) -> Bool {
    while input.first?.isWhitespace == true { input.removeFirst() }
    if input.first == c {
      input.removeFirst()
      return true
    }
    return false
  }
  private mutating func expression() throws -> Double {
    var x = try term()
    while true {
      if consume("+") { x += try term() } else if consume("-") { x -= try term() } else { return x }
    }
  }
  private mutating func term() throws -> Double {
    var x = try power()
    while true {
      if consume("*") {
        x *= try power()
      } else if consume("/") {
        let divisor = try power()
        guard divisor != 0 else { throw Failure.invalid }
        x /= divisor
      } else if consume("%") {
        let divisor = try abs(power())
        guard divisor != 0 else { throw Failure.invalid }
        x = x.truncatingRemainder(dividingBy: divisor)
        if x < 0 { x += divisor }
      } else {
        return x
      }
    }
  }
  private mutating func power() throws -> Double {
    let x = try unary()
    if consume("^") { return try pow(x, power()) }
    return x
  }
  private mutating func unary() throws -> Double {
    if consume("-") { return try -unary() }
    if consume("+") { return try unary() }
    if consume("(") {
      let x = try expression()
      guard consume(")") else { throw Failure.invalid }
      return x
    }
    let name = String(input.prefix(while: { $0.isLetter }))
    input.removeFirst(name.count)
    if name == "pi" { return .pi }
    if name == "e" { return exp(1) }
    if name.isEmpty {
      let digits = String(input.prefix(while: { $0.isNumber || $0 == "." }))
      input.removeFirst(digits.count)
      guard let value = Double(digits) else { throw Failure.invalid }
      return value
    }
    guard consume("(") else { throw Failure.invalid }
    let x = try expression()
    guard consume(")") else { throw Failure.invalid }
    switch name.lowercased() {
    case "sqrt" where x >= 0: return sqrt(x)
    case "abs": return abs(x)
    case "sin": return sin(x)
    case "cos": return cos(x)
    case "tan": return tan(x)
    case "ln" where x > 0: return log(x)
    case "log" where x > 0: return log(x) / log(10)
    case "round": return round(x)
    case "floor": return floor(x)
    case "ceil": return ceil(x)
    default: throw Failure.invalid
    }
  }
}
