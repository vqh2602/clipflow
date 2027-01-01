import AppKit
import SwiftUI
import XCTest

@testable import ClipFlow

private final class PreviewFixture: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let url = request.url!
    XCTAssertEqual(url.host, "8.8.8.8")
    XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
    let path = url.path
    var headers = ["Content-Type": path == "/binary" ? "application/pdf" : "text/html"]
    if path == "/large" { headers["Content-Length"] = "2097152" }
    if path == "/artwork" { headers["Content-Type"] = "image/png" }
    if path == "/redirect" { headers["Location"] = "http://127.0.0.1/local" }
    if path == "/loop" { headers["Location"] = "/loop" }
    let response = HTTPURLResponse(
      url: url, statusCode: headers["Location"] != nil ? 302 : 200, httpVersion: "HTTP/1.1",
      headerFields: headers)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    let image = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRCkAAAAASUVORK5CYII="
    let data = path == "/artwork" ? Data(base64Encoded: image)! : Data("<title>Fixture</title>".utf8)
    client?.urlProtocol(self, didLoad: data)
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
final class PreviewTests: XCTestCase {
  let page = URL(string: "https://www.example.com/articles/clipboard")!
  func testOpenGraph() throws {
    let html = """
      <meta content="ClipFlow &amp; Clipboard" property="og:title">
      <meta name='description' content='A fast &quot;local-first&quot; history.'>
      <meta content="/assets/cover.png" property="og:image">
      <meta property="og:site_name" content="Example">
      <title>Fallback</title>
      """
    let info = LinkMetadata.parse(html, page: page)
    XCTAssertEqual(info.display(page), "ClipFlow & Clipboard | Example")
    XCTAssertEqual(info.description, "A fast \"local-first\" history.")
    XCTAssertEqual(info.imageUrl, "https://www.example.com/assets/cover.png")
    XCTAssertEqual(
      LinkMetadata.parse("<title>  Flutter\n   Documentation &mdash; Home </title>", page: page)
        .title, "Flutter Documentation — Home")
    XCTAssertEqual(
      LinkMetadata.parse("<META name=twitter:title content='A &#x1f600; &#8212; B'>", page: page)
        .title, "A 😀 — B")
    XCTAssertNil(
      LinkMetadata.parse("<meta property=og:image content='file:///private/a'>", page: page)
        .imageUrl)
    XCTAssertEqual(Clip.classify("www.example.com/path"), "url")
  }
  @MainActor func testPreviewAddressAndRoundFilter() throws {
    let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Assets.xcassets/AppIcon.appiconset/app_icon_256.png")
    let data = try Data(contentsOf: path)
    let picture = try XCTUnwrap(NetworkPicture(data))
    let address = "https://example.com/design.png"
    let image = Clip(content: address, kind: "image", image: data)
    XCTAssertEqual(image.previewAddress?.absoluteString, address)
    XCTAssertNil(image.linkURL)
    XCTAssertNil(Clip(content: "Image", kind: "image", image: data).previewAddress)
    let link = Clip(content: address, kind: "url")
    XCTAssertEqual(link.previewAddress, link.linkURL)
    let filter = NSHostingView(rootView: FilterMenu(types: .constant(["url"]), compact: true))
    XCTAssertEqual(filter.fittingSize, CGSize(width: 36, height: 36))
    let view = LinkThumbnail(item: link, terms: []).content(picture: picture)
      .frame(width: 266, height: 107).background(Color.black).environment(\.colorScheme, .dark)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    let snapshot = try XCTUnwrap(renderer.nsImage)
    XCTAssertEqual(snapshot.size, CGSize(width: 266, height: 107))
    let attachment = XCTAttachment(image: snapshot)
    attachment.name = "Image with original address"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func testMetadataAndSearch() throws {
    var item = Clip(
      content: page.absoluteString, kind: "url", metadataJSON: #"{"ocrText":"preserved"}"#)
    item.preview = LinkMetadata(
      resolvedUrl: page.absoluteString, fetchedAt: "2026-08-26T00:00:00.000Z",
      title: "Flutter release notes", description: "Desktop clipboard improvements")
    let value = try XCTUnwrap(item.preview)
    XCTAssertEqual(item.metadata["ocrText"] as? String, "preserved")
    XCTAssertTrue(value.fresh(at: try Date("2026-08-27T00:00:00Z", strategy: .iso8601)))
    XCTAssertFalse(value.fresh(at: try Date("2026-09-02T00:00:00Z", strategy: .iso8601)))
    XCTAssertTrue(HistorySearch("flutter improvements preserved").matches(item))
    XCTAssertTrue(try XCTUnwrap(AgentQuery("tìm link flutter")).matches(item))
    var library = Library()
    library.record(item)
    library.record(Clip(content: item.content, kind: "url"))
    XCTAssertEqual(library.clips.first?.preview, value)
    let data = try ClipArchive(settings: [:], library: library).encode(password: "test-password")
    let restored = try ClipArchive.decode(data, password: "test-password").library?.clips.first
    XCTAssertEqual(restored?.preview, value)
    XCTAssertEqual(restored?.metadata["ocrText"] as? String, "preserved")
  }
  func testNetworkPolicy() async throws {
    for raw in [
      "file:///tmp/test", "http://localhost", "http://127.0.0.1/", "http://10.0.0.1",
      "https://[::1]/", "http://[::ffff:127.0.0.1]", "http://169.254.1.1", "http://192.168.1.2",
      "http://user:pwd@8.8.8.8", "http://router.local",
    ] {
      XCTAssertFalse(PreviewHTTP.publicHost(try XCTUnwrap(URL(string: raw))), raw)
    }
    func run(_ path: String) async throws -> Data {
      let config = URLSessionConfiguration.ephemeral
      config.protocolClasses = [PreviewFixture.self]
      return try await PreviewHTTP.fetch(URL(string: "https://8.8.8.8/" + path)!, config: config).0
    }
    let valid = try await run("page")
    XCTAssertEqual(String(decoding: valid, as: UTF8.self), "<title>Fixture</title>")
    for path in ["large", "binary", "redirect", "loop"] {
      do {
        _ = try await run(path)
        XCTFail(path)
      } catch { XCTAssertTrue(error is URLError) }
    }
  }
  func testPreviewAcceptsImageWithoutFileExtension() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [PreviewFixture.self]
    let (data, _) = try await PreviewHTTP.fetch(
      URL(string: "https://8.8.8.8/artwork")!, allowEither: true, config: config)
    XCTAssertEqual(NetworkPicture(data)?.width, 1)
  }

  func testFilePaths() async throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let a = dir.appending(path: "first file.txt")
    let b = dir.appending(path: "second.txt")
    try Data("hello".utf8).write(to: a)
    try Data("world!".utf8).write(to: b)
    let item = Clip(content: "\(a.absoluteString)\r\n\(b.path)\n \(a.path) ", kind: "file")
    XCTAssertEqual(item.fileURLs.map(\.path), [a.path, b.path])
    let info = FileSummary(item.fileURLs)
    XCTAssertEqual(info.first?.path, a.path)
    XCTAssertEqual(info.bytes, 11)
    XCTAssertEqual(FileSummary.size(11), "11 B")
    XCTAssertEqual(FileSummary.size(1536), "1.50 KB")
    XCTAssertEqual(FileSummary.size(10_485_760), "10.0 MB")
    try FileManager.default.removeItem(at: a)
    XCTAssertEqual(FileSummary(item.fileURLs).first?.path, b.path)
    try FileManager.default.removeItem(at: b)
    XCTAssertNil(FileSummary(item.fileURLs).bytes)
    let png = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appending(
        path: "Assets.xcassets/AppIcon.appiconset/app_icon_1024.png")
    let image = await FileSummary([png]).thumbnail()
    XCTAssertEqual(image?.width, 640)
  }
}

