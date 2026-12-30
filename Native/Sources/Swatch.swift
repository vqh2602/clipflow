import SwiftUI

struct Swatch {
  let r: Double, g: Double, b: Double, a: Double
  init(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) {
    func byte(_ x: Double) -> Double { min(255, max(0, (x * 255).rounded())) }
    r = byte(red)
    g = byte(green)
    b = byte(blue)
    a = byte(alpha)
  }
  var color: Color { Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a / 255) }
  static func parse(_ raw: String) -> Swatch? {
    guard raw.utf8.count <= 128 else { return nil }
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if s.wholeMatch(of: #/\#?[0-9a-f]{3,8}/#) != nil {
      if s.hasPrefix("#") { s.removeFirst() }
      if [3, 4].contains(s.count) { s = s.map { String(repeating: $0, count: 2) }.joined() }
      if s.count == 6 { s += "ff" }
      guard s.count == 8, let hex = UInt32(s, radix: 16) else { return nil }
      func channel(_ shift: Int) -> Double { Double((hex >> shift) & 255) / 255 }
      return Swatch(channel(24), channel(16), channel(8), channel(0))
    }
    var mode =
      s.contains("l*")
      ? "lab" : s.contains("x:") ? "xyz" : s.filter { $0 == "," }.count == 3 ? "cmyk" : "hsv"
    if let start = s.firstIndex(of: "("), s.last == ")" {
      mode = String(s[..<start])
      s = String(s[s.index(after: start)..<s.index(before: s.endIndex)])
    }
    for suffix in ["deg", "°", "%", "l*", "a*", "b*", "x:", "y:", "z:"] {
      s = s.replacingOccurrences(of: suffix, with: "")
    }
    let fields = s.components(separatedBy: ",")
    let values = fields.compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    guard values.count == fields.count, [3, 4].contains(values.count),
      values.allSatisfy({ $0.isFinite && abs($0) < 1e5 })
    else { return nil }
    let x = values[0]
    let y = values[1]
    let z = values[2]
    let alpha = values.count == 4 ? values[3] : 1
    switch mode {
    case "rgb", "rgba": return Swatch(x / 255, y / 255, z / 255, alpha)
    case "cmyk":
      guard values.count == 4 else { return nil }
      let factor = 1 - alpha / 100
      return Swatch((1 - x / 100) * factor, (1 - y / 100) * factor, (1 - z / 100) * factor)
    case "xyz": return xyz(x, y, z)
    case "lab":
      func component(_ x: Double) -> Double { x > 6.0 / 29 ? x * x * x : (x - 16.0 / 116) / 7.787 }
      let f = (x + 16) / 116
      return xyz(
        95.047 * component(f + y / 500), 100 * component(f), 108.883 * component(f - z / 200))
    case "hsl", "hsla", "hsb", "hsv", "hwb":
      let h = min(360, max(x, 0)) / 360
      let sat = min(1, max(y / 100, 0))
      let v = min(1, max(z / 100, 0))
      if mode == "hwb", sat + v >= 1 {
        let gray = sat / (sat + v)
        return Swatch(gray, gray, gray, alpha)
      }
      let brightness = mode.hasPrefix("hsl") ? v + sat * min(v, 1 - v) : v
      let saturation =
        mode.hasPrefix("hsl") ? (brightness == 0 ? 0 : 2 * (1 - v / brightness)) : sat
      let base = NSColor(
        hue: h, saturation: mode == "hwb" ? 1 : saturation,
        brightness: mode == "hwb" ? 1 : brightness, alpha: 1)
      func scale(_ c: Double) -> Double { mode == "hwb" ? c * (1 - sat - v) + sat : c }
      return Swatch(
        scale(base.redComponent), scale(base.greenComponent), scale(base.blueComponent), alpha)
    default: return nil
    }
  }
  static func xyz(_ x: Double, _ y: Double, _ z: Double) -> Swatch {
    func gamma(_ n: Double) -> Double {
      let v = n / 100
      return v > 0.0031308 ? 1.055 * pow(v, 1 / 2.4) - 0.055 : 12.92 * v
    }
    return Swatch(
      gamma(3.2406 * x - 1.5372 * y - 0.4986 * z), gamma(-0.9689 * x + 1.8758 * y + 0.0415 * z),
      gamma(0.0557 * x - 0.204 * y + 1.057 * z))
  }
  var formats: [String] {
    let high = max(r, g, b)
    let low = min(r, g, b)
    let delta = high - low
    let l = (high + low) / 510
    var hue = 0.0
    if delta > 0 {
      if high == r {
        hue = (g - b) / delta
      } else if high == g {
        hue = 2 + (b - r) / delta
      } else {
        hue = 4 + (r - g) / delta
      }
      hue *= 60
      if hue < 0 { hue += 360 }
    }
    func percent(_ n: Double) -> String { "\(Int((n*100).rounded()))%" }
    let alpha = String((a / 255 * 100).rounded() / 100)
    let suffix = a == 255 ? ")" : ", " + alpha + ")"
    let hex =
      "#" + (a == 255 ? [r, g, b] : [r, g, b, a]).map { String(format: "%02X", Int($0)) }.joined()
    let rgb = (a == 255 ? "rgb(" : "rgba(") + "\(Int(r)), \(Int(g)), \(Int(b))" + suffix
    let angle = "\(Int(hue.rounded()))°, "
    let hsl =
      (a == 255 ? "hsl(" : "hsla(") + angle
      + percent(delta == 0 ? 0 : delta / 255 / (1 - abs(2 * l - 1))) + ", " + percent(l) + suffix
    let hsv =
      "hsv(" + angle + percent(high == 0 ? 0 : delta / high) + ", " + percent(high / 255) + suffix
    let cmyk =
      "cmyk("
      + ([r, g, b].map { percent(high == 0 ? 0 : 1 - $0 / high) } + [percent(1 - high / 255)])
      .joined(separator: ", ") + ")"
    return [hex, rgb, hsl, hsv, cmyk]
  }
  var name: String {
    var best = Double.infinity
    var result = ""
    for (label, hex) in Self.palette {
      let red = Double(hex >> 16)
      let green = Double((hex >> 8) & 255)
      let blue = Double(hex & 255)
      let mean = (r + red) / 2
      let distance =
        (2 + mean / 256) * pow(r - red, 2) + 4 * pow(g - green, 2) + (2 + (255 - mean) / 256)
        * pow(b - blue, 2)
      if distance < best {
        best = distance
        result = label
      }
    }
    return result
  }
  static let palette: [(String, Int)] = [
    ("Black", 0x000000),
    ("Charcoal", 0x36454F),
    ("Gray", 0x808080),
    ("Silver", 0xC0C0C0),
    ("White", 0xFFFFFF),
    ("Red", 0xFF0000),
    ("Crimson", 0xDC143C),
    ("Scarlet", 0xFF2400),
    ("Coral", 0xFF7F50),
    ("Orange", 0xFFA500),
    ("Amber", 0xFFBF00),
    ("Gold", 0xFFD700),
    ("Yellow", 0xFFFF00),
    ("Lime", 0xBFFF00),
    ("Green", 0x008000),
    ("Emerald", 0x50C878),
    ("Mint", 0x3EB489),
    ("Teal", 0x008080),
    ("Cyan", 0x00FFFF),
    ("Sky Blue", 0x87CEEB),
    ("Blue", 0x0000FF),
    ("Royal Blue", 0x4169E1),
    ("Navy", 0x000080),
    ("Indigo", 0x4B0082),
    ("Purple", 0x800080),
    ("Violet", 0x8F00FF),
    ("Lavender", 0xE6E6FA),
    ("Magenta", 0xFF00FF),
    ("Violet Red", 0xEA3380),
    ("Cerise", 0xDE3163),
    ("Rose", 0xFF007F),
    ("Pink", 0xFFC0CB),
    ("Salmon", 0xFA8072),
    ("Maroon", 0x800000),
    ("Brown", 0xA52A2A),
    ("Chocolate", 0xD2691E),
    ("Tan", 0xD2B48C),
    ("Beige", 0xF5F5DC),
    ("Ivory", 0xFFFFF0),
  ]
}
struct SwatchEditor: View {
  let swatch: Swatch
  @Binding var draft: String
  var body: some View {
    HStack {
      RoundedRectangle(cornerRadius: 12).fill(swatch.color).frame(width: 70, height: 64)
      VStack(alignment: .leading) {
        Text(swatch.name).bold()
        ColorPicker(
          "Edit color",
          selection: Binding(
            get: { swatch.color },
            set: { new in
              if let c = NSColor(new).usingColorSpace(.sRGB) {
                draft =
                  Swatch(c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
                  .formats[0]
              }
            }))
        Menu("Convert") {
          ForEach(swatch.formats, id: \.self) { value in Button(value) { draft = value } }
        }
      }
    }
  }
}
