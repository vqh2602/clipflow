import AppKit
import SwiftUI
import XCTest

@testable import ClipFlow

final class ClipboardToolsTests: XCTestCase {
  @MainActor private final class Fixture {
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let port = "com.clipflow.tests." + UUID().uuidString
    lazy var defaults = UserDefaults(suiteName: port)!
    lazy var store = Store(storage: Storage(directory: root), board: board)
    func close() {
      if store.mcp.enabled { store.mcp.revoke() }
      defaults.removePersistentDomain(forName: port)
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    func request(_ token: String?) async -> String? {
      let name = port
      var args: Packet = ["query": "sample"]
      args["accessToken"] = token
      let data = ClipboardMCP.encode(args)
      return await Task.detached {
        ClipboardMCP.forward(data, to: name).map { String(decoding: $0, as: UTF8.self) }
      }.value
    }
  }

  @MainActor func testTemporarySessionPortTokenScopeAndExpiry() async throws {
    let f = Fixture()
    defer { f.close() }
    let a = Clip(content: "sample A", kind: "text")
    let b = Clip(content: "sample B", kind: "text")
    XCTAssertTrue(f.store.update { $0.clips = [a, b] })
    f.store.mcp.setEnabled(true, store: f.store, portName: f.port, defaults: f.defaults)
    let full = await f.request(nil)
    XCTAssertTrue(try XCTUnwrap(full).contains("sample B"))
    XCTAssertTrue(
      f.store.mcp.grantTemporary([a], store: f.store, portName: f.port, defaults: f.defaults))
    let grant = try XCTUnwrap(f.store.mcp.grant)
    XCTAssertEqual(grant.expires.timeIntervalSinceNow, 600, accuracy: 2)
    XCTAssertFalse(f.defaults.bool(forKey: "clipboardMCP"))
    let denied = await f.request(nil)
    let wrong = await f.request("wrong")
    XCTAssertNil(denied)
    XCTAssertNil(wrong)
    XCTAssertTrue(
      f.store.update { $0.clips.insert(Clip(content: "sample C", kind: "text"), at: 0) })
    let reply = await f.request(grant.token)
    let string = try XCTUnwrap(reply)
    XCTAssertTrue(string.contains("sample A"))
    XCTAssertFalse(string.contains("sample B"))
    XCTAssertFalse(string.contains("sample C"))
    f.store.mcp.checkGrant(in: f.store.publicLibrary.clips, now: grant.expires)
    XCTAssertNil(f.store.mcp.grant)
    XCTAssertFalse(f.store.mcp.enabled)
    let expired = await f.request(grant.token)
    XCTAssertNil(expired)
    let noFallback = await f.request(nil)
    XCTAssertNil(noFallback)
  }

  @MainActor func testGrantRevokeEditAndCredentialExclusion() async throws {
    let f = Fixture()
    defer { f.close() }
    let a = Clip(content: "sample", kind: "text")
    let otp = Clip(content: "123456", kind: "text")
    let file = Clip(content: "/tmp/demo", kind: "file")
    XCTAssertTrue(f.store.update { $0.clips = [a, otp, file] })
    for item in [otp, file, Clip(content: "not in history", kind: "text")] {
      XCTAssertFalse(
        f.store.mcp.grantTemporary(
          [a, item], store: f.store, portName: f.port, defaults: f.defaults))
    }
    XCTAssertTrue(
      f.store.mcp.grantTemporary([a], store: f.store, portName: f.port, defaults: f.defaults))
    let token = try XCTUnwrap(f.store.mcp.grant?.token)
    XCTAssertTrue(f.board.setString(token, forType: .string))
    XCTAssertNil(Store.readClipboardForHistory(f.board, imageLimit: 100))
    f.store.mcp.revoke()
    XCTAssertTrue(
      f.store.mcp.grantTemporary([a], store: f.store, portName: f.port, defaults: f.defaults))
    let stale = await f.request(token)
    XCTAssertNil(stale)
    XCTAssertTrue(f.store.update { $0.clips[0].content = "edited sample" })
    XCTAssertFalse(f.store.mcp.enabled)
    XCTAssertNil(f.store.mcp.grant)
  }