extension PreviewTests {
  func testBackupPreservesSearchableMetadata() throws {
    var library = Library()
    library.clips = [
      Clip(
        content: "https://example.com", kind: "url", note: "Note",
        metadataJSON: #"{"ocrText":"sample","urlPreview":{"resolvedUrl":"https://example.com","fetchedAt":"2026-01-01T00:00:00.000Z","title":"Website title"}}"#)
    ]
    let restored = try ClipArchive.parse(ClipArchive.history(library))
    let clip = try XCTUnwrap(restored.clips.first)
    XCTAssertEqual(clip.preview?.title, "Website title")
    XCTAssertEqual(clip.note, "Note")
    XCTAssertTrue(clip.matches("website sample note"))
  }

  @MainActor func testLongDetailTextScrollsInsideEditor() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let content = (1...200).map { "Line \($0) of the clipboard item" }.joined(separator: "\n")
    let item = Clip(content: content, kind: "text")
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 580, height: 550),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    let host = NSHostingView(rootView: Detail(store: store, item: item))
    host.sizingOptions = []
    panel.contentView = host
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }

    func textView(in view: NSView) -> NSTextView? {
      if let editor = view as? NSTextView, editor.string == content { return editor }
      return view.subviews.lazy.compactMap(textView(in:)).first
    }
    var editor: NSTextView?
    for _ in 0..<100 {
      editor = textView(in: host)
      if editor?.enclosingScrollView != nil { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let preview = try XCTUnwrap(editor)
    XCTAssertFalse(preview.isEditable)
    XCTAssertTrue(preview.isSelectable)
    let scroll = try XCTUnwrap(preview.enclosingScrollView)
    XCTAssertNil(scroll.enclosingScrollView, "The document editor must not sit in another scroll view.")
    let document = try XCTUnwrap(scroll.documentView)
    XCTAssertGreaterThan(document.bounds.height, scroll.contentView.bounds.height)
    scroll.contentView.scroll(to: NSPoint(x: 0, y: 120))
    XCTAssertGreaterThan(scroll.contentView.bounds.minY, 0)
  }

  @MainActor func testCompactWindow() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    var link = Clip(
      content: "https://example.com/design", kind: "url", source: "Safari", pinned: true)
    link.preview = LinkMetadata(
      resolvedUrl: link.content, title: "Hướng dẫn thiết kế giao diện",
      description: "Tài liệu về màu sắc, kiểu chữ và khoảng cách cho ứng dụng macOS.",
      siteName: "Example")
    XCTAssertTrue(
      store.update {
        $0.folders = Set(Library.defaults)
        $0.clips = [
          link, Clip(content: "/tmp/report.pdf\n/tmp/photo.jpg", kind: "file", source: "Finder"),
          Clip(content: "Ghi chú hôm nay", kind: "text", source: "Notes"),
        ]
      })
    store.selected = link.id
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 550),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    let view = NSHostingView(
      rootView: MainView(store: store).modifier(Appearance()).frame(width: 900, height: 550))
    panel.contentView = view
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(350))
    let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    let capture = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
    capture.lifetime = .keepAlways
    add(capture)
    XCTAssertEqual(view.bounds.width, 900)
    XCTAssertEqual(view.bounds.height, 550)
  }
}

