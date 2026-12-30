import SwiftUI
import XCTest

@testable import ClipFlow

final class ItemActionTests: XCTestCase {
  @MainActor func withStore(_ body: (Store, NSPasteboard, Storage) async throws -> Void)
    async throws
  {
    let board = NSPasteboard.withUniqueName()
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let storage = Storage(directory: dir)
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: dir)
    }
    try await body(Store(storage: storage, board: board), board, storage)
  }
  @MainActor func testHostedMenus() async throws {
    guard #available(macOS 14.4, *) else { throw XCTSkip("NSHostingMenu needs macOS 14.4") }
    try await withStore { store, _, _ in
      let web = Clip(content: "https://example.com?utm_source=test", kind: "url")
      let file = Clip(content: "/tmp/test.txt", kind: "file")
      let color = Clip(content: "#00FF00", kind: "color")
      let image = Clip(
        content: "Image", kind: "image",
        image: NSImage(systemSymbolName: "star", accessibilityDescription: nil)?.tiffRepresentation)
      XCTAssertTrue(store.update { $0.clips = [web, file, color, image] })
      var pasted: Clip?
      for item in [web, file, color, image] {
        let menu = NSHostingMenu(
          rootView: Actions(store: store, item: item, finish: { pasted = $0 }).environment(
            \.locale, Locale(identifier: "en")))
        menu.update()
        try await Task.sleep(for: .milliseconds(70))
        let names = menu.items.map(\.title)
        for name in ["Copy & Paste", "Edit", "Add note", "Delete", "Preview"] {
          XCTAssertTrue(names.contains(name), name)
        }
        XCTAssertEqual(names.contains("Text conversion"), item.kind == "url")
        XCTAssertEqual(names.contains("Convert color code"), item.kind == "color")
        XCTAssertEqual(names.contains("Extract Text (OCR)"), item.kind == "image")
        XCTAssertEqual(names.contains("Link Cleaner"), item.kind == "url")
        if item.kind == "file" {
          let index = try XCTUnwrap(names.firstIndex(of: "Paste as Plain Text"))
          menu.performActionForItem(at: index)
          XCTAssertEqual(pasted?.content, file.content)
          XCTAssertEqual(pasted?.kind, "text")
          XCTAssertEqual(pasted?.id, file.id)
        } else if item.kind == "image" {
          let index = try XCTUnwrap(names.firstIndex(of: "Edit"))
          menu.performActionForItem(at: index)
          XCTAssertEqual(store.itemRequest?.itemID, image.id)
          XCTAssertEqual(store.itemRequest?.mode, .edit)
        }
      }
    }
  }
  @MainActor func testCollectionActionWithoutCollections() async throws {
    guard #available(macOS 14.4, *) else { throw XCTSkip("NSHostingMenu needs macOS 14.4") }
    try await withStore { store, _, _ in
      let item = Clip(content: "example", kind: "text")
      XCTAssertTrue(store.update { $0.clips = [item] })
      for quick in [false, true] {
        let finish: ((Clip?) -> Void)? = quick ? { _ in } : nil
        let menu = NSHostingMenu(
          rootView: Actions(store: store, item: item, finish: finish).environment(
            \.locale, Locale(identifier: "en")))
        menu.update()
        try await Task.sleep(for: .milliseconds(70))
        let index = try XCTUnwrap(
          menu.items.firstIndex {
            $0.title == AppLanguage.text("add_to_collection", language: "en")
          })
        menu.performActionForItem(at: index)
        if quick {
          XCTAssertEqual(store.notice, AppLanguage.text("no_collections"))
          XCTAssertFalse(store.creatingCollection)
        } else {
          XCTAssertTrue(store.creatingCollection)
          store.creatingCollection = false
        }
      }
    }
  }

  @MainActor func testCopyingFilesOffersFileURLsAndOriginalText() async throws {
    try await withStore { store, board, _ in
      let original = "/tmp/Test one.txt\nfile:///tmp/Test%20two.txt"
      let item = Clip(content: original, kind: "file")
      XCTAssertTrue(store.copy(item))
      let objects =
        board.readObjects(
          forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
      XCTAssertEqual(objects?.map(\.path), ["/tmp/Test one.txt", "/tmp/Test two.txt"])
      XCTAssertEqual(board.string(forType: .string), original)

      let mixed = original + "\n" + #"C:\temp\third.txt"#
      XCTAssertTrue(store.copy(Clip(content: mixed, kind: "file")))
      XCTAssertEqual(board.string(forType: .string), mixed)
      XCTAssertFalse(board.types?.contains(.fileURL) == true)
    }
  }

  @MainActor func testTransformAndCopy() async throws {
    try await withStore { store, board, storage in
      let original = Clip(content: "Hello Việt Nam", kind: "text", pinned: true, note: "note")
      XCTAssertTrue(store.update { $0.record(original) })
      XCTAssertTrue(store.copyResult(Transform.uppercase.apply(original.content)))
      XCTAssertEqual(board.string(forType: .string), "HELLO VIỆT NAM")
      let history = try storage.load()
      XCTAssertEqual(history.clips.last, original)
      XCTAssertEqual(history.clips.first?.content, "HELLO VIỆT NAM")
      XCTAssertFalse(store.copyResult(Transform.prettyJSON.apply("not json")))
      XCTAssertEqual(board.string(forType: .string), "HELLO VIỆT NAM")
      XCTAssertEqual(try storage.load().clips, history.clips)
      XCTAssertEqual(
        Clip(content: "See https://example.com/doc for more", kind: "text").openable?.host,
        "example.com")
      XCTAssertNil(Clip(content: "Image", kind: "image").plainCopy)
    }
  }
  @MainActor func testTranslatedTextCanBeCopiedAndSavedAsANewItem() async throws {
    try await withStore { store, board, storage in
      let original = Clip(content: "Bonjour", kind: "text")
      XCTAssertTrue(store.update { $0.clips = [original] })
      let revision = store.clipboardRevision
      let translated = try Translation.parse(Data(#"[[["Xin chào","Bonjour"]]]"#.utf8))
      XCTAssertTrue(store.copyResult(translated, notice: "translate_success"))
      XCTAssertNotEqual(store.clipboardRevision, revision)
      XCTAssertEqual(board.string(forType: .string), translated)
      XCTAssertEqual(try storage.load().clips.map(\.content), [translated, original.content])
      XCTAssertEqual(store.notice, AppLanguage.text("translate_success"))
    }
  }

  @MainActor func testNoteDebounceAndClose() async throws {
    try await withStore { store, _, storage in
      let item = Clip(content: "sample", kind: "text")
      XCTAssertTrue(store.update { $0.record(item) })
      let note = NoteDraft(item)
      note.change("incomplete", store: store)
      note.change("first", store: store)
      XCTAssertEqual(store.library.clips.first?.note, "")
      for _ in 0..<60 where store.library.clips.first?.note != "first" {
        try await Task.sleep(for: .milliseconds(10))
      }
      XCTAssertEqual(try storage.load().clips.first?.note, "first")
      note.change("  cuối \n", store: store)
      XCTAssertTrue(note.flush(store))
      XCTAssertEqual(try storage.load().clips.first?.note, "cuối")
      XCTAssertFalse(store.saveEdit(item, note: "stale"))
      let fresh = try XCTUnwrap(store.library.clips.first)
      XCTAssertTrue(store.saveEdit(fresh, note: "From detail"))
      note.change("conflicting draft", store: store)
      XCTAssertFalse(note.flush(store))
      XCTAssertEqual(store.library.clips.first?.note, "From detail")
      note.reload(store)
      XCTAssertEqual(note.value, "From detail")
      XCTAssertFalse(note.failed)
      note.change("", store: store)
      XCTAssertTrue(note.flush(store))
      XCTAssertEqual(try storage.load().clips.first?.note, "")
    }
  }

  @MainActor func testMultilineNoteBindingAutosavesIndependentlyOfClipboardContent() async throws {
    try await withStore { store, _, storage in
      let item = Clip(content: "Clipboard content", kind: "text")
      XCTAssertTrue(store.update { $0.record(item) })
      let note = NoteDraft(item)
      let input = note.binding(store: store)
      let text = (1...24).map { "Ghi chú dòng \($0)" }.joined(separator: "\n")
      input.wrappedValue = String(text.prefix(30))
      input.wrappedValue = text
      XCTAssertTrue(store.saveEdit(item, content: "Edited clipboard content"))

      for _ in 0..<100 where store.library.clips.first?.note != text {
        try await Task.sleep(for: .milliseconds(10))
      }
      let saved = try XCTUnwrap(try storage.load().clips.first)
      XCTAssertEqual(saved.note, text)
      XCTAssertEqual(saved.content, "Edited clipboard content")
      XCTAssertTrue(store.saveEdit(saved, note: "Note edited in another window"))
      note.acceptSavedNote(try XCTUnwrap(store.library.clips.first))
      XCTAssertEqual(input.wrappedValue, "Note edited in another window")
    }
  }

  @MainActor func testImageAndColorEdits() async throws {
    try await withStore { store, _, storage in
      let color = Clip(content: "#ff0000", kind: "color")
      let input = try XCTUnwrap(
        NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?.tiffRepresentation)
      var photo = Clip(content: "Image", kind: "image", note: "keep", image: input)
      photo.cacheOCR("outdated")
      XCTAssertTrue(store.update { $0.clips = [color, photo] })
      XCTAssertFalse(store.saveEdit(color, content: "invalid"))
      XCTAssertTrue(store.saveEdit(color, content: "rgb(0, 0, 0)"))
      XCTAssertFalse(store.saveEdit(color, content: "#00ff00"))
      XCTAssertTrue(store.saveEdit(photo, image: input))
      XCTAssertEqual(try storage.load().clips.last?.ocrText, "outdated")
      let rotated = try XCTUnwrap(Picture.rotate(input, turns: 1))
      XCTAssertTrue(store.saveEdit(photo, image: rotated))
      let saved = try XCTUnwrap(storage.load().clips.last)
      XCTAssertEqual(saved.image, rotated)
      XCTAssertNil(saved.ocrText)
      XCTAssertEqual(saved.note, "keep")
      XCTAssertFalse(store.saveEdit(photo, image: input))
    }
  }
  func testProgrammingLanguages() {
    for (language, sample) in [
      "Dart": "import 'package:flutter/widgets.dart';",
      "TypeScript": "interface Person {name: string;}", "JavaScript": "const answer = 42;",
      "Swift": "import SwiftUI\nstruct Home: View {}", "Python": "def hello():\n    print(1)",
      "Kotlin": "fun main() {}", "Java": "public class Test {}", "C/C++": "#include <stdio.h>",
      "SQL": "select * from tests", "Shell": "#!/bin/bash", "HTML": "<div>Hello</div>",
      "CSS": ".body {color: blue;}",
    ] {
      XCTAssertEqual(CodeLanguage.detect(sample), language)
      XCTAssertEqual(Clip.classify(sample), "code", sample)
    }
  }
}

extension ItemActionTests {
  func testDirectImagePreview() throws {
    for link in [
      "https://example.com/abc.PNG?q=10", "https://picsum.photos/300",
      "https://images.unsplash.com/photo-abc",
    ] {
      XCTAssertTrue(try XCTUnwrap(URL(string: link)).isImageLink)
      XCTAssertTrue(
        try XCTUnwrap(AgentQuery("Tìm link ảnh")).matches(Clip(content: link, kind: "url")))
    }
    for link in [
      "https://example.com/?q=img.png", "file:///tmp/not-remote.jpg",
      "https://example.com/index.html",
    ] {
      XCTAssertFalse(try XCTUnwrap(URL(string: link)).isImageLink)
    }
    let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appending(
        path: "Assets.xcassets/AppIcon.appiconset/app_icon_1024.png")
    let bytes = try Data(contentsOf: path)
    let info = try XCTUnwrap(NetworkPicture(bytes))
    XCTAssertEqual(info.width, 1024)
    XCTAssertEqual(info.height, 1024)
    XCTAssertEqual(info.thumbnail.width, 640)
    XCTAssertEqual(info.size, bytes.count)
    XCTAssertNil(NetworkPicture(Data("not image".utf8)))
  }
}

extension ItemActionTests {
  func testNativeShareKeepsExistingFilesAndFallsBackToText() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let existing = directory.appending(path: "share.txt")
    try Data("share".utf8).write(to: existing)
    let missing = directory.appending(path: "gone.txt")
    let list = Clip(content: missing.path + "\n" + existing.path, kind: "file")
    guard case .files(let urls) = ClipSharePayload(list) else {
      return XCTFail("Expected a typed file share")
    }
    XCTAssertEqual(urls, [existing])
    guard case .text(let value) = ClipSharePayload(Clip(content: missing.path, kind: "file"))
    else { return XCTFail("Expected the missing path as text") }
    XCTAssertEqual(value, missing.path)
    XCTAssertNil(ClipSharePayload(Clip(content: " \n", kind: "text")))
    XCTAssertNil(ClipSharePayload(Clip(content: "Image", kind: "image")))
    guard
      case .url(let url) = ClipSharePayload(
        Clip(content: "https://example.org/a.png", kind: "image"))
    else { return XCTFail("Expected a remote image URL") }
    XCTAssertEqual(url.host, "example.org")
  }
}

extension ItemActionTests {
  @MainActor func testDetailActionsExposeEditPinAndFinder() async throws {
    guard #available(macOS 14.4, *) else { throw XCTSkip("NSHostingMenu needs macOS 14.4") }
    try await withStore { store, _, _ in
      let file = Clip(content: "/tmp", kind: "file")
      XCTAssertTrue(store.update { $0.clips = [file] })
      let menu = NSHostingMenu(
        rootView: DetailQuickActions(store: store, item: file, translate: {})
          .environment(\.locale, Locale(identifier: "en")))
      menu.update()
      try await Task.sleep(for: .milliseconds(70))
      let finder = menu.items.first {
        $0.title == AppLanguage.text("show_in_folder", language: "en")
      }
      XCTAssertNotNil(finder)
      let edit = try XCTUnwrap(
        menu.items.firstIndex {
          $0.title == AppLanguage.text("edit_clipboard", language: "en")
        })
      menu.performActionForItem(at: edit)
      XCTAssertEqual(store.itemRequest?.itemID, file.id)
      XCTAssertEqual(store.itemRequest?.mode, .edit)
      let pin = try XCTUnwrap(
        menu.items.firstIndex {
          $0.title == AppLanguage.text("pin", language: "en")
        })
      menu.performActionForItem(at: pin)
      XCTAssertTrue(store.library.clips.first?.pinned == true)
    }
  }
}
