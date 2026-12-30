import Foundation
import ImageIO
import QuickLookThumbnailing

struct LinkMetadata: Codable, Equatable {
  var resolvedUrl: String
  var fetchedAt: String = Date().ISO8601Format()
  var title: String?
  var description: String?
  var imageUrl: String?
  var siteName: String?
  var directImage: Bool?
  func fresh(at now: Date = Date()) -> Bool {
    let iso = ISO8601DateFormatter()
    iso.formatOptions.insert(.withFractionalSeconds)
    guard let date = iso.date(from: fetchedAt) ?? (try? Date(fetchedAt, strategy: .iso8601)) else {
      return false
    }
    return (0..<604800).contains(now.timeIntervalSince(date))
  }
  func display(_ url: URL) -> String {
    let host = (url.host ?? "").replacingOccurrences(
      of: #"^www\."#, with: "", options: .regularExpression)
    let site = siteName ?? ""
    guard let title, !title.isEmpty else { return site.isEmpty ? host : site }
    return site.isEmpty || title.localizedCaseInsensitiveContains(site)
      ? title : title + " | " + site
  }
  private static let entities = [
    "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "lsquo": "‘",
    "rsquo": "’", "ldquo": "“", "rdquo": "”", "ndash": "–", "mdash": "—", "hellip": "…",
    "middot": "·", "copy": "©",
  ]
  static func plain(_ raw: String) -> String {
    let text = raw.replacingOccurrences(of: #"<[^<>]*>"#, with: " ", options: .regularExpression)
    let decoded = text.replacing(#/&(#[Xx][a-fA-F0-9]{1,8}|#[0-9]{1,8}|[a-zA-Z]+);/#) { match in
      let key = String(match.1)
      if key.hasPrefix("#") {
        let hex = key.lowercased().hasPrefix("#x")
        if let code = UInt32(key.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10),
          let scalar = UnicodeScalar(code)
        {
          return String(scalar)
        }
      }
      return entities[key] ?? String(match.0)
    }
    return decoded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
  static func parse(_ html: String, page: URL) -> LinkMetadata {
    var values = [String: String]()
    for tag in html.matches(of: #/(?i)<meta\b[^<>]*>/#) {
      var fields = [String: String]()
      for pair in tag.0.matches(of: #/([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>]+))/#) {
        let key = pair.1.lowercased()
        fields[key] = String(pair.2 ?? pair.3 ?? pair.4 ?? "")
      }
      if let key = (fields["property"] ?? fields["name"] ?? fields["itemprop"])?.lowercased(),
        values[key] == nil, let raw = fields["content"]
      {
        let value = plain(String(raw.prefix(4096)))
        if !value.isEmpty { values[key] = value }
      }
    }
    func first(_ keys: String...) -> String? { keys.compactMap { values[$0] }.first }
    let fallback = html.firstMatch(of: #/(?is)<title\b[^>]*>(.*?)</title>/#).map {
      plain(String($0.1.prefix(1024)))
    }
    let cover = first("og:image", "og:image:url", "twitter:image", "twitter:image:src", "image")
      .flatMap { URL(string: $0, relativeTo: page)?.absoluteURL }
    return LinkMetadata(
      resolvedUrl: page.absoluteString, title: first("og:title", "twitter:title") ?? fallback,
      description: first("og:description", "twitter:description", "description"),
      imageUrl: cover.flatMap { PreviewHTTP.allowedURL($0) ? $0.absoluteString : nil },
      siteName: first("og:site_name", "application-name", "twitter:site"))
  }
}
extension Clip {
  var metadata: [String: Any] {
    guard let metadataJSON,
      let object = try? JSONSerialization.jsonObject(with: Data(metadataJSON.utf8))
    else { return [:] }
    return object as? [String: Any] ?? [:]
  }
  var preview: LinkMetadata? {
    get {
      guard kind == "url", let value = metadata["urlPreview"] as? [String: Any],
        let data = try? JSONSerialization.data(withJSONObject: value)
      else { return nil }
      return try? JSONDecoder().decode(LinkMetadata.self, from: data)
    }
    set {
      var root = metadata
      root["urlPreview"] = newValue.flatMap {
        try? JSONSerialization.jsonObject(with: JSONEncoder().encode($0))
      }
      metadataJSON = (try? JSONSerialization.data(withJSONObject: root)).flatMap {
        String(data: $0, encoding: .utf8)
      }
    }
  }
  var extraText: String {
    guard metadataJSON != nil else { return "" }
    let info = preview
    return [info?.title, info?.siteName, info?.description, metadata["ocrText"] as? String]
      .compactMap { $0 }.joined(separator: " ")
  }
  var linkURL: URL? { kind == "url" ? previewAddress : nil }

  // Image pasteboard items can include a source URL. Display it without fetching it.
  var previewAddress: URL? {
    guard kind == "url" || image != nil else { return nil }
    let raw = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: raw.hasPrefix("www.") ? "https://" + raw : raw),
      PreviewHTTP.allowedURL(url)
    else { return nil }
    return url
  }
  var cardText: String {
    if let url = linkURL, let info = preview {
      return info.display(url) + "\n" + String(content.prefix(220))
    }
    if kind == "file" { return fileURLs.map(\.lastPathComponent).joined(separator: ", ") }
    return String(content.prefix(260))
  }
}
struct FileSummary {
  var first: URL? { available.first }
  let available: [URL]
  let bytes: Int64?
  init(_ files: [URL]) {
    var total: Int64 = 0
    var found = false
    var available: [URL] = []
    for url in files {
      guard
        let values = try? url.resourceValues(forKeys: [
          .isRegularFileKey, .fileSizeKey, .isDirectoryKey,
        ])
      else { continue }
      if values.isDirectory == true || values.isRegularFile == true { available.append(url) }
      if values.isRegularFile == true, let size = values.fileSize {
        found = true
        total += Int64(size)
      }
    }
    self.available = available
    bytes = found ? total : nil
  }
  static func size(_ bytes: Int64) -> String {
    var value = Double(bytes)
    var index = 0
    let units = ["B", "KB", "MB", "GB", "TB"]
    while value >= 1024 && index < units.count - 1 {
      value /= 1024
      index += 1
    }
    let digits = index == 0 || value >= 100 ? 0 : value >= 10 ? 1 : 2
    return String(
      format: "%.*f %@", locale: Locale(identifier: "en_US_POSIX"), digits, value, units[index])
  }
  static func thumbnail(_ source: CGImageSource) -> CGImage? {
    CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 640,
      ] as CFDictionary)
  }
  func thumbnail() async -> CGImage? {
    guard let first else { return nil }
    if let source = CGImageSourceCreateWithURL(first as CFURL, nil),
      let image = Self.thumbnail(source)
    {
      return image
    }
    let request = QLThumbnailGenerator.Request(
      fileAt: first, size: CGSize(width: 320, height: 200), scale: 2, representationTypes: .all)
    return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
  }
}