extension PreviewTests {
  @MainActor func testTextRecognition() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let image = NSImage(size: NSSize(width: 900, height: 180))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 900, height: 180).fill()
    ("SAMPLE INVOICE" as NSString).draw(
      at: NSPoint(x: 50, y: 50),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 76, weight: .bold), .foregroundColor: NSColor.black,
      ])
    image.unlockFocus()
    let clip = Clip(
      content: "Image", kind: "image", note: "Manual note",
      image: try XCTUnwrap(image.tiffRepresentation))
    XCTAssertTrue(store.update { $0.record(clip) })
    await store.performOCR(clip)
    var result = try XCTUnwrap(store.library.clips.first(where: { $0.id == clip.id }))
    let text = try XCTUnwrap(result.ocrText, store.message ?? "")
    XCTAssertTrue(text.uppercased().contains("INVOICE"), text)
    XCTAssertEqual(result.note, "Manual note")
    XCTAssertTrue(result.matches("invoice"))
    XCTAssertEqual(store.library.clips.first?.content, text)
    XCTAssertEqual(board.string(forType: .string), text)
    await store.performOCR(result)
    XCTAssertEqual(store.library.clips.count, 2)
    XCTAssertEqual(store.library.clips.first?.count, 1)
    result.cacheOCR(nil)
    XCTAssertNil(result.ocrText)
  }
}

