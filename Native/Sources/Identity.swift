import Foundation

enum Identity {
  static let vietnameseProvinceCodes = [
    "001", "002", "004", "006", "008", "010", "011", "012", "014", "015", "017", "019", "020",
    "022", "024", "025", "026", "027", "030", "031", "033", "034", "035", "036", "037", "038",
    "040", "042", "044", "045", "046", "048", "049", "051", "052", "054", "056", "058", "060",
    "062", "064", "066", "067", "068", "070", "072", "074", "075", "077", "079", "080", "082",
    "083", "084", "086", "087", "089", "091", "092", "093", "094", "095", "096",
  ]
  static let chineseProvinceCodes = [
    "11", "12", "13", "14", "15", "21", "22", "23", "31", "32", "33", "34", "35", "36", "37", "41",
    "42", "43", "44", "45", "46", "50", "51", "52", "53", "54", "61", "62", "63", "64", "65", "71",
    "81", "82",
  ]
  static let chineseIdentityWeights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
  static let chineseIdentityChecks = ["1", "0", "X", "9", "8", "7", "6", "5", "4", "3", "2"]
  static let verhoeffProducts = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 2, 3, 4, 0, 6, 7, 8, 9, 5], [2, 3, 4, 0, 1, 7, 8, 9, 5, 6],
    [3, 4, 0, 1, 2, 8, 9, 5, 6, 7], [4, 0, 1, 2, 3, 9, 5, 6, 7, 8], [5, 9, 8, 7, 6, 0, 4, 3, 2, 1],
    [6, 5, 9, 8, 7, 1, 0, 4, 3, 2], [7, 6, 5, 9, 8, 2, 1, 0, 4, 3], [8, 7, 6, 5, 9, 3, 2, 1, 0, 4],
    [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
  ]
  static let verhoeffPermutations = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 5, 7, 6, 2, 8, 3, 0, 9, 4], [5, 8, 0, 3, 7, 9, 6, 1, 4, 2],
    [8, 9, 1, 6, 0, 4, 3, 5, 2, 7], [9, 4, 5, 3, 1, 2, 6, 8, 7, 0], [4, 2, 8, 6, 5, 7, 3, 9, 0, 1],
    [2, 7, 9, 3, 8, 0, 6, 4, 1, 5], [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
  ]
  static let label = try! NSRegularExpression(
    pattern:
      #"(?:cmnd|cccd|căn\s*cước(?:\s*công\s*dân)?|chứng\s*minh(?:\s*nhân\s*dân)?|số\s*định\s*danh(?:\s*cá\s*nhân)?|mã\s*định\s*danh|identity\s*(?:card|number|id)|national\s*id|citizen\s*id|social\s*security\s*(?:number|no\.?|id)|ssn|passport|hộ\s*chiếu|aadhaar|nric|fin|resident\s*registration\s*(?:number|no\.?|id)|dni|nie|身份证|身分證|公民身份号码|护照|護照|マイナンバー|個人番号|パスポート|주민등록번호|주민등록증|여권|personalausweis(?:nummer)?|reisepass|carte\s+(?:nationale\s+)?d['’]identité|passeport|documento\s+nacional\s+de\s+identidad|pasaporte|carta\s+d['’]identità|passaporto|documento\s+de\s+identidade|passaporte)\s*(?:(?:number|no\.?|nr\.?|nº|số|号码|號碼|番号|번호)\s*)?[:#-]?\s*([a-z0-9]{6,20}|[a-z0-9]{1,5}(?:[ -][a-z0-9]{1,6}){1,4})(?![a-z0-9])"#,
    options: .caseInsensitive)
  static func date(_ digits: String, century: Int = 0) -> Bool {
    guard let y = Int(digits.dropLast(4)), let m = Int(digits.suffix(4).prefix(2)),
      let d = Int(digits.suffix(2))
    else { return false }
    let calendar = Calendar(identifier: .gregorian)
    let year = y + century
    return year >= 1800 && year <= calendar.component(.year, from: Date())
      && DateComponents(year: year, month: m, day: d).isValidDate(in: calendar)
  }
  static func contains(_ input: String) -> Bool {
    let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
    for match in label.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
      let candidate = (s as NSString).substring(with: match.range(at: 1)).filter {
        $0 != " " && $0 != "-"
      }
      if (6...20).contains(candidate.count), candidate.contains(where: { $0.isNumber }) {
        return true
      }
    }
    let lines = s.components(separatedBy: .newlines).filter { !$0.isEmpty }.map {
      $0.trimmingCharacters(in: .whitespaces).uppercased()
    }
    if lines.count == 2, lines[0].wholeMatch(of: #/P[A-Z<][A-Z]{3}[A-Z<]{39}/#) != nil,
      lines[1].wholeMatch(of: #/[A-Z0-9<]{44}/#) != nil
    {
      return true
    }
    guard s.utf8.count <= 48, s.wholeMatch(of: #/[a-zA-Z0-9 -]+/#) != nil else { return false }
    let value = s.filter { $0 != " " && $0 != "-" }.uppercased()
    let numbers = value.compactMap(\.wholeNumberValue)
    func weighted(_ weights: [Int]) -> Int { zip(numbers, weights).reduce(0) { $0 + $1.0 * $1.1 } }
    if value.wholeMatch(of: #/[0-9]{12}/#) != nil {
      if vietnameseProvinceCodes.contains(String(value.prefix(3))) { return true }
      if numbers[0] >= 2 {
        var check = 0
        for (i, digit) in numbers.reversed().enumerated() {
          check = verhoeffProducts[check][verhoeffPermutations[i % 8][digit]]
        }
        if check == 0 { return true }
      }
      let remainder = weighted([6, 5, 4, 3, 2, 7, 6, 5, 4, 3, 2]) % 11
      return numbers[11] == (remainder <= 1 ? 0 : 11 - remainder)
    }
    if value.wholeMatch(of: #/[0-9]{17}[0-9X]/#) != nil {
      return chineseProvinceCodes.contains(String(value.prefix(2)))
        && value.dropFirst(14).prefix(3) != "000" && date(String(value.dropFirst(6).prefix(8)))
        && String(value.suffix(1)) == chineseIdentityChecks[weighted(chineseIdentityWeights) % 11]
    }
    if value.wholeMatch(of: #/[0-9]{13}/#) != nil,
      numbers[12] == (11 - weighted(Array((2...13).reversed())) % 11) % 10
    {
      return true
    }
    if value.wholeMatch(of: #/[STFGM][0-9]{7}[A-Z]/#) != nil {
      let prefix = value.first!
      let offset = "TG".contains(prefix) ? 4 : prefix == "M" ? 3 : 0
      let table = Array("ST".contains(prefix) ? "JZIHGFEDCBA" : "XWUTRQPNMLK")
      return value.last == table[(weighted([2, 7, 6, 5, 4, 3, 2]) + offset) % 11]
    }
    if value.wholeMatch(of: #/[A-Z][12][0-9]{8}/#) != nil,
      let index = Array("ABCDEFGHJKLMNPQRSTUVXYWZIO").firstIndex(of: value.first!)
    {
      let code = index + 10
      return (code / 10 + code % 10 * 9 + weighted([8, 7, 6, 5, 4, 3, 2, 1, 1])) % 10 == 0
    }
    if value.wholeMatch(of: #/[0-9XYZ][0-9]{7}[A-Z]/#) != nil {
      let prefix = Array("XYZ").firstIndex(of: value.first!) ?? 0
      let number = numbers.reduce(prefix) { $0 * 10 + $1 }
      return value.last == Array("TRWAGMYFPDXBNJZSQVHLCKE")[number % 23]
    }
    if s.wholeMatch(of: #/[0-9]{3}-[0-9]{2}-[0-9]{4}/#) != nil, let area = Int(s.prefix(3)) {
      return area != 0 && area != 666 && area < 900 && s.dropFirst(4).prefix(2) != "00"
        && s.suffix(4) != "0000"
    }
    if s.wholeMatch(of: #/[0-9]{6}-[1-8][0-9]{6}/#) != nil {
      return date(String(s.prefix(6)), century: [1, 2, 5, 6].contains(numbers[6]) ? 1900 : 2000)
    }
    return false
  }
}