extension Clip {
  var ocrText: String? {
    guard
      let value = (metadata["ocrText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !value.isEmpty
    else { return nil }
    return value
  }
  mutating func cacheOCR(_ value: String?) {
    var fields = metadata
    fields["ocrText"] = value
    fields["ocrUpdatedAt"] = value == nil ? nil : Date().ISO8601Format()
    metadataJSON =
      fields.isEmpty
      ? nil
      : (try? JSONSerialization.data(withJSONObject: fields)).flatMap {
        String(data: $0, encoding: .utf8)
      }
  }
  var imageContext: String {
    [ocrText, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
  }
}

extension URL {
  var isImageLink: Bool {
    guard PreviewHTTP.allowedURL(self), let host = host?.lowercased() else { return false }
    if AgentQuery.imageTypes.contains(pathExtension.lowercased()) { return true }
    if ["picsum.photos", "via.placeholder.com", "dummyimage.com", "placekitten.com"].contains(host)
    {
      return true
    }
    return host == "images.unsplash.com" && path.lowercased().hasPrefix("/photo-")
  }
}
struct NetworkPicture {
  let thumbnail: CGImage
  let width: Int
  let height: Int
  let size: Int
  private let data: Data

  init?(_ data: Data) {
    guard let metadata = PictureMetadata(data),
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let thumbnail = FileSummary.thumbnail(source)
    else { return nil }
    self.data = data
    width = metadata.width
    height = metadata.height
    size = metadata.bytes
    self.thumbnail = thumbnail
  }

  func previewImage() -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 4096,
      ] as CFDictionary)
  }
}