extension PreviewTests {
  func testRecognitionFallback() async throws {
    let result = try await TextRecognition.firstResult(delay: .milliseconds(10)) { fast in
      if fast { return "quick" }
      try await Task.sleep(for: .milliseconds(250))
      return "accurate"
    }
    XCTAssertEqual(result, "quick")
    let empty = try await TextRecognition.firstResult(delay: .milliseconds(1)) { _ in "" }
    XCTAssertTrue(empty.isEmpty)
    let recovered = try await TextRecognition.firstResult(delay: .milliseconds(1)) { fast in
      if !fast { throw CocoaError(.fileReadUnknown) }
      return "recovered"
    }
    XCTAssertEqual(recovered, "recovered")
  }
}

extension PreviewTests {
  @MainActor func testZoomCanvasKeepsImageAspectRatio() {
    let image = CGSize(width: 3000, height: 1000)
    let viewport = CGSize(width: 600, height: 300)
    XCTAssertEqual(
      ZoomablePicture.canvas(image: image, viewport: viewport, zoom: 1),
      CGSize(width: 600, height: 200))
    XCTAssertEqual(
      ZoomablePicture.canvas(image: image, viewport: viewport, zoom: 2.5),
      CGSize(width: 1500, height: 500))
    XCTAssertEqual(ZoomablePicture.clamped(20), 6)
    XCTAssertEqual(ZoomablePicture.clamped(0.2), 0.5)
  }

  func testFilePreviewSkipsMissingEntries() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let existing = folder.appending(path: "available.txt")
    let missing = folder.appending(path: "missing.txt")
    try Data([1, 2]).write(to: existing)
    let summary = FileSummary([missing, existing])
    XCTAssertEqual(summary.available, [existing])
    XCTAssertEqual(summary.first, existing)
    XCTAssertEqual(summary.bytes, 2)
  }
}

