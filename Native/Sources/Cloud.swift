import Security
import SwiftUI

enum Keyring {
  static func query(_ account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.clipflow.native.upload", kSecAttrAccount as String: account,
    ]
  }
  static func check(_ status: OSStatus) throws {
    if status != errSecSuccess { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
  }
  static func set(_ value: String, account: String) throws {
    var attributes = query(account)
    if value.isEmpty {
      let status = SecItemDelete(attributes as CFDictionary)
      if status != errSecItemNotFound { try check(status) }
      return
    }
    let field = [kSecValueData as String: Data(value.utf8)]
    let status = SecItemUpdate(attributes as CFDictionary, field as CFDictionary)
    if status == errSecItemNotFound {
      attributes.merge(field) { _, new in new }
      try check(SecItemAdd(attributes as CFDictionary, nil))
    } else {
      try check(status)
    }
  }
  static func get(_ account: String) throws -> String {
    var attributes = query(account)
    attributes[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(attributes as CFDictionary, &result)
    if status == errSecItemNotFound { return "" }
    try check(status)
    return String(decoding: result as? Data ?? Data(), as: UTF8.self)
  }
}
enum ImageHost: String, CaseIterable {
  case freeimage, imgbb
  var title: String { self == .imgbb ? "ImgBB" : "FreeImage.host" }
  enum Failure: LocalizedError {
    case missingKey, tooLarge, invalid
    var errorDescription: String? {
      switch self {
      case .missingKey: return "Save an API key in Settings → Clipboard → Image hosting."
      case .tooLarge: return "ImgBB accepts images up to 32 MB."
      case .invalid: return "Upload failed. Check the image and API key."
      }
    }
  }
  func request(bytes: Data, key: String) throws -> URLRequest {
    let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty, !key.contains("\r"), !key.contains("\n") else { throw Failure.missingKey }
    guard self != .imgbb || bytes.count <= 32 * 1024 * 1024 else { throw Failure.tooLarge }
    let upload = try Self.imagePayload(bytes)
    guard self != .imgbb || upload.bytes.count <= 32 * 1024 * 1024 else { throw Failure.tooLarge }
    var endpoint = URLComponents(
      string: self == .imgbb
        ? "https://api.imgbb.com/1/upload" : "https://freeimage.host/api/1/upload")!
    if self == .imgbb {
      endpoint.queryItems = [URLQueryItem(name: "key", value: key)]
      endpoint.percentEncodedQuery = endpoint.percentEncodedQuery?.replacingOccurrences(
        of: "+", with: "%2B")
    }
    guard let url = endpoint.url else { throw Failure.invalid }
    var request = URLRequest(url: url, timeoutInterval: 60)
    request.httpMethod = "POST"
    let boundary = "ClipFlow-" + UUID().uuidString
    request.setValue(
      "multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    var body = Data()
    if self == .freeimage {
      for (name, value) in [("key", key), ("action", "upload"), ("format", "json")] {
        body.append(
          Data(
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
              .utf8))
      }
    }
    let field = self == .imgbb ? "image" : "source"
    body.append(
      Data(
        "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"clip.\(upload.ext)\"\r\nContent-Type: \(upload.mime)\r\n\r\n"
          .utf8))
    body.append(upload.bytes)
    body.append(Data("\r\n--\(boundary)--\r\n".utf8))
    request.httpBody = body
    return request
  }
  private static let fileExtensions = [
    "image/png": "png", "image/jpeg": "jpg", "image/gif": "gif", "image/webp": "webp",
    "image/bmp": "bmp", "image/tiff": "tiff",
  ]

  private static func imagePayload(_ bytes: Data) throws -> (bytes: Data, mime: String, ext: String)
  {
    guard let metadata = PictureMetadata(bytes) else { throw Failure.invalid }
    if let mime = metadata.type?.preferredMIMEType, let ext = fileExtensions[mime] {
      return (bytes, mime, ext)
    }
    guard let png = NSBitmapImageRep(data: bytes)?.representation(using: .png, properties: [:])
    else { throw Failure.invalid }
    return (png, "image/png", "png")
  }

  func link(_ bytes: Data) throws -> String {
    guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
      throw Failure.invalid
    }
    if self == .imgbb {
      guard object["success"] as? Bool == true, object["status"] as? Int == 200 else {
        throw Failure.invalid
      }
    } else if object["status_code"] as? Int != 200 {
      throw Failure.invalid
    }
    let fields = object[self == .imgbb ? "data" : "image"] as? [String: Any]
    let nested = fields?["image"] as? [String: Any]
    let candidates = [fields?["url"], fields?["display_url"], nested?["url"]]
    guard
      let value = candidates.compactMap({ $0 as? String }).first(where: {
        URL(string: $0).map(PreviewHTTP.allowedURL) == true
      })
    else { throw Failure.invalid }
    return value
  }
  func upload(_ image: Data) async throws -> String {
    let request = try request(bytes: image, key: Keyring.get(rawValue))
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw Failure.invalid
    }
    return try link(data)
  }
  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
  }
}
struct HostingSettings: View {
  @AppStorage("cloudImageHost") var host = ImageHost.freeimage
  @State var key = ""
  @State var result = ""
  var body: some View {
    Section("Image hosting") {
      Picker("Provider", selection: $host) {
        ForEach(ImageHost.allCases, id: \.self) { Text($0.title).tag($0) }
      }.onChange(of: host) { _, _ in
        key = ""
        result = ""
      }
      SecureField("API key", text: $key)
      HStack {
        Button("Save in Keychain") { save(key) }.disabled(
          key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button("Remove key") { save("") }
        Text(result).font(.caption)
      }
    }
  }
  func save(_ input: String) {
    do {
      try Keyring.set(input, account: host.rawValue)
      key = ""
      result = input.isEmpty ? "Removed" : "Saved"
    } catch { result = error.localizedDescription }
  }
}
struct UploadButton: View {
  @ObservedObject var store: Store
  let item: Clip
  var onFinish: (() -> Void)? = nil
  @AppStorage("cloudImageHost") var host = ImageHost.freeimage
  @State private var busy = false
  @State private var uploadedLink: String?

  var body: some View {
    if let uploadedLink {
      Button("copy") { copyLink(uploadedLink) }.help(Text(verbatim: uploadedLink))
    } else {
      Button(action: upload) {
        if busy {
          HStack(spacing: 5) {
            ProgressView().controlSize(.small)
            Text("upload_cloud_uploading")
          }
        } else {
          Text(verbatim: AppLanguage.text("upload_cloud") + " · " + host.title)
        }
      }.disabled(busy)
    }
  }

  private func upload() {
    guard !busy, let image = item.image,
      store.library.clips.contains(where: { $0.id == item.id && $0.image == image })
    else { return }
    let service = host
    let revision = store.clipboardRevision
    busy = true
    store.showNotice(AppLanguage.text("upload_cloud_uploading"))
    Task {
      defer { busy = false }
      do {
        let link = try await service.upload(image)
        uploadedLink = link
        if store.clipboardRevision == revision { copyLink(link) }
      } catch {
        store.message =
          (error as? ImageHost.Failure)?.errorDescription
          ?? AppLanguage.text("upload_cloud_failed")
      }
    }
  }

  private func copyLink(_ link: String) {
    if store.copyResult(link, notice: "upload_cloud_success") {
      uploadedLink = nil
      onFinish?()
    }
  }
}