  @MainActor func testLockRevokesAccessAndPrunesQueue() throws {
    let f = Fixture()
    defer { f.close() }
    let a = Clip(content: "sample", kind: "text", folders: ["Hidden"])
    let b = Clip(content: "public", kind: "text")
    XCTAssertTrue(
      f.store.update {
        $0.clips = [a, b]
        $0.folders = ["Hidden"]
      })
    f.store.queue.append([a.id, b.id])
    XCTAssertTrue(
      f.store.mcp.grantTemporary([a], store: f.store, portName: f.port, defaults: f.defaults))
    let lock = try CollectionLock(password: "forTestOnly", touchID: false)
    XCTAssertTrue(f.store.update { $0.collectionLocks = [$0.folderID("Hidden"): lock] })
    f.store.unlockedFolder = "Hidden"
    XCTAssertNil(f.store.mcp.grant)
    XCTAssertEqual(f.store.queue.ids, [b.id])
    XCTAssertNil(f.store.publicItem(a.id))
    XCTAssertFalse(
      f.store.mcp.grantTemporary([a], store: f.store, portName: f.port, defaults: f.defaults))
  }

  func testQueueOrderingSkipUndoCompletionAndPruning() {
    var q = ClipQueue()
    q.append(["a", "b", "a", "c", "d"])
    XCTAssertEqual(q.ids, ["a", "b", "c", "d"])
    XCTAssertEqual(q.progress, "1/4")
    q.advance("unexpected")
    XCTAssertEqual(q.current, "a")
    q.advance("a")
    XCTAssertEqual(q.progress, "2/4")
    q.move(1, by: -1)
    XCTAssertEqual(q.current, "b")
    q.move(2, by: -1)
    XCTAssertEqual(q.current, "c")
    q.advance("c")
    q.back()
    XCTAssertEqual(q.current, "c")
    q.prune(["b", "c", "d"])
    XCTAssertEqual(q.index, 0)
    q.remove("c")
    XCTAssertEqual(q.current, "b")
    q.advance("b")
    q.advance("d")
    XCTAssertNil(q.current)
    q.append(["z"])
    XCTAssertEqual(q.current, "z")
    q.back()
    XCTAssertEqual(q.current, "d")
  }

  @MainActor func testQueueDoesNotAdvanceWithNoDestination() {
    let f = Fixture()
    defer { f.close() }
    let clip = Clip(content: "sample", kind: "text")
    XCTAssertTrue(f.store.update { $0.clips = [clip] })
    f.store.queue.append([clip.id])
    let revision = f.board.changeCount
    f.store.pasteNext()
    XCTAssertEqual(f.board.changeCount, revision)
    XCTAssertEqual(f.store.queue.current, clip.id)
  }

  @MainActor func testSavedSearchRefreshPersistenceEditAndDelete() throws {
    let f = Fixture()
    defer { f.close() }
    let first = Clip(content: "https://github.com/a", kind: "url")
    let second = Clip(content: "https://github.com/b", kind: "url")
    let other = Clip(content: "https://example.org/", kind: "url")
    var search = ClipPreset(name: "GitHub", body: "host:github.com type:url")
    XCTAssertTrue(f.store.update { $0.clips = [first, other] })
    XCTAssertTrue(f.store.savePreset(search, smart: true))
    XCTAssertFalse(f.store.savePreset(ClipPreset(name: " GITHUB ", body: "type:code"), smart: true))
    f.store.filter = "Pinned"
    f.store.useSearch(search)
    XCTAssertEqual(f.store.visible, [first])
    XCTAssertTrue(f.store.update { $0.clips.append(second) })
    XCTAssertEqual(f.store.visible, [first, second])
    search.body = "host:example.org"
    XCTAssertTrue(f.store.savePreset(search, smart: true))
    let reopened = Store(storage: Storage(directory: f.root), board: f.board)
    XCTAssertEqual(reopened.tools.searches, [search])
    XCTAssertTrue(reopened.savePreset(search, smart: true, remove: true))
    XCTAssertTrue(reopened.tools.searches.isEmpty)
  }