extension PreviewTests {
  @MainActor func testGeneratedScreenshotWithFileURLIsCapturedAsImage() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let bitmap = try screenshotBitmap(width: 8, height: 6)
    let bytes = try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [:]))
    let payload = NSPasteboardItem()
    let url = URL(fileURLWithPath: "/tmp/ClipFlow Screenshot.jpg")
    XCTAssertTrue(payload.setData(bytes, forType: .init("public.jpeg")))
    XCTAssertTrue(payload.setString(url.absoluteString, forType: .fileURL))
    XCTAssertTrue(payload.setString("", forType: .init("org.nspasteboard.AutoGeneratedType")))
    XCTAssertTrue(board.writeObjects([payload]))
    let screenshot = try XCTUnwrap(Store.readClipboardForHistory(board, imageLimit: 1_048_576))
    XCTAssertEqual(screenshot.kind, "image")
    XCTAssertEqual(screenshot.image, bytes)
    XCTAssertTrue(HistoryPolicy().accepts(screenshot))

    for marker in ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"] {
      board.clearContents()
      let privatePayload = NSPasteboardItem()
      XCTAssertTrue(privatePayload.setData(bytes, forType: .init("public.jpeg")))
      XCTAssertTrue(privatePayload.setString("", forType: .init(marker)))
      XCTAssertTrue(board.writeObjects([privatePayload]))
      XCTAssertNil(Store.readClipboardForHistory(board, imageLimit: 1_048_576))
    }

    board.clearContents()
    let file = NSPasteboardItem()
    XCTAssertTrue(file.setString(url.absoluteString, forType: .fileURL))
    XCTAssertTrue(board.writeObjects([file]))
    XCTAssertEqual(Store.readClipboardForHistory(board, imageLimit: 1_048_576)?.kind, "file")
  }

  @MainActor func testOversizedClipboardTIFFUsesLosslessPNGWithinLimit() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let bitmap = try screenshotBitmap(width: 800, height: 600)
    let tiff = try XCTUnwrap(bitmap.representation(using: .tiff, properties: [:]))
    let limit = 1_048_576
    XCTAssertGreaterThan(tiff.count, limit)
    let payload = NSPasteboardItem()
    XCTAssertTrue(payload.setData(tiff, forType: .tiff))
    XCTAssertTrue(board.writeObjects([payload]))
    let clip = try XCTUnwrap(Store.readClipboardForHistory(board, imageLimit: limit))
    let png = try XCTUnwrap(clip.image)
    let metadata = try XCTUnwrap(PictureMetadata(png))
    XCTAssertEqual(metadata.type, .png)
    XCTAssertEqual(metadata.width, 800)
    XCTAssertEqual(metadata.height, 600)
    XCTAssertLessThanOrEqual(png.count, limit)
  }

  private func screenshotBitmap(width: Int, height: Int) throws -> NSBitmapImageRep {
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    try XCTUnwrap(bitmap.bitmapData).initialize(repeating: 0xFF, count: bitmap.bytesPerPlane)
    return bitmap
  }

  @MainActor func testClipboardImageCaptionAndInvalidImageCopy() throws {
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    let bytes = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    let payload = NSPasteboardItem()
    XCTAssertTrue(payload.setData(bytes, forType: .png))
    XCTAssertTrue(payload.setString("Screenshot caption", forType: .string))
    XCTAssertTrue(board.writeObjects([payload]))
    let image = try XCTUnwrap(Store.readClipboard(board))
    XCTAssertEqual(image.content, "Screenshot caption")
    XCTAssertEqual(image.image, bytes)
    let store = Store(storage: Storage(directory: root), board: board)
    XCTAssertTrue(store.copy(image))
    XCTAssertEqual(board.data(forType: .png), bytes)
    XCTAssertNotNil(board.data(forType: .tiff))
    XCTAssertEqual(board.string(forType: .string), "Screenshot caption")
    XCTAssertEqual(Store.readClipboard(board)?.image, bytes)
    var uncaptioned = image
    uncaptioned.content = "Image"
    XCTAssertTrue(store.copy(uncaptioned))
    XCTAssertNil(board.string(forType: .string))
    XCTAssertTrue(store.copy(image))

    var invalid = image
    invalid.image = Data("not an image".utf8)
    let revision = board.changeCount
    XCTAssertFalse(store.copy(invalid))
    store.paste(invalid, to: nil)
    XCTAssertEqual(board.changeCount, revision)
    XCTAssertEqual(board.string(forType: .string), image.content)
    var sensitive = image
    sensitive.content = "123456"
    XCTAssertFalse(HistoryPolicy().accepts(sensitive))
  }

  @MainActor func testFinderFilePathsRetainNewlines() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let path = "/tmp/ClipFlow line\nbreak.txt"
    let file = URL(fileURLWithPath: path)
    let payload = NSPasteboardItem()
    XCTAssertTrue(payload.setString(file.absoluteString, forType: .fileURL))
    XCTAssertTrue(payload.setData(Data([1, 2, 3]), forType: .png))
    XCTAssertTrue(board.writeObjects([payload]))
    let clip = try XCTUnwrap(Store.readClipboard(board))
    XCTAssertEqual(clip.kind, "file")
    XCTAssertEqual(clip.fileURLs.map(\.path), [path])
    XCTAssertNil(clip.image)
  }
}

