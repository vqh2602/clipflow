import XCTest

@testable import ClipFlow

final class ClipTests: XCTestCase {
  func testReimportSkipsPrivateItems() throws {
    let item = Clip(content: "example", kind: "text")
    var library = Library()
    library.record(item)
    library.removeForVault(item.id)
    XCTAssertTrue(library.clips.isEmpty)
    let restored = try PropertyListDecoder().decode(
      Library.self, from: PropertyListEncoder().encode(library))
    XCTAssertTrue(restored.importable([item]).isEmpty)
  }
  func testImageStorage() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let storage = Storage(directory: dir)
    var library = Library()
    let bytes = Data(repeating: 42, count: 2048)
    library.record(Clip(content: "Image", kind: "image", image: bytes))
    try storage.save(&library)
    XCTAssertEqual(try storage.load().clips.first?.image, bytes)
    XCTAssertLessThan(try Data(contentsOf: storage.file).count, bytes.count)
    library.clips.removeAll()
    try storage.save(&library)
    XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: storage.images.path).isEmpty)
  }
  func testVault() throws {
    let salt = Data(repeating: 8, count: 16)
    let key = try VaultCipher.derive("test password", salt: salt)
    let data = try VaultCipher.seal([Clip(content: "private sample", kind: "text")], key: key)
    XCTAssertEqual(try VaultCipher.open(data, key: key).first?.content, "private sample")
    XCTAssertThrowsError(
      try VaultCipher.open(data, key: VaultCipher.derive("another password", salt: salt)))
  }
  func testDuplicate() throws {
    var library = Library()
    library.record(Clip(content: "A", kind: "text", pinned: true, note: "n", folders: ["f"]))
    library.record(Clip(content: "A", kind: "text"))
    XCTAssertEqual(library.clips.count, 1)
    XCTAssertEqual(library.clips.first?.count, 2)
    XCTAssertTrue(library.clips[0].pinned)
    XCTAssertEqual(library.clips[0].folders, ["f"])
    XCTAssertEqual(
      try PropertyListDecoder().decode(Library.self, from: PropertyListEncoder().encode(library))
        .clips, library.clips)
  }
  func testSearch() {
    let clip = Clip(content: "hello", kind: "text", source: "Safari", pinned: true, note: "work")
    XCTAssertTrue(clip.matches("type:text app:saf note:work is:pinned hello"))
    XCTAssertFalse(clip.matches("type:url"))
  }
  func testDisplayedFilePathUsesOriginalFirstPath() {
    let local = Clip(content: "file:///tmp/Missing%20File.txt\n/tmp/report.txt", kind: "file")
    XCTAssertEqual(local.displayedFilePath, "/tmp/Missing File.txt")
    let foreign = Clip(content: #"C:\Users\demo\report.txt"#, kind: "file")
    XCTAssertEqual(foreign.displayedFilePath, foreign.content)
    XCTAssertNil(Clip(content: "unrelated", kind: "text").displayedFilePath)
  }

  func testFlutterEmojiEmailAndFileClassification() {
    for input in ["↟", "■", "❤️ 👍🏽 👨‍👩‍👧‍👦 🇻🇳 1️⃣"] {
      XCTAssertEqual(Clip.classify(input), "emoji", input)
    }
    XCTAssertEqual(Clip.classify("9 👍"), "text")
    XCTAssertEqual(Clip.classify("person+work@example.com"), "email")
    XCTAssertEqual(Clip.classify("x@y.c"), "text")
    XCTAssertEqual(Clip.classify("x@y.c0m"), "text")
    let mixed = "/tmp/report.txt\r\n \r\n  " + #"\\server\share\receipt.pdf"#
    XCTAssertEqual(Clip.classify(mixed), "file")
    let item = Clip(content: mixed, kind: "file")
    XCTAssertEqual(item.fileURLs.map(\.path), ["/tmp/report.txt"])
    XCTAssertTrue(item.pasteboardFileURLs.isEmpty)
    XCTAssertEqual(Clip.classify("/"), "text")
  }

  func testFlutterJSONTransforms() {
    let input = #"{"z":1,"a":[{},[],{"b":1e3,"a":"\u00e9\/"}],"\u007a":3}"#
    XCTAssertEqual(
      Transform.minifyJSON.apply(input), #"{"z":3,"a":[{},[],{"b":1000.0,"a":"é/"}]}"#)
    XCTAssertEqual(
      Transform.prettyJSON.apply(#"{"z":1,"a":[true,null]}"#),
      """
      {
        "z": 1,
        "a": [
          true,
          null
        ]
      }
      """)
    XCTAssertEqual(
      Transform.minifyJSON.apply("[-0,-0.0,1e-6,1e-7,1e21,9223372036854775808]"),
      "[0,-0.0,0.000001,1e-7,1e+21,9223372036854776000.0]")
    for malformed in ["[1,]", "{\"k\":01}", "true null", "1e999", "\"\\q\""] {
      XCTAssertNil(Transform.minifyJSON.apply(malformed), malformed)
    }
  }

  func testFlutterLineAndBase64Transforms() {
    XCTAssertEqual(Transform.sortLines.apply("b\r\na\r\n"), "\na\r\nb\r")
    XCTAssertEqual(Transform.sortLines.apply("\u{E000}\n😀"), "😀\n\u{E000}")
    let distinct = "é\ne\u{301}\né\n"
    XCTAssertEqual(
      Array(Transform.uniqueLines.apply(distinct)!.utf8), Array("é\ne\u{301}\n".utf8))
    XCTAssertEqual(Transform.uniqueLines.apply("same\r\nsame\r\n"), "same\r\n")
    XCTAssertEqual(Transform.decodeBase64.apply("YQ%3D%3D"), "a")
    XCTAssertEqual(Transform.decodeBase64.apply("YQ"), "a")
    XCTAssertNil(Transform.decodeBase64.apply("YQ="))
  }

  func testTools() {
    XCTAssertEqual(
      Transform.cleanLink.apply("https://example.org/?x=2&utm_source=test#abc"),
      "https://example.org/?x=2#abc")
    XCTAssertEqual(
      Transform.decodeBase64.apply(Transform.encodeBase64.apply("Tiếng Việt")!), "Tiếng Việt")
    XCTAssertNil(Transform.prettyJSON.apply("invalid"))
    XCTAssertEqual(Clip.classify("[123]"), "json")
    XCTAssertTrue(Clip.sensitive("123456"))
    XCTAssertTrue(Clip.sensitive("4111 1111 1111 1111"))
  }
}

extension ClipTests {
  func testFlutterPhoneFormats() {
    for value in [
      "+1 (202) 555-0123 ext. 45", "tel:+44 20 7946 0958;ext=42", "0044 20 7946 0958",
      "+33 6 12 34 56 78", "+55 (11) 91234-5678", "+971 50 123 4567", "(202) 555-0123",
      "020 7946 0958", "06 12 34 56 78", "98765 43210", "8123 4567", "＋８１ ９０－１２３４－５６７８",
    ] {
      XCTAssertEqual(Clip.classify(value), "phone", value)
    }
    for value in ["2026-08-25", "+999 123456789", "123-45-6789", "020 (7946 0958"] {
      XCTAssertEqual(Clip.classify(value), "text", value)
    }
  }
}

extension ClipTests {
  func testNationalDialingPrefixTransformation() {
    XCTAssertTrue(PhoneClassifier.matches("0343 15 555 1212"))
    XCTAssertTrue(PhoneClassifier.matches("+54 9 343 555 1212"))
  }
}
