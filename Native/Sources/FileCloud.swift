import Foundation

enum FileHost: String, CaseIterable {
  case tmp = "tmp0.cc"
  case qurl = "qurl.sh"
  case easy = "easysend.co"

  static var selected: Self {
    Self(rawValue: UserDefaults.standard.string(forKey: "fileHost") ?? "") ?? .tmp
  }
  var durations: [String] {
    switch self {
    case .tmp: return ["1h", "6h", "12h", "1d", "3d", "7d", "14d", "30d"]
    case .qurl: return ["1h", "6h", "12h", "1d", "3d", "7d"]
    case .easy: return []
    }
  }
  var ttl: String {
    let value = UserDefaults.standard.string(forKey: rawValue + ".ttl") ?? ""
    return durations.contains(value) ? value : "1d"
  }
  var base: URL { URL(string: "https://" + rawValue)! }
  func link(_ data: Data, ttl: String, now: Date = Date()) throws -> TemporaryLink {
    let json = try FileUpload.object(data)
    let address: String?
    var expiry: Date?
    switch self {
    case .tmp:
      address = json["fullUrl"] as? String ?? json["url"] as? String
      let duration = (json["fileInfo"] as? [String: Any])?["expires"] as? String ?? ttl
      if durations.contains(duration), let amount = Double(duration.dropLast()) {
        expiry = now.addingTimeInterval(amount * (duration.hasSuffix("d") ? 86400 : 3600))
      }
    case .qurl:
      address = json["url"] as? String
      if let value = json["expires_at"] as? Double { expiry = Date(timeIntervalSince1970: value) }
    case .easy:
      address = json["share_url"] as? String
      let value = json["expires_at"] as? String ?? ""
      let parser = ISO8601DateFormatter()
      expiry = parser.date(from: value)
      parser.formatOptions.insert(.withFractionalSeconds)
      if expiry == nil { expiry = parser.date(from: value) }
    }
    guard let address, let url = URL(string: address, relativeTo: base)?.absoluteURL,
      url.scheme == "https", url.host == rawValue, url.user == nil, url.password == nil,
      url.port == nil, url.path.count > 1, let expiry, expiry > now
    else { throw UploadIssue.invalid }
    return TemporaryLink(
      url: url, expires: expiry, estimated: self == .tmp,
      downloads: self == .qurl ? json["remaining_downloads"] as? Int ?? 10 : nil)
  }
}

struct TemporaryLink {
  let url: URL
  let expires: Date
  let estimated: Bool
  let downloads: Int?
}

enum UploadIssue: String, Error {
  case invalid = "share_invalid"
  case size = "share_size"
  case file = "share_file_error"
  case rate = "share_rate"
  case auth = "share_key_error"
  case network = "share_network"
}

enum ShareSource {
  case file(URL)
  case text(String)
  var name: String {
    switch self {
    case .file(let url): return url.lastPathComponent
    case .text: return "Clipboard.txt"
    }
  }
}

