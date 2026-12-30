import Foundation

enum CodeLanguage {
  private static let rules: [(String, [NSRegularExpression])] = [
    (
      "Dart",
      [
        #"\bimport\s+['"](?:dart:|package:)"#,
        #"\b(?:StatelessWidget|StatefulWidget|BuildContext)\b"#,
      ]
    ),
    (
      "TypeScript",
      [#"\b(?:interface|type)\s+\w+\s*[={]"#, #":\s*(?:string|number|boolean)\s*[;,)\]]"#]
    ),
    ("JavaScript", [#"\b(?:const|let|var)\s+\w+\s*="#, #"\b(?:function|console\.log|require\()"#]),
    (
      "Swift",
      [
        #"\b(?:import\s+(?:SwiftUI|AppKit|Foundation)|struct\s+\w+\s*:\s*View|func\s+\w+\s*\()"#,
        #"\b(?:let|var)\s+\w+\s*:\s*[A-Z]\w*"#,
      ]
    ),
    ("Python", [#"(?m)^\s*(?:def|class|from|import)\s+"#, #"(?m):\s*(?:#.*)?$"#]),
    ("Kotlin", [#"\bfun\s+\w+\s*\("#, #"\b(?:val|var)\s+\w+\s*[:=]"#]),
    ("Java", [#"\bpublic\s+(?:static\s+)?(?:class|void)\b"#, #"\bSystem\.out\.print"#]),
    ("C/C++", [#"(?m)^\s*#include\s*[<"]"#, #"\b(?:std::|printf\s*\(|int\s+main\s*\()"#]),
    ("SQL", [#"(?i)^\s*(?:SELECT|INSERT|UPDATE|DELETE|CREATE|ALTER)\b"#]),
    (
      "Shell",
      [#"(?m)^\s*#!\s*/(?:usr/)?bin/(?:ba|z|fi)?sh"#, #"(?m)^\s*(?:curl|grep|sed|awk|export)\s+"#]
    ),
    ("HTML", [#"(?i)<!doctype\s+html|<(?:html|body|div|script)\b"#]),
    ("CSS", [#"(?m)^\s*[.#]?[\w-]+\s*\{[^}]*[\w-]+\s*:"#]),
  ].map { ($0.0, $0.1.map { try! NSRegularExpression(pattern: $0) }) }
  static func detect(_ text: String) -> String? {
    let sample = String(text.prefix(16000))
    let range = NSRange(location: 0, length: sample.utf16.count)
    var best: String?
    var score = 0
    for (name, rules) in rules {
      let count = rules.filter { $0.firstMatch(in: sample, range: range) != nil }.count
      if count > score {
        best = name
        score = count
      }
    }
    return best
  }
  static func looksLikeCode(_ text: String) -> Bool {
    if detect(text) != nil { return true }
    let patterns = [
      #"\b(class|const|final|void|function|import|return|async|await)\b"#,
      #"=>|==|!=|\{[^}]*\}|;\s*(?:\n|$)"#, #"(?m)^\s*(?:curl|git|npm|flutter|dart)\s"#,
    ]
    let count = patterns.filter { text.range(of: $0, options: .regularExpression) != nil }.count
    return count >= 2 || (count > 0 && text.contains("\n"))
  }
}
extension Clip {
  var typeLabel: String {
    if linkURL?.isImageLink == true { return AppLanguage.text("image_link") }
    if kind == "code", let language = CodeLanguage.detect(content) { return language }
    return AppLanguage.text(kind)
  }
}
