import Foundation
import ImageIO
import Vision
import UniformTypeIdentifiers
import CoreText

/// Exists only during one scan. Labels are stable across every clip and OCR row.
struct PastePrivacy {
  private static let rules: [(String, NSRegularExpression)] = [
    ("SECRET", #"(?i)\b(?:password|passwd|secret|api[_ -]?key|(?:access[_ -]?|auth[_ -]?)?token|authorization)\b["']?\s*[:=]\s*["']([^"'\r\n]+)["']"#),
    ("SECRET", #"(?i)\b(?:bearer|api[_ -]?key|access[_ -]?token|auth[_ -]?token|token(?![ \t]+count\b)|password|passwd|secret|authorization)\b["']?(?:[ \t]*[:=][ \t]*|[ \t]+)["']?(?:(?:bearer|basic)[ \t]+)?([^\s"';,&}]+)"#),
    ("SECRET", #"\b(?:sk-[\w-]{10,}|gh[pousr]_[\w-]{12,}|github_pat_[\w-]{12,}|AKIA[A-Z0-9]{16}|eyJ[\w-]+\.[\w-]+\.[\w-]+)\b"#),
    ("EMAIL", #"(?i)(?<![\p{L}\d._%+'-])[\p{L}\d._%+'-]++@[\p{L}\d.-]++"#),
    ("NUMBER", #"(?<!\d)\+?\d(?:[ .()\-]{0,3}\d){8,18}(?!\d)"#),
    ("OTP", #"(?i)\botp\b["']?[ \t]*[:=][ \t]*["']?([a-z0-9_-]{4,})"#),
    ("OTP", #"(?i)\b(?:otp|mã[ \t]+(?:xác[ \t]+(?:thực|nhận)|bảo[ \t]+mật|đăng[ \t]+nhập)|(?:verification|security|login)[ -]code)\b[^\d\r\n]{0,40}(\d{4,8})(?!\d)"#),
    ("OTP", #"(?m)^[ \t]*\d{4,8}[ \t]*$"#),
    ("SECRET", #"[A-Za-z0-9_+/=-]{48,}"#)
  ].map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }

  static func containsCredential(_ text: String) -> Bool {
    let range = NSRange(text.startIndex..., in: text)
    return rules.contains { type, regex in
      (type == "SECRET" || type == "OTP") && regex.firstMatch(in: text, range: range) != nil
    }
  }

  private var aliases = [String: String]()
  private var totals = [String: Int]()
  private(set) var count = 0

  mutating func mask(_ text: String) -> String {
    let source = text as NSString
    let range = NSRange(location: 0, length: source.length)
    var hits = [(NSRange, String)]()
    for (type, regex) in Self.rules {
      regex.enumerateMatches(in: text, range: range) { result, _, _ in
        guard let result else { return }
        hits.append((result.range(at: result.numberOfRanges - 1), type))
      }
    }
    guard !hits.isEmpty else { return text }
    hits.sort { $0.0.location == $1.0.location ? $0.0.length > $1.0.length : $0.0.location < $1.0.location }
    var end = 0, output = ""
    for (match, type) in hits {
      if match.location < end {
        end = max(end, NSMaxRange(match))
        continue
      }
      output += source.substring(with: NSRange(location: end, length: match.location - end))
      let value = source.substring(with: match)
      let key = type + ":" + (type == "NUMBER" ? value.filter(\.isNumber) : value)
      if aliases[key] == nil {
        totals[type, default: 0] += 1
        aliases[key] = "[\(type)_\(totals[type]!)]"
      }
      output += aliases[key]!
      count += 1
      end = NSMaxRange(match)
    }
    return output + source.substring(from: end)
  }

  struct Row { let text: String; let bounds: CGRect }
  static func recognize(_ image: CGImage) throws -> [Row] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.automaticallyDetectsLanguage = true
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { observation in
      observation.topCandidates(1).first.map { Row(text: $0.string, bounds: observation.boundingBox) }
    }
  }

  // Both Vision and CGContext use normalized bottom-left coordinates here.
  // Rasterize one oriented frame, never forward source metadata or OCR text.
  mutating func image(_ bytes: Data, recognize: (CGImage) throws -> [Row] = Self.recognize,
                      extra: [CGRect] = []) throws -> Data {
    guard let src = CGImageSourceCreateWithData(bytes as CFData, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
          let width = props[kCGImagePropertyPixelWidth] as? Int,
          let height = props[kCGImagePropertyPixelHeight] as? Int,
          width > 0, height > 0, width <= 32_000_000 / height,
          let image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceCreateThumbnailWithTransform: true
          ] as CFDictionary),
          let ctx = CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileReadCorruptFile) }
    let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    ctx.draw(image, in: frame)
    func cover(_ box: CGRect, label: String = "") {
      let rect = box.applying(.init(scaleX: frame.width, y: frame.height))
        .insetBy(dx: -4, dy: -4).integral.intersection(frame)
      guard !rect.isEmpty else { return }
      ctx.setFillColor(gray: 0, alpha: 1)
      ctx.fill(rect)
      guard !label.isEmpty else { return }
      let size = min(rect.height * 0.6, rect.width / CGFloat(label.count))
      guard size >= 6 else { return }
      let attributes: [NSAttributedString.Key: Any] = [
        .init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, size, nil),
        .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
      ]
      ctx.textPosition = CGPoint(x: rect.minX + 2, y: rect.midY - size * 0.32)
      CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attributes)), ctx)
    }
    for row in try recognize(image) {
      let before = count
      let masked = mask(row.text)
      if count > before {
        // Never draw OCR output, even partially. Only draw a generated alias for a whole match.
        cover(row.bounds, label: aliases.values.contains(masked) ? masked : "")
      }
    }
    for box in extra { cover(box) }
    let result = NSMutableData()
    guard let flattened = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(dest, flattened, nil)
    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    return result as Data
  }

  struct Result {
    var clips = [Clip]()
    var excluded = Set<String>()
    var count = 0
  }

  static func scan(_ items: [Clip]) async throws -> Result {
    var privacy = Self(), result = Result()
    for item in items {
      try Task.checkCancellation()
      if item.kind == "file" {
        result.excluded.insert(item.id)
      } else if item.kind == "image" || item.image != nil {
        guard let data = item.image, let png = try? autoreleasepool(invoking: { try privacy.image(data) })
        else { result.excluded.insert(item.id); continue }
        result.clips.append(Clip(id: item.id, content: "Image", kind: "image", image: png))
      } else {
        result.clips.append(Clip(id: item.id, content: privacy.mask(item.content), kind: "text"))
      }
    }
    try Task.checkCancellation()
    result.count = privacy.count
    return result
  }
}
