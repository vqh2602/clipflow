import SwiftUI
import XCTest

@testable import ClipFlow

private final class UploadStub: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    let url = request.url!
    let json: String
    switch url.host {
    case "qurl.sh":
      XCTAssertEqual(request.httpMethod, "PUT")
      XCTAssertEqual(url.lastPathComponent, "Clipboard.txt")
      XCTAssertEqual(request.value(forHTTPHeaderField: "X-TTL"), "6h")
      XCTAssertEqual(request.value(forHTTPHeaderField: "X-Downloads"), "10")
      XCTAssertEqual(request.value(forHTTPHeaderField: "X-Format"), "json")
      json =
        #"{"url":"https://qurl.sh/abc/Clipboard.txt","expires_at":4102444800,"remaining_downloads":8}"#
    case "easysend.co":
      XCTAssertEqual(request.httpMethod, "POST")
      XCTAssertEqual(url.path, "/api/v1/upload")
      XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
      json =
        #"{"success":true,"share_url":"/demo","upload_url":"/private","expires_at":"2099-03-29T12:00:00+00:00"}"#
    default:
      XCTAssertEqual(url.absoluteString, "https://tmp0.cc/api/v2/upload")
      XCTAssertEqual(request.httpMethod, "POST")
      XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
      XCTAssertTrue(
        request.value(forHTTPHeaderField: "Content-Type")?.contains("multipart/form-data") == true)
      json =
        #"{"success":true,"fullUrl":"https://tmp0.cc/d/abc","deleteUrl":"https://tmp0.cc/delete/abc","fileInfo":{"expires":"1h"}}"#
    }
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!,
      cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(json.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
}

final class FileCloudTests: XCTestCase {
  func mock(_ host: FileHost) -> FileUpload {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [UploadStub.self]
    return FileUpload(host: host, ttl: "6h", session: URLSession(configuration: config))
  }
  func testFileProviders() async throws {
    for host in FileHost.allCases {
      let client = mock(host)
      defer { client.session.invalidateAndCancel() }
      let link = try await client.upload(.text("Xin chào\nDòng 2"), key: "fixture")
      switch host {
      case .tmp:
        XCTAssertEqual(link.url.path, "/d/abc")
        XCTAssertTrue(link.estimated)
        XCTAssertEqual(link.expires.timeIntervalSinceNow, 3600, accuracy: 3)
      case .easy: XCTAssertEqual(link.url.absoluteString, "https://easysend.co/demo")
      case .qurl: XCTAssertEqual(link.downloads, 8)
      }
    }
  }

  func testRejectUnsafeAndExpiredLinks() {
    for address in [
      "http://tmp0.cc/d/x", "https://tmp0.cc.other.com/d/x", "https://other.com/",
      "https://me@tmp0.cc/foo",
    ] {
      XCTAssertThrowsError(
        try FileHost.tmp.link(Data("{\"fullUrl\":\"\(address)\"}".utf8), ttl: "1h"))
    }
    XCTAssertThrowsError(
      try FileHost.qurl.link(
        Data(#"{"url":"https://qurl.sh/file","expires_at":1}"#.utf8), ttl: "1h"))
  }

  func testOldNotchAddsSharingOnlyOnce() {
    var config = NotchConfig()
    config.tabs = [.timer]
    config.widgetVersion = 2
    config.migrateWidgets()
    XCTAssertEqual(config.tabs, [.timer, .share, .translate])
    config.tabs.remove(.share)
    config.tabs.remove(.translate)
    config.migrateWidgets()
    XCTAssertEqual(config.tabs, [.timer])
  }

  @MainActor func testCancelledBatchPreservesClipboard() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    board.setString("unchanged", forType: .string)
    let center = store.transfers
    center.start([.text("First"), .text("Second")], store: store, uploader: mock(.tmp))
    center.cancel()
    for _ in 0..<100 where center.busy { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertFalse(center.busy)
    XCTAssertTrue(center.rows.isEmpty)
    XCTAssertEqual(board.string(forType: .string), "unchanged")
  }

  @MainActor func testSharingLayoutAndClipboard() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let center = store.transfers
    let size = CGSize(width: 628, height: 194)
    let panel = NSPanel(
      contentRect: CGRect(origin: .zero, size: size),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    let view = NSHostingView(
      rootView: NotchTransfers(center: center, store: store)
        .frame(width: size.width, height: size.height).background(.black).environment(
          \.colorScheme, .dark
        )
        .environment(\.locale, Locale(identifier: "vi")))
    panel.contentView = view
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    func capture(_ name: String) async throws {
      try await Task.sleep(for: .milliseconds(550))
      XCTAssertEqual(view.bounds.size, size)
      let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: rep)
      let attachment = XCTAttachment(
        data: try XCTUnwrap(rep.representation(using: .png, properties: [:])),
        uniformTypeIdentifier: "public.png")
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    try await capture("Drop")
    let file = root.appending(path: "Test.pdf")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data("test".utf8).write(to: file)
    center.start([.file(file), .file(root)], store: store, uploader: mock(.tmp))
    try await capture("Links")
    XCTAssertEqual(center.rows.last?.error, .file)
    XCTAssertEqual(board.string(forType: .string), "https://tmp0.cc/d/abc")
    center.start([.text("Ví dụ")], store: store, uploader: mock(.qurl))
    board.clearContents()
    board.setString("new", forType: .string)
    try await capture("Multiple")
    XCTAssertNotNil(center.rows.first?.link)
    XCTAssertEqual(board.string(forType: .string), "new")
  }
}
