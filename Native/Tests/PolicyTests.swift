import XCTest

@testable import ClipFlow

final class PolicyTests: XCTestCase {
  func testIdentityRules() {
    for sample in [
      "079203001234", "079-203-001234", "11010519491231002X", "2345 6789 0124", "123456789018",
      "1101700203450", "S1234567D", "A123456789", "12345678Z", "123-45-6789", "900101-1234567",
      "Hộ chiếu: B12345678", "Số định danh cá nhân: 079 203 001 234",
    ] {
      XCTAssertTrue(Identity.contains(sample), sample)
      XCTAssertEqual(Clip.classify(sample), "text", sample)
    }
    XCTAssertFalse(Clip.sensitive("Order 12345678"))
    XCTAssertFalse(Clip.sensitive("+84 912 345 678"))
    XCTAssertEqual(Clip.classify("+84 912 345 678"), "phone")
    XCTAssertFalse(Clip.sensitive("4111 1111 1111 1112"))
    XCTAssertTrue(Clip.sensitive("4111 1111 1111 1111"))
  }
  func testRetention() {
    var policy = HistoryPolicy()
    policy.limit = 2
    let old = Date(timeIntervalSince1970: 1)
    var data = Library()
    data.clips = [
      Clip(content: "recent", kind: "text"), Clip(content: "expired", kind: "text", date: old),
      Clip(content: "pin", kind: "text", date: old, pinned: true),
      Clip(content: "folder", kind: "text", date: old, folders: ["f"]),
    ]
    policy.prune(&data)
    XCTAssertEqual(data.clips.map(\.content), ["recent", "pin", "folder"])
    policy.pins = false
    policy.collections = false
    policy.prune(&data)
    XCTAssertEqual(data.clips.map(\.content), ["recent"])
  }
  func testDuplicatePreferencePersistsWithoutLosingSelectedMode() throws {
    var policy = HistoryPolicy()
    policy.duplicate = .keepPosition
    let oldData = try JSONEncoder().encode(policy)
    XCTAssertTrue(try JSONDecoder().decode(HistoryPolicy.self, from: oldData).ignoreDuplicates)
    policy.ignoreDuplicates = false
    let data = try JSONEncoder().encode(policy)
    var restored = try JSONDecoder().decode(HistoryPolicy.self, from: data)
    XCTAssertEqual(restored.effectiveDuplicateMode, .createNew)
    restored.effectiveDuplicateMode = .keepPosition
    XCTAssertTrue(restored.ignoreDuplicates)
    XCTAssertEqual(restored.effectiveDuplicateMode, .keepPosition)
    restored.effectiveDuplicateMode = .createNew
    XCTAssertFalse(restored.ignoreDuplicates)
    XCTAssertEqual(restored.effectiveDuplicateMode, .createNew)
  }

  func testDuplicateBringToTopRetainsOriginalClipboardMetadata() throws {
    var library = Library()
    let original = Clip(
      content: "  example  ", kind: "text", source: "Safari",
      date: Date(timeIntervalSince1970: 1), pinned: true, note: "note", folders: ["Work"],
      metadataJSON: #"{"ocrText":"original"}"#)
    library.record(original)
    library.record(Clip(content: "other", kind: "text"))
    let newDate = Date(timeIntervalSince1970: 100)
    library.record(Clip(content: "example", kind: "text", source: "Notes", date: newDate))
    var expected = original
    expected.count += 1
    expected.date = newDate
    XCTAssertEqual(library.clips.count, 2)
    XCTAssertEqual(library.clips.first, expected)
  }

  func testDuplicateDetectionUsesFlutterNormalizedUTF8() {
    var library = Library()
    library.record(Clip(content: "é\r\ntext", kind: "text"))
    library.record(Clip(content: "é\ntext ", kind: "text"))
    library.record(Clip(content: "e\u{301}\ntext", kind: "text"))
    XCTAssertEqual(library.clips.map(\.count), [1, 2])
  }

  func testDuplicateModes() {
    var library = Library()
    library.record(Clip(content: "a", kind: "text"))
    library.record(Clip(content: "b", kind: "text"))
    library.record(Clip(content: " a ", kind: "text"), mode: .keepPosition)
    XCTAssertEqual(library.clips.map(\.count), [1, 2])
    library.record(Clip(content: "a", kind: "text"), mode: .createNew)
    XCTAssertEqual(library.clips.count, 3)
  }
}

extension PolicyTests {
  func testApplicationExclusionsIgnoreBlankAndDuplicateEntries() {
    let names = " , Safari, safari , , 1Password "
    XCTAssertEqual(ExcludedApplications.names(names), ["Safari", "1Password"])
    XCTAssertTrue(ExcludedApplications.matches("Safari Technology Preview", exclusions: names))
    XCTAssertFalse(ExcludedApplications.matches("Finder", exclusions: names))
    XCTAssertFalse(ExcludedApplications.matches("Finder", exclusions: " , "))
  }
}

extension PolicyTests {
  func testCleanupUsesDatesAndCountsSharedImagesOnce() {
    var policy = HistoryPolicy()
    policy.storageMB = 1
    policy.limit = 2
    let now = Date()
    let image = Data(repeating: 4, count: 750_000)
    let newer = Clip(content: "newer", kind: "image", date: now, image: image)
    let older = Clip(
      content: "older", kind: "image", date: now.addingTimeInterval(-60), image: image)
    let oldest = Clip(content: "oldest", kind: "text", date: now.addingTimeInterval(-120))
    var library = Library()
    library.clips = [oldest, newer, older]
    XCTAssertLessThan(library.estimatedBytes, 1_048_576)
    policy.prune(&library, now: now)
    XCTAssertEqual(library.clips.map(\.id), [newer.id, older.id])
  }

  @MainActor func testStartupCleanupAndExplicitClearPreserveVault() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let now = Date()
    let storage = Storage(directory: root)
    var seed = Library()
    let privateID = UUID().uuidString
    seed.privateIDs = [privateID]
    seed.vault = Data([1, 2, 3])
    seed.folders = ["Work"]
    let old = now.addingTimeInterval(-4000 * 86_400)
    let expired = Clip(content: "expired", kind: "image", date: old, image: Data([8, 9]))
    let pinned = Clip(content: "pin", kind: "text", pinned: true)
    let filed = Clip(content: "filed", kind: "text", folders: ["Work"])
    seed.clips = [pinned, filed, expired]
    try storage.save(&seed)
    let staleName = try XCTUnwrap(seed.clips.last?.imageKey)
    let stale = storage.images.appendingPathComponent(staleName)
    XCTAssertTrue(FileManager.default.fileExists(atPath: stale.path))
    let store = Store(storage: storage, board: board)
    let cleanupClock = now.addingTimeInterval(Double(max(1, store.policy.days)) * 86_400 - 60)
    if store.policy.days > 0 {
      try store.loadHistory(now: cleanupClock)
      XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path))
    } else {
      try store.loadHistory(now: now)
    }
    store.selected = filed.id
    XCTAssertTrue(store.clearHistory(.unpinned))
    XCTAssertEqual(store.library.clips, [pinned])
    XCTAssertNil(store.selected)
    XCTAssertTrue(store.clearHistory(.all))
    let saved = try storage.load()
    XCTAssertTrue(saved.clips.isEmpty)
    XCTAssertEqual(saved.folders, seed.folders)
    XCTAssertEqual(saved.vault, seed.vault)
    XCTAssertEqual(saved.privateIDs, seed.privateIDs)
  }
}
