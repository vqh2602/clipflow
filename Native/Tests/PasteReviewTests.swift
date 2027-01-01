import AppKit
import XCTest
@testable import ClipFlow

final class PasteReviewTests: XCTestCase {
  @MainActor func testChatReplacementRequiresSameFieldAndText() {
    let frame = CGRect(x: 20, y: 50, width: 350, height: 32)
    func matches(_ id: String?, _ rect: CGRect?, _ text: Bool) -> Bool {
      ChatEditor.WebFocus.matchesReplacement(oldID: "richInput", newID: id, oldFrame: frame,
                                            newFrame: rect, textMatches: text)
    }
    XCTAssertTrue(matches("richInput", frame.insetBy(dx: 0, dy: -6), true))
    XCTAssertFalse(matches("search", frame, true))
    XCTAssertFalse(matches("richInput", frame.offsetBy(dx: 0, dy: 120), true))
    XCTAssertFalse(matches("richInput", frame, false))
    XCTAssertFalse(matches("richInput", nil, true))
  }

  func testPrivacyStableLabelsAndOverlap() {
    var privacy = PastePrivacy()
    let masked = privacy.mask("😊 Hà: a+b@example.org\nliên hệ 090 123 4567 hoặc 0901234567")
    XCTAssertEqual(masked, "😊 Hà: [EMAIL_1]\nliên hệ [NUMBER_1] hoặc [NUMBER_1]")
    XCTAssertEqual(privacy.mask("a+b@example.org, b@example.org"), "[EMAIL_1], [EMAIL_2]")
    XCTAssertEqual(privacy.count, 5)
    XCTAssertEqual(privacy.mask("hello world / tokenize / 42 / 2026-05-01"), "hello world / tokenize / 42 / 2026-05-01")
    XCTAssertEqual(privacy.mask("token=abc123456789012345"), "token=[SECRET_1]")
    XCTAssertEqual(privacy.mask("123456"), "[OTP_1]")
  }

  func testSecretPatterns() {
    for secret in ["Bearer abcdef", "Authorization: Basic YWJjZA==", "api_key = value",
      #"{"password":"one two three"}"#, "ghp_0123456789ABCDEF", "sk-proj-123456789abcdef",
      "eyJabcdefgh.abcdef.abcdef", "4111 1111 1111 1111", "+84 903 111 222",
      "otp: 123456", String(repeating: "A", count: 64)] {
      var scanner = PastePrivacy()
      let masked = scanner.mask(secret)
      XCTAssertNotEqual(masked, secret)
      XCTAssertFalse(masked.contains("abcdef"))
      XCTAssertFalse(masked.contains("three"))
      XCTAssertEqual(scanner.count, 1)
    }
  }