private final class UploadDelegate: NSObject, URLSessionTaskDelegate {
  let report: @Sendable (Double) -> Void
  init(report: @escaping @Sendable (Double) -> Void = { _ in }) { self.report = report }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
    totalBytesSent: Int64, totalBytesExpectedToSend: Int64
  ) {
    guard totalBytesExpectedToSend > 0 else { return }
    report(min(1, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
  }
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

struct FileUpload {
  let host: FileHost
  let ttl: String
  var session: URLSession = URLSession(
    configuration: .ephemeral, delegate: UploadDelegate(), delegateQueue: nil)

  var progress: @Sendable (Double) -> Void = { _ in }

  static func object(_ data: Data) throws -> [String: Any] {
    guard let result = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      result["success"] as? Bool != false
    else { throw UploadIssue.invalid }
    return result
  }
  func send(_ request: URLRequest, body: URL? = nil, portion: ClosedRange<Double> = 0...1)
    async throws -> Data
  {
    try Task.checkCancellation()
    let response: (Data, URLResponse)
    if let body {
      response = try await session.upload(
        for: request, fromFile: body,
        delegate: UploadDelegate { fraction in
          progress(portion.lowerBound + fraction * (portion.upperBound - portion.lowerBound))
        })
    } else {
      response = try await session.data(for: request)
    }
    switch (response.1 as? HTTPURLResponse)?.statusCode ?? 0 {
    case 200...299: return response.0
    case 401, 403: throw UploadIssue.auth
    case 413: throw UploadIssue.size
    case 429: throw UploadIssue.rate
    default: throw UploadIssue.network
    }
  }

  func upload(_ source: ShareSource, key: String = "") async throws -> TemporaryLink {
    let manager = FileManager.default
    let folder = manager.temporaryDirectory.appending(path: UUID().uuidString)
    try manager.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? manager.removeItem(at: folder) }
    let file: URL
    switch source {
    case .file(let url): file = url
    case .text(let value):
      file = folder.appending(path: source.name)
      try Data(value.utf8).write(to: file)
    }
    guard file.isFileURL, ["", "localhost"].contains(file.host ?? ""),
      let attrs = try? manager.attributesOfItem(atPath: file.path),
      attrs[.type] as? FileAttributeType == .typeRegular, let size = attrs[.size] as? Int,
      size > 0
    else { throw UploadIssue.file }
    let limit = host == .qurl ? 500 : host == .tmp ? 2000 : key.isEmpty ? 1000 : 5000
    guard size <= limit * 1_000_000 else { throw UploadIssue.size }
    let data: Data
    if host == .qurl {
      var req = URLRequest(url: host.base.appending(component: source.name))
      req.httpMethod = "PUT"
      req.setValue("json", forHTTPHeaderField: "X-Format")
      req.setValue(ttl, forHTTPHeaderField: "X-TTL")
      req.setValue("10", forHTTPHeaderField: "X-Downloads")
      data = try await send(req, body: file)
    } else {
      let input = try FileHandle(forReadingFrom: file)
      defer { try? input.close() }
      let name = source.name.replacingOccurrences(
        of: #"[\x00-\x1F"\\]"#, with: "_", options: .regularExpression)
      let body = folder.appending(path: "multipart")
      if host == .tmp && size >= 49_000_000 {
        data = try await chunks(input, size: size, name: name, body: body)
      } else {
        let easy = host == .easy
        var req = URLRequest(
          url: host.base.appending(path: easy ? "api/v1/upload" : "api/v2/upload"))
        if easy && !key.isEmpty {
          guard !key.contains(where: { $0.isWhitespace }) else { throw UploadIssue.auth }
          req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        data = try await multipart(
          req, fields: easy ? [:] : ["expires": ttl], field: easy ? "files[]" : "file",
          name: name, input: input, count: size, body: body)
      }
    }
    return try host.link(data, ttl: ttl)
  }

  private func multipart(
    _ request: URLRequest, fields: [String: String], field: String,
    name: String, input: FileHandle, count: Int, body: URL, portion: ClosedRange<Double> = 0...1
  ) async throws -> Data {
    let boundary = UUID().uuidString
    var req = request
    req.httpMethod = "POST"
    req.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
    let prefix = "--\(boundary)\r\nContent-Disposition: form-data; name="
    let header =
      fields.map { "\(prefix)\"\($0.key)\"\r\n\r\n\($0.value)\r\n" }.joined()
      + "\(prefix)\"\(field)\"; filename=\"\(name)\"\r\nContent-Type: application/octet-stream\r\n\r\n"
    try Data(header.utf8).write(to: body)
    do {
      let output = try FileHandle(forWritingTo: body)
      defer { try? output.close() }
      try output.seekToEnd()
      var left = count
      while left > 0 {
        try Task.checkCancellation()
        guard let bytes = try input.read(upToCount: min(left, 1024 * 1024)), !bytes.isEmpty else {
          throw UploadIssue.file
        }
        try output.write(contentsOf: bytes)
        left -= bytes.count
      }
      try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
    }
    return try await send(req, body: body, portion: portion)
  }

  private func chunks(_ input: FileHandle, size: Int, name: String, body: URL) async throws -> Data
  {
    let endpoint = host.base.appending(path: "api/v2/upload")
    func form(_ path: String, _ fields: [String: String]) -> URLRequest {
      var req = URLRequest(url: endpoint.appending(component: path))
      req.httpMethod = "POST"
      req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      var encoded = URLComponents()
      encoded.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
      req.httpBody = Data(
        (encoded.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
      return req
    }
    let info = try Self.object(
      await send(form("init", ["fileName": name, "fileSize": String(size)])))
    guard let id = info["uploadId"] as? String, !id.isEmpty,
      id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }),
      let length = info["chunkSize"] as? Int, (1...60_000_000).contains(length),
      let total = info["totalChunks"] as? Int, total == (size - 1) / length + 1
    else { throw UploadIssue.invalid }
    do {
      for i in 0..<total {
        let lower = Double(i * length) / Double(size)
        let upper = Double(min(size, (i + 1) * length)) / Double(size)
        let part = try await multipart(
          URLRequest(url: endpoint.appending(component: "chunk")),
          fields: ["uploadId": id, "chunkIndex": String(i)], field: "chunk", name: "part",
          input: input, count: min(length, size - i * length), body: body, portion: lower...upper)
        _ = try Self.object(part)
      }
      return try await send(form("complete", ["uploadId": id, "expires": ttl]))
    } catch {
      var req = URLRequest(url: endpoint.appending(component: id))
      req.httpMethod = "DELETE"
      session.dataTask(with: req).resume()
      throw error
    }
  }
}