extension PreviewTests {
  @MainActor func testHistoryRangeSelectionAndPaste() throws {
    let clips = ["a", "b", "c", "d"].map { Clip(content: $0, kind: "text") }
    let ids = clips.map(\.id)
    var selection = HistorySelection()
    selection.choose(ids[3], modifiers: [], visible: clips, current: nil)
    selection.choose(ids[1], modifiers: .shift, visible: clips, current: ids[3])
    XCTAssertEqual(selection.ids, Set(ids[1...3]))
    selection.choose(ids[2], modifiers: .command, visible: clips, current: ids[1])
    selection.choose(ids[0], modifiers: .command, visible: clips, current: ids[1])
    XCTAssertEqual(selection.ids, [ids[0], ids[1], ids[3]])
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    XCTAssertTrue(store.transferSelection(clips.filter { selection.ids.contains($0.id) }, paste: true))
    XCTAssertEqual(board.string(forType: .string), "a\nb\nd")
    XCTAssertTrue(store.transferSelection([
      Clip(content: "/tmp/a", kind: "file"), Clip(content: "/tmp/b", kind: "file"),
    ], paste: false))
    XCTAssertEqual(board.pasteboardItems?.compactMap { $0.string(forType: .fileURL) },
                   ["file:///tmp/a", "file:///tmp/b"])
    selection.choose(ids[1], modifiers: [], visible: clips, current: ids[3])
    XCTAssertEqual(selection.ids, [ids[1]])
  }
}

extension PreviewTests {
  @MainActor func testPictureWindowCanResizeAndEnterFullScreen() throws {
    let screen = CGRect(x: -1920, y: 30, width: 1920, height: 1020)
    let frame = PictureWindow.initialFrame(in: screen)
    XCTAssertTrue(screen.contains(frame))
    XCTAssertGreaterThan(frame.width, 1500)
    XCTAssertGreaterThan(frame.height, 840)
    let controller = PictureWindow()
    let window = try XCTUnwrap(controller.window)
    defer { window.close() }
    XCTAssertTrue(window.styleMask.contains([.resizable, .miniaturizable, .closable, .titled]))
    XCTAssertTrue(window.collectionBehavior.contains(.fullScreenPrimary))
    XCTAssertNil(window.sheetParent)
    let previous = window.frame
    defer { window.setFrame(previous, display: false) }
    for size in [CGSize(width: 560, height: 380), CGSize(width: 1024, height: 640)] {
      window.setContentSize(size)
      XCTAssertEqual(window.contentView?.bounds.size, size)
    }
  }
}

extension PreviewTests {
  @MainActor func testPreviewReusesResizableWindowForLocalAndRemotePictures() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: directory)
    }
    let store = Store(storage: Storage(directory: directory), board: board)
    let url = try XCTUnwrap(AmbientTheme.sea.url("jpg", custom: ""))
    let bytes = try Data(contentsOf: url)
    let image = Clip(content: "Image", kind: "image", image: bytes)
    XCTAssertTrue(store.update { $0.clips = [image] })
    store.request(.preview, for: image)
    XCTAssertNil(store.itemRequest)
    let window = try XCTUnwrap(NSApp.windows.first { $0.delegate is PictureWindow && $0.isVisible })
    defer { window.close() }
    let initialFrame = window.frame
    defer { window.setFrame(initialFrame, display: false) }
    let size = CGSize(width: 900, height: 590)
    window.setContentSize(size)
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertEqual(window.contentView?.bounds.size, size)
    XCTAssertTrue(window.standardWindowButton(.zoomButton)?.isEnabled == true)
    let link = Clip(content: "https://example.invalid/sample.jpg", kind: "url")
    PictureWindow.show(item: link, store: store, remote: try XCTUnwrap(NetworkPicture(bytes)))
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertEqual(window.contentView?.bounds.size, size)
    XCTAssertEqual(window.title, AppLanguage.text("image_link"))
    XCTAssertEqual(NSApp.windows.filter { $0.delegate is PictureWindow && $0.isVisible }.count, 1)
  }
}