  @MainActor private func sample(_ text: String = "") throws -> Data {
    let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 960,
      pixelsHigh: 320, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 960, height: 320).fill()
    (text as NSString).draw(at: .init(x: 30, y: 200),
      withAttributes: [.font: NSFont.systemFont(ofSize: 58), .foregroundColor: NSColor.black])
    return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
  }

  @MainActor func testImageCoordinatesManualMasksAndFlatOutput() throws {
    let data = try sample()
    var scanner = PastePrivacy()
    let png = try scanner.image(data, recognize: { _ in [
      .init(text: "Mail: hello@example.org", bounds: CGRect(x: 0.1, y: 0.7, width: 0.4, height: 0.2)),
      .init(text: "public", bounds: CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.2))
    ] }, extra: [CGRect(x: 0.8, y: 0.1, width: 0.1, height: 0.2)])
    XCTAssertEqual(scanner.count, 1)
    XCTAssertEqual(scanner.mask("hello@example.org"), "[EMAIL_1]")
    let pixels = try XCTUnwrap(NSBitmapImageRep(data: png))
    XCTAssertEqual(pixels.pixelsWide, 960)
    XCTAssertEqual(pixels.pixelsHigh, 320)
    XCTAssertEqual(pixels.colorAt(x: 200, y: 65)?.redComponent, 0)
    XCTAssertEqual(pixels.colorAt(x: 200, y: 65)?.alphaComponent, 1)
    XCTAssertEqual(pixels.colorAt(x: 200, y: 255)?.redComponent, 1)
    XCTAssertEqual(pixels.colorAt(x: 820, y: 255)?.redComponent, 0)
    XCTAssertThrowsError(try scanner.image(Data([0, 1])))
    XCTAssertThrowsError(try scanner.image(data, recognize: { _ in throw CancellationError() }))
  }

  @MainActor func testRealVisionAndNoAlternateClipboardText() async throws {
    let bytes = try sample("alice@example.com")
    let original = Clip(content: "private caption", kind: "image", note: "private note",
      image: bytes, metadataJSON: "private metadata")
    let result = try await PastePrivacy.scan([original])
    XCTAssertGreaterThan(result.count, 0)
    let sanitized = try XCTUnwrap(result.clips.first)
    XCTAssertNil(sanitized.metadataJSON)
    XCTAssertTrue(sanitized.note.isEmpty)
    XCTAssertEqual(sanitized.content, "Image")
    XCTAssertNotEqual(sanitized.image, bytes)
    let png = try XCTUnwrap(sanitized.image)
    let recognized = try await TextRecognition.extract(png)
    XCTAssertFalse(recognized.contains("example.com"))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let store = Store(board: board)
    XCTAssertTrue(store.transferSelection([sanitized], paste: false))
    XCTAssertNil(board.string(forType: .string))
    XCTAssertNil(board.string(forType: .fileURL))
    XCTAssertEqual(board.data(forType: .png), png)
  }

  func testInvalidAndUnscannedItemsAreExcluded() async throws {
    let file = Clip(content: "/tmp/private.pdf", kind: "file")
    let image = Clip(content: "private", kind: "image", image: Data([0]))
    let text = Clip(content: "alice@example.com", kind: "text", note: "secret")
    let result = try await PastePrivacy.scan([file, image, text])
    XCTAssertEqual(result.excluded, [file.id, image.id])
    XCTAssertEqual(result.clips.map(\.content), ["[EMAIL_1]"])
    XCTAssertTrue(result.clips[0].note.isEmpty)
    XCTAssertEqual(result.clips[0].id, text.id)
  }

  @MainActor func testSelectionCancelAndProtectedCollection() throws {
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
    let store = Store(storage: Storage(directory: root), board: board)
    board.setString("untouched", forType: .string)
    let first = Clip(content: "private", kind: "text", folders: ["A"])
    let other = Clip(content: "/tmp/missing", kind: "file")
    let lock = try CollectionLock(password: "testOnly", touchID: false)
    XCTAssertTrue(store.update {
      $0.clips = [first, other]
      $0.folders = ["A"]
      $0.collectionLocks = [$0.folderID("A"): lock]
    })
    XCTAssertFalse(store.reviewPaste([first]))
    store.unlockedFolder = "A"
    XCTAssertTrue(store.reviewPaste([first, other], mode: .text))
    let session = try XCTUnwrap(store.pasteReview)
    XCTAssertEqual(session.selected, [first])
    session.included.insert(other.id)
    session.submit(copyOnly: true)
    XCTAssertEqual(session.error, "preview_file_missing")
    store.relock()
    XCTAssertNil(store.pasteReview)
    XCTAssertFalse(session.isCurrent)
    XCTAssertEqual(board.string(forType: .string), "untouched")
  }

  @MainActor func testRedactedCopyAndRecoveryNeverReintroduceSource() async throws {
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
    let store = Store(storage: Storage(directory: root), board: board)
    let text = Clip(content: "alice@example.com", kind: "text")
    let file = Clip(content: "/tmp/private", kind: "file")
    XCTAssertTrue(store.update { $0.clips = [text, file] })
    let session = PasteReview(store: store, items: [text, file], target: nil)
    store.pasteReview = session
    session.redacted = true
    XCTAssertTrue(session.selected.isEmpty)
    session.result = try await PastePrivacy.scan(session.originals)
    session.begin(session.selected)
    session.finish()
    session.retry([text])
    XCTAssertNotNil(session.attempt)
    session.retry(session.selected)
    XCTAssertNil(session.attempt)
    session.submit(copyOnly: true)
    XCTAssertEqual(board.string(forType: .string), "[EMAIL_1]")
    XCTAssertNil(board.string(forType: .fileURL))
    XCTAssertEqual(store.library.clips, [text, file])
    XCTAssertNil(store.pasteReview)
  }

  @MainActor func testTwoStageDeliveryAndInterruptedRetries() async throws {
    enum Scenario: CaseIterable { case normal, changedBoard, lostFocus, deleted, refused, stopped }
    for scenario in Scenario.allCases {
      let board = NSPasteboard.withUniqueName()
      let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
      defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
      let store = Store(storage: Storage(directory: root), board: board)
      let url = root.appending(path: "example.txt")
      let text = Clip(content: "draft", kind: "text")
      let file = Clip(content: url.path, kind: "file")
      let items = [text, file]
      XCTAssertTrue(store.update { $0.clips = items })
      try Data("test".utf8).write(to: url)
      let session = PasteReview(store: store, items: items, target: nil)
      store.pasteReview = session
      session.begin(items)
      let files = try XCTUnwrap(store.attachmentPayloads(for: ClipboardSelection(items), mode: .chat))
      var sent = 0
      await store.deliverReview(session, revision: board.changeCount, attachments: files,
        delay: .milliseconds(1), valid: { expected in
          PasteAttempt.canContinue(expected: expected, actual: board.changeCount,
            active: sent == 0 || scenario != .lostFocus)
        }, dispatch: {
          sent += 1
          if sent == 1 {
            XCTAssertEqual(board.string(forType: .string), "draft")
            if scenario == .changedBoard { board.clearContents(); board.setString("new", forType: .string) }
            if scenario == .deleted { try? FileManager.default.removeItem(at: url) }
            if scenario == .refused { return false }
          }
          return scenario != .stopped || sent != 2
        })
      session.finish()
      let attempt = try XCTUnwrap(session.attempt)
      XCTAssertEqual(attempt.sentText, scenario != .refused)
      XCTAssertEqual(attempt.sentFiles, scenario == .normal)
      if scenario == .changedBoard { XCTAssertEqual(board.string(forType: .string), "new") }
      if scenario == .normal {
        XCTAssertTrue(attempt.remaining.isEmpty)
        XCTAssertEqual(board.string(forType: .fileURL), url.absoluteString)
      } else if scenario != .refused {
        XCTAssertEqual(attempt.remaining, [file])
        session.retry(attempt.remaining)
        XCTAssertEqual(session.selected, [file])
      }
      session.close()
    }
  }

  @MainActor func testReviewAndReceiptPanelLayout() async throws {
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
    let store = Store(storage: Storage(directory: root), board: board)
    let items = [
      Clip(content: "Lỗi đồng bộ · macOS", kind: "text"),
      Clip(content: "Contact: alice@example.com", kind: "text"),
      Clip(content: "Image", kind: "image", image: try sample("alice@example.com")),
      Clip(content: "/tmp/example.pdf", kind: "file")
    ]
    XCTAssertTrue(store.update { $0.clips = items })
    let review = PasteReview(store: store, items: store.library.clips, target: .current)
    store.pasteReview = review
    defer { review.close() }
    review.present()
    let panel = try XCTUnwrap(review.panel)
    panel.alphaValue = 0
    review.setPrivacy(true)
    for _ in 0..<200 where review.scanning { try await Task.sleep(for: .milliseconds(50)) }
    XCTAssertFalse(review.scanning)
    XCTAssertEqual(review.selected.count, 3)
    for stage in ["preview", "receipt", "retry"] {
      if stage == "receipt" {
        review.begin(review.selected)
        review.attempt?.sentText = true
        review.finish()
      } else if stage == "retry" {
        review.retry(try XCTUnwrap(review.attempt?.remaining))
        XCTAssertEqual(review.selected.count, 1)
        XCTAssertTrue(review.redacted)
      }
      try await Task.sleep(for: .milliseconds(120))
      let view = try XCTUnwrap(panel.contentView)
      XCTAssertEqual(view.bounds.width, stage == "receipt" ? 420 : 540)
      let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: rep)
      let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
      XCTAssertGreaterThan(data.count, 1000)
      if let path = ProcessInfo.processInfo.environment["CLIPFLOW_REVIEW_SNAPSHOTS"] {
        try data.write(to: URL(fileURLWithPath: path).appending(path: stage + ".png"))
      }
    }
    let revision = board.changeCount
    review.close()
    XCTAssertEqual(board.changeCount, revision)
    XCTAssertNil(store.pasteReview)
    XCTAssertNil(panel.contentView)
  }

  @MainActor func testInterruptedMixedPasteRetriesOnlyImageAcrossBoardChange() async throws {
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
    let store = Store(storage: Storage(directory: root), board: board)
    let text = Clip(content: "QA-1407 SECOND", kind: "text")
    let image = Clip(content: "Image", kind: "image", image: try sample())
    XCTAssertTrue(store.update { $0.clips = [text, image] })
    let review = PasteReview(store: store, items: store.library.clips, target: nil, mode: .chat)
    store.pasteReview = review
    defer { review.close() }
    review.selectTarget(.current)
    XCTAssertNil(review.target)
    let media = try XCTUnwrap(store.attachmentPayloads(for: ClipboardSelection(review.selected), mode: .chat))
    review.begin(review.selected)
    var count = 0
    await store.deliverReview(review, revision: board.changeCount, attachments: media,
      delay: .milliseconds(1), valid: { board.changeCount == $0 }) {
        count += 1
        XCTAssertEqual(board.string(forType: .string), text.content)
        board.clearContents()
        board.setString("other copy", forType: .string)
        return true
      }
    review.finish()
    XCTAssertEqual(count, 1)
    XCTAssertEqual(board.string(forType: .string), "other copy")
    let remaining = try XCTUnwrap(review.attempt?.remaining)
    XCTAssertEqual(remaining.map(\.id), [image.id])
    review.retry(remaining)
    XCTAssertEqual(review.selected.map(\.id), [image.id])
    review.begin(review.selected)
    await store.deliverReview(review, revision: board.changeCount, attachments: media,
      valid: { board.changeCount == $0 }) {
        count += 1
        XCTAssertNil(board.string(forType: .string))
        XCTAssertNotNil(board.data(forType: .png))
        return true
      }
    XCTAssertEqual(count, 2)
    XCTAssertEqual(review.attempt?.remaining, [])
  }

  @MainActor func testManualImageMaskSurvivesRetryAndCopy() async throws {
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
    let store = Store(storage: Storage(directory: root), board: board)
    let data = try sample()
    let original = Clip(content: "alternate text", kind: "image", image: data)
    XCTAssertTrue(store.update { $0.clips = [original] })
    let review = PasteReview(store: store, items: store.library.clips, target: nil)
    store.pasteReview = review
    review.result = try await PastePrivacy.scan(review.originals)
    review.redacted = true
    review.extra[original.id] = [CGRect(x: 0, y: 0, width: 0.4, height: 0.4)]
    review.begin(review.selected)
    review.finish()
    review.retry(review.selected)
    review.submit(copyOnly: true)
    let bytes = try XCTUnwrap(board.data(forType: .png))
    let pixels = try XCTUnwrap(NSBitmapImageRep(data: bytes))
    XCTAssertEqual(pixels.colorAt(x: 100, y: 250)?.redComponent, 0)
    XCTAssertEqual(pixels.colorAt(x: 100, y: 40)?.redComponent, 1)
    XCTAssertNil(board.string(forType: .string))
    XCTAssertEqual(store.library.clips.first?.image, data)
  }

  @MainActor func testCancellationAndStaleSelectionCannotOverwriteClipboard() async throws {
    let board = NSPasteboard.withUniqueName()
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
    let store = Store(storage: Storage(directory: root), board: board)
    let items = [Clip(content: "old", kind: "text")]
    XCTAssertTrue(store.update { $0.clips = items })
    let review = PasteReview(store: store, items: items, target: nil)
    store.pasteReview = review
    review.begin(items)
    board.setString("keep", forType: .string)
    let task = Task { @MainActor in
      await store.deliverReview(review, revision: board.changeCount, attachments: [],
        valid: { _ in true }, dispatch: { XCTFail("unexpected paste"); return true })
    }
    task.cancel()
    await task.value
    review.finish()
    XCTAssertTrue(store.update { $0.clips[0].content = "edited" })
    XCTAssertNil(store.pasteReview)
    review.submit(copyOnly: true)
    XCTAssertEqual(board.string(forType: .string), "keep")
  }
}