  func testTemplateUsesOnlySelectedInputsAndOnePass() throws {
    let image = Clip(content: "image", kind: "image", image: Data([1]))
    let text = Clip(content: "{name} / 你好", kind: "text")
    let date = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!
    let output = try XCTUnwrap(
      DynamicReply.render(
        "{name} · {address} · {date}\n{clipboard}{image}",
        name: "Huy", address: "Hà Nội", items: [image, text], date: date))
    XCTAssertEqual(output.first?.content, "Huy · Hà Nội · 2027-01-01\n{name} / 你好")
    XCTAssertEqual(output.last, image)
    XCTAssertNil(DynamicReply.render("{image}", name: "", address: "", items: [text]))
    XCTAssertNil(DynamicReply.render("{clipboard}", name: "", address: "", items: [image]))
    XCTAssertNil(DynamicReply.render("{name}", name: " ", address: "", items: []))
    XCTAssertEqual(DynamicReply.render("{image}", name: "", address: "", items: [image]), [image])
  }

  @MainActor func testTemplateDoesNotPersistFieldsAndReviewChecksSource() throws {
    let f = Fixture()
    defer { f.close() }
    let model = ClipPreset(name: "Support", body: "{name} · {clipboard}")
    let data = Clip(content: "selected", kind: "text")
    XCTAssertTrue(f.store.update { $0.clips = [data] })
    XCTAssertTrue(f.store.savePreset(model, smart: false))
    let output = try XCTUnwrap(
      DynamicReply.render(model.body, name: "Private", address: "", items: [data]))
    let session = PasteReview(store: f.store, items: output, target: nil, sources: [data])
    f.store.pasteReview = session
    XCTAssertTrue(session.isCurrent)
    XCTAssertTrue(f.store.update { $0.clips.removeAll() })
    XCTAssertNil(f.store.pasteReview)
    XCTAssertFalse(session.isCurrent)
    XCTAssertEqual(
      try LocalTools.read(f.root.appending(path: "clipboard-tools.plist")).templates, [model])
  }

