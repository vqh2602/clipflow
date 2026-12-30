import XCTest

@testable import ClipFlow

final class ArchiveTests: XCTestCase {
  func testRoundTrip() throws {
    let secret = "mật khẩu sample"
    var library = Library()
    library.vault = Data("protected".utf8)
    library.folders = ["Ví dụ"]
    library.clips = [
      Clip(content: "Xin chào", kind: "text", pinned: true, note: "note", folders: library.folders),
      Clip(content: "Image", kind: "image", image: Data([1, 2, 3])),
    ]
    for include in [true, false] {
      let archive = ClipArchive(
        settings: ["monitoringEnabled": true, "language": "vi"], library: include ? library : nil)
      let data = try archive.encode(password: secret)
      XCTAssertNil(data.range(of: Data("Xin chào".utf8)))
      XCTAssertNil(data.range(of: Data("protected".utf8)))
      let decoded = try ClipArchive.decode(data, password: secret)
      XCTAssertEqual(decoded.settings["language"] as? String, "vi")
      XCTAssertNil(decoded.library?.vault)
      XCTAssertEqual(decoded.library?.clips.count, include ? 2 : nil)
      if include {
        let text = try XCTUnwrap(decoded.library?.clips.first { $0.kind == "text" })
        XCTAssertEqual(text.folders, library.folders)
        XCTAssertTrue(text.pinned)
        XCTAssertEqual(decoded.library?.clips.first { $0.kind == "image" }?.image, Data([1, 2, 3]))
      }
      XCTAssertThrowsError(try ClipArchive.decode(data, password: "wrong"))
      var changed = data
      changed[48] ^= 1
      XCTAssertThrowsError(try ClipArchive.decode(changed, password: secret))
    }
  }
}

extension ArchiveTests {
  func testCollectionSortOrderSurvivesArchiveAndRename() throws {
    var source = Library()
    source.includeImportedCollection("Zulu", id: "z", sortOrder: 1)
    source.includeImportedCollection("Alpha", id: "a", sortOrder: 3)
    source.includeImportedCollection("Middle", id: "m", sortOrder: 2)
    let data = try ClipArchive.history(source)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? Packet)
    let rows = try XCTUnwrap(json["collections"] as? [Packet])
    XCTAssertEqual(rows.compactMap { $0["sort_order"] as? Int }, [1, 2, 3])
    XCTAssertNotNil(rows.first?["created_at"])
    let recovered = try ClipArchive.parse(data)
    var destination = Library()
    destination.mergeImportedHistory(recovered)
    XCTAssertEqual(destination.orderedFolders, ["Zulu", "Middle", "Alpha"])
    destination.changeFolder("Middle", to: "Beta")
    XCTAssertEqual(destination.orderedFolders, ["Zulu", "Beta", "Alpha"])
    XCTAssertEqual(destination.folderSortOrder("Beta"), 2)
  }

  func testHistoryMergeKeepsCollectionIDsAndDoesNotOverwriteExistingItems() throws {
    var original = Library()
    original.includeImportedCollection("Work", id: "original-work")
    original.includeImportedCollection("Pinned", id: "already-used")
    original.clips = [Clip(id: "existing", content: "current", kind: "text")]
    original.privateIDs = ["vault-item"]

    var incoming = Library()
    incoming.includeImportedCollection("Work", id: "alternate-work")
    incoming.includeImportedCollection("Clips", id: "flutter-collection")
    incoming.includeImportedCollection("Imported", id: "already-used")
    incoming.clips = [
      Clip(id: "existing", content: "older", kind: "text"),
      Clip(id: "vault-item", content: "private", kind: "text"),
      Clip(id: "added", content: "saved", kind: "text", folders: ["Work", "Clips", "Imported"]),
    ]
    let restored = try ClipArchive.parse(ClipArchive.history(incoming))
    XCTAssertEqual(restored.folderID("Clips"), "flutter-collection")
    XCTAssertEqual(original.mergeImportedHistory(restored), 1)
    XCTAssertEqual(original.folderID("Work"), "original-work")
    XCTAssertEqual(original.folderID("Clips"), "flutter-collection")
    XCTAssertNotEqual(original.folderID("Imported"), "already-used")
    XCTAssertEqual(original.clips.first(where: { $0.id == "existing" })?.content, "current")
    XCTAssertEqual(
      original.clips.first(where: { $0.id == "added" })?.folders, ["Work", "Clips", "Imported"])
    XCTAssertEqual(original.mergeImportedHistory(restored), 0)
  }

  func testFlutterArchive() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
      "Fixtures/dart.clipflow")
    let archive = try ClipArchive.decode(Data(contentsOf: url), password: "test-clipflow")
    XCTAssertEqual(archive.settings["deviceDisplayName"] as? String, "Fixture")
    let item = try XCTUnwrap(archive.library?.clips.first)
    XCTAssertEqual(item.content, "Dữ liệu Dart")
    XCTAssertTrue(item.pinned)
    XCTAssertEqual(item.folders, ["Folder"])
    XCTAssertEqual(item.date.timeIntervalSince1970, 1_710_000_000)
  }
}

extension ArchiveTests {
  func testBackupContentTypes() {
    XCTAssertEqual(
      BackupSettings.allowedTypes(["allowedTypes": ["text", "unknown"]]), ["text", "emoji", "jwt"])
    XCTAssertEqual(BackupSettings.allowedTypes(["allowedTypes": [], "contentTypesVersion": 2]), [])
  }
}
