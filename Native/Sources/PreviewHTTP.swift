import Darwin
import Foundation
import ImageIO

private final class PreviewRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}
enum PreviewHTTP {
  static func allowedURL(_ url: URL) -> Bool {
    guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.user == nil,
      url.password == nil,
      let host = url.host, !host.isEmpty
    else { return false }
    return true
  }
  static func isPublic(_ bytes: [UInt8]) -> Bool {
    if bytes.count == 16 {
      if bytes.prefix(12).elementsEqual([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 255]) {
        return isPublic(Array(bytes.suffix(4)))
      }
      return bytes[0] & 0xe0 == 0x20 && !bytes.starts(with: [0x20, 0x01, 0x0d, 0xb8])
        && !bytes.starts(with: [0x20, 0x02])
    }
    guard bytes.count == 4 else { return false }
    let a = bytes[0]
    let b = bytes[1]
    let c = bytes[2]
    if [0, 10, 127].contains(a) || a >= 224 { return false }
    if a == 100 && (64...127).contains(b) || a == 169 && b == 254
      || a == 172 && (16...31).contains(b)
    {
      return false
    }
    if a == 192 && (b == 168 || b == 0 && (c == 0 || c == 2)) { return false }
    if a == 198 && (b == 18 || b == 19 || b == 51 && c == 100) || a == 203 && b == 0 && c == 113 {
      return false
    }
    return true
  }
  static func publicHost(_ url: URL) -> Bool {
    guard allowedURL(url), let value = url.host else { return false }
    let host = value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
    guard !host.isEmpty, host.contains(".") || host.contains(":"), !host.contains("%"),
      !host.hasSuffix(".localhost"), !host.hasSuffix(".local"), !host.hasSuffix(".internal")
    else { return false }
    var addresses: UnsafeMutablePointer<addrinfo>?
    var hints = addrinfo()
    hints.ai_socktype = SOCK_STREAM
    guard getaddrinfo(host, nil, &hints, &addresses) == 0, let first = addresses else {
      return false
    }
    defer { freeaddrinfo(first) }
    var cursor = addresses
    while let node = cursor {
      let entry = node.pointee
      guard let pointer = entry.ai_addr else { return false }
      let bytes: [UInt8]
      switch entry.ai_family {
      case AF_INET:
        bytes = withUnsafeBytes(of: UnsafeRawPointer(pointer).load(as: sockaddr_in.self).sin_addr) {
          Array($0)
        }
      case AF_INET6:
        bytes = withUnsafeBytes(of: UnsafeRawPointer(pointer).load(as: sockaddr_in6.self).sin6_addr)
        { Array($0) }
      default: return false
      }
      if !isPublic(bytes) { return false }
      cursor = entry.ai_next
    }
    return true
  }
  static func fetch(
    _ url: URL, image: Bool = false, allowEither: Bool = false,
    config: URLSessionConfiguration = .ephemeral
  )
    async throws -> (Data, URL)
  {
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForRequest = 8
    config.timeoutIntervalForResource = 12
    let session = URLSession(
      configuration: config, delegate: PreviewRedirects(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var current = url
    for hop in 0...4 {
      try Task.checkCancellation()
      guard publicHost(current) else { throw URLError(.unsupportedURL) }
      var request = URLRequest(url: current)
      request.setValue("ClipFlow/1.0 URLPreview", forHTTPHeaderField: "User-Agent")
      request.setValue(
        allowEither ? "text/html,application/xhtml+xml,image/*" :
          image ? "image/*" : "text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
      let (stream, response) = try await session.bytes(for: request)
      guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
      if [301, 302, 303, 307, 308].contains(http.statusCode) {
        stream.task.cancel()
        guard hop < 4, let location = http.value(forHTTPHeaderField: "Location"),
          let next = URL(string: location, relativeTo: current)?.absoluteURL
        else { throw URLError(.httpTooManyRedirects) }
        current = next
        continue
      }
      let mime = http.mimeType?.lowercased() ?? ""
      let isImage = [
        "image/png", "image/jpeg", "image/gif", "image/webp", "image/avif", "image/heic",
        "image/bmp", "image/x-icon", "image/vnd.microsoft.icon", "image/svg+xml",
      ].contains(mime)
      let isHTML = ["", "text/html", "application/xhtml+xml"].contains(mime)
      let limit = isImage ? 4 * 1024 * 1024 : 1024 * 1024
      guard (200..<300).contains(http.statusCode), response.expectedContentLength <= limit,
        allowEither ? (isImage || isHTML) : (image ? isImage : isHTML)
      else { throw URLError(.cannotDecodeContentData) }
      var bytes = Data()
      for try await byte in stream {
        guard bytes.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
        bytes.append(byte)
      }
      return (bytes, current)
    }
    throw URLError(.httpTooManyRedirects)
  }
  static func load(_ url: URL) async throws -> LinkMetadata {
    let (html, page) = try await fetch(url)
    return metadata(html, page: page)
  }

  static func metadata(_ html: Data, page: URL) -> LinkMetadata {
    var result = LinkMetadata.parse(String(decoding: html, as: UTF8.self), page: page)
    if let raw = result.imageUrl, let image = URL(string: raw), !publicHost(image) {
      result.imageUrl = nil
    }
    return result
  }
  static func picture(_ url: URL) async -> NetworkPicture? {
    guard let (data, _) = try? await fetch(url, image: true) else { return nil }
    return NetworkPicture(data)
  }
}