  func testDiffJSONNormalizationAndRawFallback() throws {
    let a = #"{"b":[1,2],"a":true}"#
    let b = #"{"a":true,"b":[1,2]}"#
    XCTAssertEqual(ClipComparison(a, b, normalize: true)?.changes, "")
    XCTAssertFalse(try XCTUnwrap(ClipComparison(a, b, normalize: false)).changes.isEmpty)
    XCTAssertFalse(
      try XCTUnwrap(ClipComparison(a, #"{"a":true,"b":[2,1]}"#, normalize: true)).changes.isEmpty)
    XCTAssertFalse(
      try XCTUnwrap(ClipComparison(a, #"{"a":null,"b":[2,1]}"#, normalize: true)).changes.isEmpty)
    let invalid = try XCTUnwrap(ClipComparison("alpha\r\nold\n🌸", "alpha\nnew\n🌸", normalize: true))
    XCTAssertFalse(invalid.json)
    XCTAssertEqual(invalid.changes, "- old\n+ new")
    XCTAssertNil(ClipComparison(String(repeating: "x\n", count: 4100), "", normalize: false))
    XCTAssertNil(ClipComparison(String(repeating: "x", count: 512001), "", normalize: false))
  }

  func testLineDiffCanReconstructBothSides() throws {
    for left in ["", "a", "a\nb\nc", "d\nc\nd\n", "\n", "á\nb\nb"] {
      for right in ["c\n", "a", "b\nc\nb", "a\nb", "", "\n"] {
        let lines = try XCTUnwrap(ClipComparison(left, right, normalize: false)).lines
        XCTAssertEqual(lines.filter { $0.mark != "+" }.map(\.value).joined(separator: "\n"), left)
        XCTAssertEqual(lines.filter { $0.mark != "-" }.map(\.value).joined(separator: "\n"), right)
      }
    }
  }

  @MainActor func testOriginalRichFormatsRoundTripAndEditDropsOldData() throws {
    let f = Fixture()
    defer { f.close() }
    let html = Data("<strong>Hello</strong>".utf8)
    let rtf = try XCTUnwrap(
      PasteFormat.rtf.payload(Clip(content: "Hello", kind: "text"))?.data(forType: .rtf))
    let item = NSPasteboardItem()
    item.setData(html, forType: .html)
    item.setData(rtf, forType: .rtf)
    item.setString("Hello", forType: .string)
    XCTAssertTrue(f.board.writeObjects([item]))
    let clip = try XCTUnwrap(Store.readClipboardForHistory(f.board, imageLimit: 100))
    XCTAssertEqual(clip.originalFormats?.size, html.count + rtf.count)
    XCTAssertTrue(f.store.update { $0.clips = [clip] })
    XCTAssertEqual(try Storage(directory: f.root).load().clips.first, clip)
    XCTAssertTrue(f.store.applyFormat(.original, clip: clip, paste: false))
    XCTAssertEqual(f.board.data(forType: .html), html)
    XCTAssertEqual(f.board.data(forType: .rtf), rtf)
    XCTAssertTrue(f.store.applyFormat(.html, clip: clip, paste: false))
    XCTAssertNil(f.board.data(forType: .rtf))
    XCTAssertTrue(f.store.saveEdit(clip, content: "New value"))
    XCTAssertNil(f.store.library.clips.first?.originalFormats)
    XCTAssertFalse(f.store.applyFormat(.original, clip: clip, paste: false))
  }

  @MainActor func testConversionMarkdownEscapingAndDeduplication() throws {
    let f = Fixture()
    defer { f.close() }
    let text = Clip(content: "A < B & C", kind: "text")
    let html = try XCTUnwrap(PasteFormat.html.payload(text)?.data(forType: .html))
    XCTAssertEqual(String(decoding: html, as: UTF8.self), "<pre>A &lt; B &amp; C</pre>")
    XCTAssertEqual(
      PasteFormat.markdown(Clip(content: "https://example.org", kind: "url")),
      "<https://example.org>")
    let code = Clip(content: "let x = 1", kind: "code")
    XCTAssertTrue(PasteFormat.markdown(code).hasPrefix(String(repeating: "\u{60}", count: 3)))
    let item = NSPasteboardItem()
    item.setString("Example", forType: .string)
    item.setString(#"<a href="https://example.com">Example</a>"#, forType: .html)
    XCTAssertTrue(f.board.writeObjects([item]))
    let clip = try XCTUnwrap(Store.readClipboard(f.board))
    let value = try XCTUnwrap(PasteFormat.markdown.payload(clip))
    XCTAssertEqual(value.string(forType: .string), "[Example](https://example.com)")
    XCTAssertNil(value.data(forType: .html))
    var library = Library()
    library.record(clip)
    library.record(Clip(content: "Example", kind: "text"))
    XCTAssertNil(library.clips.first?.originalFormats)
  }

  @MainActor func testNativeToolLayoutsAndNotch() async throws {
    let f = Fixture()
    defer { f.close() }
    let clips = [
      Clip(content: #"{"count":2,"site":"clipflow"}"#, kind: "json", source: "Xcode"),
      Clip(content: #"{"count":1,"site":"clipflow"}"#, kind: "json", source: "Safari"),
    ]
    XCTAssertTrue(f.store.update { $0.clips = clips })
    f.store.queue.append(clips.map(\.id))
    f.store.query = "type:json"
    for stage in ["notch", "smart", "template", "diff", "access", "queue"] {
      let actions: [String: ToolRequest.Action] = [
        "smart": .smart, "template": .template, "diff": .diff,
        "access": .access, "queue": .queue,
      ]
      let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 580, height: 400),
        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
      let content: AnyView
      if let action = actions[stage] {
        content = AnyView(
          ToolSheet(store: f.store, request: ToolRequest(action: action, ids: clips.map(\.id))))
      } else {
        content = AnyView(
          NotchClipboard(store: f.store, paste: { _ in }).frame(width: 660, height: 200))
      }
      let host = NSHostingView(
        rootView: content.environment(\.locale, Locale(identifier: "vi"))
          .padding(4).background(Color(nsColor: .windowBackgroundColor)))
      panel.alphaValue = 0
      panel.contentView = host
      panel.setContentSize(host.fittingSize)
      panel.orderFrontRegardless()
      defer {
        panel.orderOut(nil)
        panel.contentView = nil
      }
      try await Task.sleep(for: .milliseconds(stage == "notch" ? 850 : 200))
      panel.setContentSize(host.fittingSize)
      host.layoutSubtreeIfNeeded()
      XCTAssertLessThanOrEqual(host.fittingSize.height, 620)
      XCTAssertLessThanOrEqual(host.fittingSize.width, 680)
      let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      let bytes = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
      XCTAssertGreaterThan(bytes.count, 1000)
      if let path = ProcessInfo.processInfo.environment["CLIPFLOW_TOOL_SNAPSHOTS"] {
        try bytes.write(to: URL(fileURLWithPath: path).appending(path: stage + ".png"))
      }
    }
  }

  @MainActor func testHTMLOnlyHistoryAndRedactionDropRichAlternates() async throws {
    let f = Fixture()
    defer { f.close() }
    XCTAssertTrue(
      f.board.setString(
        "<head>title</head><p><strong>demo@example.com</strong></p><script>hidden</script>",
        forType: .html))
    let value = try XCTUnwrap(Store.readClipboardForHistory(f.board, imageLimit: 100))
    XCTAssertEqual(value.content, "demo@example.com")
    XCTAssertEqual(PasteFormat.markdown(value), "**demo@example.com**")
    let result = try await PastePrivacy.scan([value])
    let masked = try XCTUnwrap(result.clips.first)
    XCTAssertNil(masked.originalFormats)
    XCTAssertEqual(masked.content, "[EMAIL_1]")
    XCTAssertNil(PasteFormat.original.payload(masked)?.data(forType: .html))
    f.board.clearContents()
    let item = NSPasteboardItem()
    item.setData(Data(repeating: 65, count: 2_097_153), forType: .html)
    item.setString("fallback", forType: .string)
    XCTAssertTrue(f.board.writeObjects([item]))
    let plain = try XCTUnwrap(Store.readClipboard(f.board))
    XCTAssertNil(plain.originalFormats)
    XCTAssertEqual(plain.content, "fallback")
  }

  @MainActor func testRTFOnlyAndConcealedRichClipboard() throws {
    let f = Fixture()
    defer { f.close() }
    let rich = NSAttributedString(
      string: "Bold", attributes: [.font: NSFont.boldSystemFont(ofSize: 15)])
    let bytes = try XCTUnwrap(
      rich.rtf(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]))
    XCTAssertTrue(f.board.setData(bytes, forType: .rtf))
    let clip = try XCTUnwrap(Store.readClipboardForHistory(f.board, imageLimit: 100))
    XCTAssertEqual(clip.content, "Bold")
    XCTAssertEqual(PasteFormat.markdown(clip), "**Bold**")
    f.board.clearContents()
    let item = NSPasteboardItem()
    item.setData(bytes, forType: .rtf)
    item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
    XCTAssertTrue(f.board.writeObjects([item]))
    XCTAssertNil(Store.readClipboardForHistory(f.board, imageLimit: 100))
  }

  func testRedactionInVietnameseAndQuotedSecrets() {
    var scanner = PastePrivacy()
    let result = scanner.mask(
      "Mã OTP của bạn là 654321. Mã xác thực: 737373\nYour verification code is 057851")
    for value in ["654321", "737373", "057851"] { XCTAssertFalse(result.contains(value)) }
    XCTAssertTrue(result.contains("của bạn là"))
    XCTAssertFalse(scanner.mask(#"{"access_token":"one two three"}"#).contains("three"))
    XCTAssertEqual(scanner.mask("token count: 45"), "token count: 45")
    let repeated = scanner.mask("OTP: 123456 và OTP: 123456")
    XCTAssertFalse(repeated.contains("123456"))
  }

  @MainActor func testQueueDoesNotWriteBeforeTargetChecks() {
    let f = Fixture()
    defer { f.close() }
    let item = Clip(content: "queued", kind: "text")
    XCTAssertTrue(f.store.update { $0.clips = [item] })
    f.store.queue.append([item.id])
    f.board.setString("preserve", forType: .string)
    let before = f.board.changeCount
    f.store.pasteNext(to: .current)
    XCTAssertEqual(f.board.changeCount, before)
    XCTAssertEqual(f.store.queue.current, item.id)
  }

  func testTemplateRejectsMissingImageAndPartialBatch() {
    let available = Clip(content: "Image", kind: "image", image: Data([1]))
    let missing = Clip(content: "Image", kind: "image")
    XCTAssertNil(
      DynamicReply.render("{image}", name: "", address: "", items: [available, missing]))
    XCTAssertNotNil(DynamicReply.render("{name}", name: "An", address: "", items: [missing]))
  }

  @MainActor func testSmartExitClearsOnlySavedFilter() {
    let f = Fixture()
    defer { f.close() }
    let preset = ClipPreset(name: "QA", body: "type:json")
    f.store.useSearch(preset)
    XCTAssertEqual(f.store.activeSmart, preset.id)
    f.store.leaveSmart()
    XCTAssertEqual(f.store.query, "")
    f.store.useSearch(preset)
    f.store.query = "handwritten"
    f.store.leaveSmart()
    XCTAssertEqual(f.store.query, "handwritten")
    f.store.useSearch(preset)
    f.store.folder = "Work"
    XCTAssertNil(f.store.activeSmart)
    XCTAssertEqual(f.store.query, "")
  }

  @MainActor func testRecoverySurvivesPinButNotContentChange() {
    let f = Fixture()
    defer { f.close() }
    let a = Clip(content: "QA", kind: "text")
    XCTAssertTrue(f.store.update { $0.clips = [a] })
    let review = PasteReview(store: f.store, items: [a], target: nil)
    f.store.pasteReview = review
    XCTAssertTrue(f.store.update { $0.clips[0].pinned = true })
    XCTAssertTrue(review.isCurrent)
    XCTAssertTrue(f.store.pasteReview === review)
    XCTAssertTrue(f.store.update { $0.clips[0].content = "changed" })
    XCTAssertNil(f.store.pasteReview)
    XCTAssertFalse(review.isCurrent)
  }

  @MainActor func testCredentialInSentenceAndGrantMissingAtRequest() throws {
    let f = Fixture()
    defer { f.close() }
    for secret in ["Mã OTP của bạn là 154321", "config: api_key=abcd", "OTP: AB1234"] {
      XCTAssertFalse(MCPService.permitted(Clip(content: secret, kind: "text")))
    }
    let item = Clip(content: "sample", kind: "text")
    XCTAssertTrue(f.store.update { $0.clips = [item] })
    XCTAssertTrue(
      f.store.mcp.grantTemporary([item], store: f.store, portName: f.port, defaults: f.defaults))
    let token = try XCTUnwrap(f.store.mcp.grant?.token)
    let args = ClipboardMCP.encode(["query": "sample", "accessToken": token])
    XCTAssertNil(f.store.mcp.response(args, clips: []))
    XCTAssertFalse(f.store.mcp.enabled)
  }

  @MainActor func testUnicodeHTMLAndPlainTextEditorRoute() throws {
    let item = Clip(content: "Đà Nẵng & 你好", kind: "text")
    let data = try XCTUnwrap(PasteFormat.html.payload(item)?.data(forType: .html))
    let parsed = try NSAttributedString(
      data: data, options: [.documentType: NSAttributedString.DocumentType.html],
      documentAttributes: nil)
    XCTAssertEqual(parsed.string.trimmingCharacters(in: .newlines), item.content)
    let image = Clip(content: "Image", kind: "image", image: Data([1]))
    XCTAssertEqual(
      ClipboardSelection([item, image]).mode(
        paste: true, bundle: "com.coteditor.CotEditor", chat: false), .text)
  }
}
