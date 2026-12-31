import AppKit
import SwiftUI
import XCTest

@testable import ClipFlow

final class HistoryUITests: XCTestCase {
  @MainActor func testClipboardTextContrastInBothThemes() throws {
    func luminance(_ color: Color) throws -> Double {
      let srgb = try XCTUnwrap(NSColor(color).usingColorSpace(.sRGB))
      func linear(_ component: CGFloat) -> Double {
        let value = Double(component)
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * linear(srgb.redComponent) + 0.7152 * linear(srgb.greenComponent)
        + 0.0722 * linear(srgb.blueComponent)
    }

    func verify(_ text: Color, on background: Color, _ name: String) throws {
      let foreground = try luminance(text)
      let surface = try luminance(background)
      XCTAssertGreaterThanOrEqual(
        (max(foreground, surface) + 0.05) / (min(foreground, surface) + 0.05), 4.5, name)
    }

    for scheme in [ColorScheme.light, .dark] {
      let colors = ClipboardColors(scheme: scheme)
      for text in [colors.text, colors.secondaryText, colors.link] {
        try verify(text, on: colors.panel, "Panel, \(scheme)")
        try verify(text, on: colors.card, "Card, \(scheme)")
        for (name, _) in Palette.colors {
          let surface = try XCTUnwrap(NSColor(colors.card).usingColorSpace(.sRGB))
          let accent = try XCTUnwrap(NSColor(Palette.color(name)).usingColorSpace(.sRGB))
          let selected = try XCTUnwrap(surface.blended(withFraction: 0.10, of: accent))
          try verify(text, on: Color(nsColor: selected), "Selected card, \(scheme), \(name)")
        }
      }
    }

    // Simulate even an untinted backdrop after blur, including both extremes
    // of a black/white pattern and its blended midpoint.
    let glass = GlassStyle(mode: .liquid, transparency: 1)
    for scheme in [ColorScheme.light, .dark] {
      let colors = ClipboardColors(scheme: scheme, onGlass: true)
      let panel = try XCTUnwrap(NSColor(colors.panel).usingColorSpace(.sRGB))
      let card = try XCTUnwrap(NSColor(colors.card).usingColorSpace(.sRGB))
      for level in [0.0, 0.5, 1.0] {
        let backdrop = NSColor(srgbRed: level, green: level, blue: level, alpha: 1)
        let base = try XCTUnwrap(backdrop.blended(withFraction: glass.paneOpacity(reading: false), of: panel))
        let surface = try XCTUnwrap(base.blended(withFraction: glass.cardOpacity(in: scheme), of: card))
        for text in [colors.text, colors.secondaryText, colors.link] {
          try verify(text, on: Color(nsColor: surface), "Liquid glass, \(scheme), \(level)")
        }
      }
    }

    for (name, _) in Palette.colors {
      let accent = Palette.accent(name)
      try verify(accent.foreground, on: accent.background, name)
    }
    for kind in HistoryPolicy.kinds {
      let badge = ClipboardColors.badge(for: kind)
      try verify(badge.foreground, on: badge.background, kind)
    }
  }

  @MainActor func testPanelAppearanceMatchesTheAppTheme() {
    XCTAssertEqual(Appearance.nativeAppearance(Appearance.preferredScheme("light"))?.name, .aqua)
    XCTAssertEqual(Appearance.nativeAppearance(Appearance.preferredScheme("dark"))?.name, .darkAqua)
    XCTAssertNil(Appearance.nativeAppearance(Appearance.preferredScheme("system")))
  }

  func testLanguages() {
    for code in AppLanguage.names.keys {
      for key in [
        "copy", "onboarding_title_5", "open_quick_panel", "paste_keyboard_permission",
        "paste_destination_missing", "paste_permissions_scoped_hint", "paste_manual_fallback",
      ] {
        XCTAssertNotEqual(AppLanguage.text(key, language: code), key, code)
      }
    }
    XCTAssertEqual(AppLanguage.text("Copy", language: "vi"), "Sao chép")
  }
  func testSearchSuggestionsPreserveTextAtTheCaret() {
    let afterText = SyntaxField.inserting("note:", into: "hoa don", at: 7)
    XCTAssertEqual(afterText.text, "hoa don note:")
    XCTAssertEqual(afterText.cursor, 13)
    let between = SyntaxField.inserting("type:", into: "📎 ty pinned", at: 5)
    XCTAssertEqual(between.text, "📎 type: pinned")
    XCTAssertEqual(between.cursor, 8)
    let app = SyntaxField.inserting(#"app:"Safari""#, into: "app:saf type:url", at: 7)
    XCTAssertEqual(app.text, #"app:"Safari" type:url"#)
    XCTAssertEqual(app.cursor, 12)
  }

  @MainActor func testWindowPrivacyAppliesOnAttachmentAndRestoresSharingMode() throws {
    let first = SharingModeTestWindow()
    first.sharingType = .readWrite
    let second = SharingModeTestWindow()
    second.sharingType = .readOnly
    let firstContent = try XCTUnwrap(first.contentView)
    let secondContent = try XCTUnwrap(second.contentView)
    let view = WindowPrivacyView()
    view.hiddenFromSharing = true
    firstContent.addSubview(view)
    XCTAssertEqual(first.sharingType, .none)

    let overlapping = WindowPrivacyView()
    firstContent.addSubview(overlapping)
    XCTAssertEqual(first.sharingType, .none)
    secondContent.addSubview(view)
    XCTAssertEqual(first.sharingType, .readWrite)
    XCTAssertEqual(second.sharingType, .none)
    view.hiddenFromSharing = false
    XCTAssertEqual(second.sharingType, .readOnly)
    overlapping.removeFromSuperview()
    XCTAssertEqual(first.sharingType, .readWrite)
    view.hiddenFromSharing = true
    view.removeFromSuperview()
    XCTAssertEqual(second.sharingType, .readOnly)
  }

  func testHistoryFilters() throws {
    var clip = Clip(content: "https://docs.example.com/page", kind: "url")
    clip.source = "Web Browser"
    clip.date = try XCTUnwrap(HistorySearch.date("2025-02-28"))
    clip.folders = ["Daily work"]
    clip.note = "Mẫu trả lời"
    XCTAssertTrue(
      HistorySearch(
        #"app:"Web Browser" folder:"Daily work" note:"trả lời" host:example.com after:2025-02-28 before:2025-03-01 type:text type:url"#
      ).matches(clip))
    for query in ["before:2025-02-28", "host:ample.com", "type:image", "is:pinned", "note:missing"]
    {
      XCTAssertFalse(HistorySearch(query).matches(clip), query)
    }
    XCTAssertNil(HistorySearch.date("2025-02-29"))
    XCTAssertTrue(HistorySearch("note:").matches(clip))
    clip.note = " "
    XCTAssertFalse(HistorySearch("note:").matches(clip))
    var library = Library()
    library.folders = clip.folders
    library.record(clip)
    library.changeFolder("Daily work", to: "Saved")
    XCTAssertEqual(library.clips.first?.folders, ["Saved"])
    library.changeFolder("Saved", to: nil)
    XCTAssertEqual(library.clips.first?.folders, [])
  }
  func testAnnotatedPNGKeepsPixelSizeAndRotatesHighlightWithImage() throws {
    let rgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 120, height: 40))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 40, width: 120, height: 40))
    let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
    let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    let picture = try XCTUnwrap(PictureCanvas(data))
    let mark = PictureMark(
      tool: .highlight, points: [CGPoint(x: 70, y: 70), CGPoint(x: 350, y: 70)],
      color: NSColor.red.cgColor, width: 30)
    let png = try XCTUnwrap(picture.png(turns: 1, marks: [mark]))
    let edited = try XCTUnwrap(NSBitmapImageRep(data: png))
    XCTAssertEqual(edited.pixelsWide, 80)
    XCTAssertEqual(edited.pixelsHigh, 120)
    let marked = try XCTUnwrap(edited.colorAt(x: 67, y: 30)?.usingColorSpace(.sRGB))
    XCTAssertEqual(marked.alphaComponent, 1)
    XCTAssertGreaterThan(marked.redComponent, 0.95)
    XCTAssertGreaterThan(marked.greenComponent, 0.5)
    XCTAssertLessThan(marked.greenComponent, 0.85)
    let untouched = try XCTUnwrap(edited.colorAt(x: 12, y: 30)?.usingColorSpace(.sRGB))
    XCTAssertGreaterThan(untouched.blueComponent, 0.9)
    XCTAssertLessThan(untouched.redComponent, 0.15)
  }
  func testRotation() throws {
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 7, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    XCTAssertTrue(
      Clip(content: "Image", kind: "image", image: png).displayMetadata?.hasPrefix("4 × 7 px")
        == true)
    let output = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(Picture.rotate(png, turns: 1))))
    XCTAssertEqual(output.pixelsWide, 7)
    XCTAssertEqual(output.pixelsHigh, 4)
  }
}

extension HistoryUITests {
  @MainActor func testQuickPanelKeyboard() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    XCTAssertTrue(store.update {
      $0.clips = (1...9).map { Clip(content: "Sample \($0)", kind: "text") }
      $0.folders = Set((1...12).map { "Category \($0)" })
    })
    let panel = PastePanel(
      contentRect: NSRect(x: 0, y: 0, width: 740, height: 282),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    var picked = [String]()
    let view = NSHostingView(
      rootView: QuickView(store: store, register: { [weak panel] in panel?.handle = $0 }) {
        picked.append($0?.content ?? "closed")
      }.environment(\.clipboardGlass, GlassStyle(mode: .liquid, transparency: 0.72)).modifier(Appearance()))
    panel.contentView = view
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    for _ in 0..<100 {
      if panel.handle != nil, panel.cardList?.enclosingScrollView != nil,
        panel.categoryList?.enclosingScrollView != nil
      {
        break
      }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertNotNil(panel.handle)
    let scrollView = try XCTUnwrap(panel.cardList?.enclosingScrollView, "Clipboard cards")
    let viewport = scrollView.contentView
    let insideList = viewport.convert(
      NSPoint(x: viewport.bounds.midX, y: viewport.bounds.midY), to: nil)
    let start = viewport.bounds.origin
    XCTAssertFalse(panel.scrollList(by: 72, at: NSPoint(x: -1, y: -1)))
    XCTAssertTrue(panel.scrollList(by: 72, at: insideList))
    XCTAssertGreaterThan(viewport.bounds.minX, start.x)
    XCTAssertEqual(viewport.bounds.minY, start.y)
    XCTAssertTrue(panel.scrollList(by: -72, at: insideList))
    XCTAssertEqual(viewport.bounds.minX, start.x)
    let categories = try XCTUnwrap(panel.categoryList?.enclosingScrollView, "Categories").contentView
    let insideCategories = categories.convert(
      NSPoint(x: categories.bounds.midX, y: categories.bounds.midY), to: nil)
    let categoryStart = categories.bounds.origin
    XCTAssertTrue(panel.scrollList(by: 72, at: insideCategories))
    XCTAssertGreaterThan(categories.bounds.minX, categoryStart.x)
    XCTAssertEqual(categories.bounds.minY, categoryStart.y)
    XCTAssertEqual(viewport.bounds.minX, start.x)
    XCTAssertTrue(panel.scrollList(by: -72, at: insideCategories))
    XCTAssertEqual(categories.bounds.minX, categoryStart.x)
    for (key, text) in [(123, ""), (124, ""), (36, ""), (25, "9"), (53, "")] {
      let event = try XCTUnwrap(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: text.isEmpty ? [] : .command,
          timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: text,
          charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(key)))
      panel.sendEvent(event)
    }
    XCTAssertEqual(picked, ["Sample 2", "Sample 9", "closed"])
    let enter = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "",
        charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
    let arrow = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "",
        charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124))
    panel.sendEvent(arrow)
    panel.sendEvent(arrow)
    XCTAssertTrue(store.update { $0.clips = Array($0.clips.prefix(2)) })
    try await Task.sleep(for: .milliseconds(40))
    panel.sendEvent(enter)
    XCTAssertEqual(picked.last, "Sample 2")
    store.query = "Sample 1"
    try await Task.sleep(for: .milliseconds(250))
    let countBeforeSearchPaste = picked.count
    panel.sendEvent(enter)
    XCTAssertEqual(picked.count, countBeforeSearchPaste + 1)
    XCTAssertEqual(picked.last, "Sample 1")
    store.query = "no matching item"
    try await Task.sleep(for: .milliseconds(250))
    let previousCount = picked.count
    panel.sendEvent(enter)
    XCTAssertEqual(picked.count, previousCount)

  }
}

extension HistoryUITests {
  func testQuickSectionsAndTypes() {
    var library = Library()
    let a = Clip(content: "https://example.com", kind: "url", pinned: true)
    let b = Clip(content: "let sum=1", kind: "code", folders: ["Work"])
    let c = Clip(content: "hóa đơn", kind: "text", folders: ["Work"])
    library.clips = [a, b, c]
    var filter = QuickFilter()
    filter.select(.pinned)
    XCTAssertEqual(filter.results(library, query: ""), [a])
    filter.toggle("code")
    XCTAssertEqual(filter.section, .all)
    filter.toggle("url")
    XCTAssertEqual(filter.results(library, query: ""), [a, b])
    XCTAssertEqual(filter.results(library, query: "is:pinned"), [a])
    filter.select(.folder("Work"))
    XCTAssertTrue(filter.types.isEmpty)
    XCTAssertEqual(filter.results(library, query: ""), [b, c])
    filter.toggle("text")
    XCTAssertEqual(filter.results(library, query: ""), [c])
    filter.toggle("text")
    XCTAssertEqual(filter.section, .folder("Work"))
    filter.select(.all)
    XCTAssertEqual(filter.results(library, query: ""), [a, b, c])
  }
  func testClipboardSearchHighlight() {
    let text = ClipboardSearchHighlight.text("🍏 Hóa đơn, HOA ĐƠN", terms: ["hoa", "đơn"])
    XCTAssertEqual(text.runs.filter { $0.backgroundColor != nil }.count, 4)
    XCTAssertEqual(String(text.characters), "🍏 Hóa đơn, HOA ĐƠN")

    let query = HistorySearch(#"type:file "hoa đơn""#)
    let file = ClipboardSearchHighlight.text("Hóa đơn type:file.pdf", terms: query.terms, scheme: .dark)
    XCTAssertEqual(file.runs.filter { $0.backgroundColor != nil }.map {
      String(file[$0.range].characters)
    }, ["Hóa đơn"])
  }
  @MainActor func testVaultPasteDoesNotRecordSecret() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let item = Clip(content: "private test string", kind: "text")
    XCTAssertTrue(store.pastePrivate(item, to: nil))
    XCTAssertEqual(board.string(forType: .string), item.content)
    XCTAssertNotNil(board.data(forType: .init("org.nspasteboard.ConcealedType")))
    store.poll()
    XCTAssertTrue(store.library.clips.isEmpty)
    let revision = board.changeCount
    XCTAssertFalse(store.pastePrivate(Clip(content: "Image", kind: "image"), to: nil))
    XCTAssertEqual(board.changeCount, revision)
  }
}

extension HistoryUITests {
  func testShortcutRecordingUsesPhysicalKeyWhenNoCharactersAreProduced() throws {
    let event = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [.control, .shift],
        timestamp: 0, windowNumber: 0, context: nil, characters: "",
        charactersIgnoringModifiers: "", isARepeat: false, keyCode: 122))
    let shortcut = try XCTUnwrap(ShortcutArchive.recordedShortcut(event))
    XCTAssertTrue(shortcut.matches(event))
    XCTAssertEqual(shortcut.title, "⌃⇧F1")
  }

  func testShortcutBackup() throws {
    var archive = ShortcutArchive.capture { $0.initial }
    let config = try XCTUnwrap(ShortcutArchive.merged(archive) { $0.initial })
    for action in ShortcutAction.allCases {
      XCTAssertEqual(config[action]?.code, action.initial.code)
      XCTAssertEqual(config[action]?.flags, action.initial.flags)
      XCTAssertEqual(config[action]?.title, action.initial.title)
    }
    let json = try XCTUnwrap(archive["openPanelShortcut"] as? String)
    let record = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? Packet)
    XCTAssertEqual(record["scope"] as? String, "system")
    XCTAssertEqual((record["key"] as? Packet)?["usageCode"] as? Int, 0x70019)
    archive["focusSearchShortcut"] =
      #"{"key":{"usageCode":458756,"keyId":null},"modifiers":["shift","meta"],"scope":"inapp"}"#
    XCTAssertEqual(ShortcutArchive.merged(archive) { $0.initial }?[.search]?.title, "⇧⌘A")
    archive["togglePinShortcut"] = archive["focusSearchShortcut"]
    XCTAssertNil(ShortcutArchive.merged(archive) { $0.initial })
    XCTAssertNil(ShortcutArchive.decode("A", for: .panel))
    XCTAssertNil(ShortcutArchive.decode("invalid", for: .pin))
    XCTAssertEqual(ShortcutArchive.decode("⌥Space", for: .notch)?.code, 49)
    XCTAssertEqual(
      ShortcutArchive.decode(#"{"key":{"keyId":102},"modifiers":["meta"]}"#, for: .search)?.title,
      "⌘F")
  }
}

extension HistoryUITests {
  func testCardMetadata() {
    XCTAssertEqual(Clip(content: "rgba(255, 0, 128, 0.5)", kind: "color").displayMetadata, "RGBA")
    XCTAssertEqual(Clip(content: "#abc", kind: "color").displayMetadata, "HEX")
    XCTAssertEqual(
      Clip(content: "🇻🇳", kind: "text").displayMetadata, "2 " + AppLanguage.text("chars_unit"))
  }
  @MainActor func testDeleteRequiresConfirmation() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let item = Clip(content: "sample", kind: "text")
    XCTAssertTrue(store.update { $0.clips = [item] })
    store.selected = item.id
    store.keys.store = store
    store.keys.perform(.delete)
    XCTAssertEqual(store.deletion, item)
    XCTAssertEqual(store.library.clips, [item])
    store.deletion = nil
    XCTAssertTrue(store.update { $0.clips[0].content = "changed" })
    XCTAssertFalse(store.deleteConfirmed(item))
    XCTAssertEqual(store.library.clips.count, 1)
    store.keys.perform(.delete)
    XCTAssertTrue(store.deleteConfirmed(try XCTUnwrap(store.deletion)))
    XCTAssertNil(store.selected)
    XCTAssertTrue(store.library.clips.isEmpty)
  }
}

extension HistoryUITests {
  @MainActor func testClosingMainWindowWithTrayKeepsWindowAvailable() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 150, height: 120),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let upstream = TestWindowDelegate()
    window.delegate = upstream
    var trayEnabled = true
    let behavior = MainWindowCloseBehavior { trayEnabled }
    behavior.install(on: window)
    window.alphaValue = 0
    window.orderFrontRegardless()
    XCTAssertTrue(window.isVisible)
    window.performClose(nil)
    XCTAssertFalse(window.isVisible)
    XCTAssertTrue(window.delegate === behavior)
    trayEnabled = false
    XCTAssertTrue(behavior.windowShouldClose(window))
    upstream.allowsClose = false
    XCTAssertFalse(behavior.windowShouldClose(window))
    behavior.uninstall()
    XCTAssertTrue(window.delegate === upstream)
  }
}

@MainActor private final class SharingModeTestWindow: NSWindow {
  override var sharingType: NSWindow.SharingType {
    get { mode }
    set { mode = newValue }
  }

  private var mode: NSWindow.SharingType = .readOnly
}

@MainActor private final class TestWindowDelegate: NSObject, NSWindowDelegate {
  var allowsClose = true
  func windowShouldClose(_ sender: NSWindow) -> Bool { allowsClose }
}

extension HistoryUITests {
  @MainActor func testCollectionDropUpdatesOnlyExistingItems() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: directory)
    }
    let storage = Storage(directory: directory)
    let store = Store(storage: storage, board: board)
    let first = Clip(content: "First", kind: "text")
    let second = Clip(content: "Second", kind: "text")
    let third = Clip(content: "Third", kind: "text")
    XCTAssertTrue(store.update { $0.clips = [first, second, third] })
    XCTAssertTrue(store.createCollection("  Work "))
    XCTAssertFalse(store.createCollection("Work"))
    XCTAssertFalse(store.addToCollection("Missing", ids: [first.id]))
    XCTAssertTrue(store.addToCollection("Work", ids: [first.id, second.id, "missing"]))
    let loaded = try storage.load()
    XCTAssertEqual(loaded.clips.map(\.folders), [["Work"], ["Work"], []])
    let id = try XCTUnwrap(loaded.folderIDs?["Work"])
    store.folder = "Work"
    XCTAssertTrue(store.renameCollection("Work", to: "  Archive "))
    XCTAssertEqual(store.folder, "Archive")
    XCTAssertEqual(store.library.folderIDs?["Archive"], id)
    XCTAssertTrue(store.deleteCollection("Archive"))
    XCTAssertNil(store.folder)
    XCTAssertEqual(try storage.load().clips.map(\.folders), [[], [], []])

    let firstPayload = ClipboardDrag.payload(for: first)
    XCTAssertFalse(store.receiveVaultDrop(["clipboard text"]))
    XCTAssertFalse(store.receiveVaultDrop([firstPayload, ClipboardDrag.payload(for: second)]))
    XCTAssertTrue(store.receiveVaultDrop([firstPayload]))
    XCTAssertEqual(store.itemRequest?.itemID, first.id)
    XCTAssertEqual(store.itemRequest?.mode, .vault)
    XCTAssertEqual(store.library.clips.count, 3)
    XCTAssertFalse(store.receiveVaultDrop([ClipboardDrag.payload(for: second)]))
  }
}

extension HistoryUITests {
  func testQuickPanelPlacementUsesVisibleDisplayBounds() {
    let secondary = CGRect(x: -1920, y: 24, width: 1920, height: 1016)
    let frame = QuickPanelPlacement.frame(visible: secondary, screenWidth: 1920)
    XCTAssertEqual(frame.midX, secondary.midX)
    XCTAssertEqual(frame.minY, secondary.minY + 12)
    XCTAssertEqual(frame.width, 1536)
    XCTAssertEqual(frame.height, 288)
    XCTAssertTrue(secondary.contains(frame))
    let compact = CGRect(x: -640, y: 500, width: 620, height: 290)
    let small = QuickPanelPlacement.frame(visible: compact, screenWidth: 640)
    XCTAssertEqual(small.width, 512)
    XCTAssertTrue(compact.contains(small))
    let docked = QuickPanelPlacement.frame(visible: compact, screenWidth: 800)
    XCTAssertEqual(docked.width, compact.width)
    XCTAssertTrue(compact.contains(docked))
    let large = CGRect(x: 50, y: 50, width: 3456, height: 2200)
    let wide = QuickPanelPlacement.frame(visible: large, screenWidth: 3456)
    XCTAssertEqual(wide.width, 2764.8, accuracy: 0.01)
    XCTAssertEqual(wide.height, 288)
  }

  func testPanelSearchNeverDisplaysResultsForOlderInputOrHistory() async {
    var invoice = Clip(content: "Hóa đơn từ Safari", kind: "text", source: "Safari")
    invoice.pinned = true
    let other = Clip(content: "Hóa đơn từ Mail", kind: "text", source: "Mail")
    let clips = [invoice, other]
    let filter = QuickFilter(section: .pinned)
    let input = QuickSearchRequest(revision: 1, filter: filter, query: "hoa app:Safari")
    let found = await input.results(in: clips)
    var results = QuickSearchResults(request: input, clips: found)
    XCTAssertEqual(results.displayed(for: input, in: clips), [invoice])
    let anotherFilter = QuickSearchRequest(revision: 1, filter: QuickFilter(), query: input.query)
    results.remember(found, for: anotherFilter)
    XCTAssertTrue(results.contains(input))
    XCTAssertEqual(results.displayed(for: anotherFilter, in: clips), [invoice])
    let edited = QuickSearchRequest(revision: 2, filter: filter, query: input.query)
    XCTAssertTrue(results.displayed(for: edited, in: clips).isEmpty)
    results.remember([], for: edited)
    XCTAssertFalse(results.contains(input))
    let typed = QuickSearchRequest(revision: 1, filter: filter, query: "Mail")
    XCTAssertTrue(results.displayed(for: typed, in: clips).isEmpty)
    let cleared = QuickSearchRequest(revision: 2, filter: QuickFilter(), query: "")
    XCTAssertEqual(results.displayed(for: cleared, in: clips), clips)
  }

  @MainActor func testQuickFilterInheritsMainHistoryAndCanSwitchSection() {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: directory)
    }
    let store = Store(storage: Storage(directory: directory), board: board)
    XCTAssertTrue(
      store.update {
        $0.folders = ["Project"]
        $0.clips = [
          Clip(content: "photo", kind: "image"),
          Clip(content: "https://example.org", kind: "url", pinned: true, folders: ["Project"]),
          Clip(content: "project notes", kind: "text"),
        ]
      })
    store.filter = "image"
    store.typeFilters = ["text"]
    XCTAssertEqual(store.quickFilter.results(store.library, query: ""), store.visible)
    store.typeFilters = []
    XCTAssertEqual(store.quickFilter.displayTypes, ["image"])
    var filter = store.quickFilter
    filter.toggle("url")
    store.applyQuickFilter(filter)
    XCTAssertEqual(store.filter, "All")
    XCTAssertEqual(store.typeFilters, ["image", "url"])
    filter.select(.folder("Project"))
    store.applyQuickFilter(filter)
    store.query = "example"
    XCTAssertEqual(store.folder, "Project")
    XCTAssertTrue(store.typeFilters.isEmpty)
    XCTAssertEqual(filter.results(store.library, query: store.query), store.visible)
  }

  @MainActor func testHistoryFiltersReturnIndexedResultsAndRefreshAfterEdits() {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: directory)
    }
    let store = Store(storage: Storage(directory: directory), board: board)
    let clips = (0..<10_000).map { index in
      Clip(
        content: "Clipboard item \(index)", kind: index.isMultiple(of: 2) ? "text" : "url",
        pinned: index.isMultiple(of: 7), folders: index.isMultiple(of: 3) ? ["Project"] : [])
    }
    XCTAssertTrue(store.update {
      $0.folders = ["Project"]
      $0.clips = clips
    })
    let folder = QuickFilter(section: .folder("Project"), types: ["text"])
    let pinned = QuickFilter(section: .pinned)
    let url = QuickFilter(historySection: "url", folder: nil, types: [])
    let all = QuickFilter()
    let oldSearch = QuickSearchResults(
      request: QuickSearchRequest(revision: store.historyRevision, filter: folder, query: "old"),
      clips: [])

    for filter in [folder, pinned, url, folder, all] {
      let request = QuickSearchRequest(revision: store.historyRevision, filter: filter, query: "")
      XCTAssertEqual(
        store.historyResults(for: request, search: oldSearch), clips.filter(filter.permits))
    }
    XCTAssertEqual(store.historyCount(in: "Project"), 3334)
    XCTAssertEqual(store.historyItem(clips[0].id), clips[0])

    XCTAssertTrue(store.update { $0.clips[0].folders.remove("Project") })
    XCTAssertEqual(store.historyCount(in: "Project"), 3333)
    XCTAssertFalse(store.filteredHistory(folder).contains { $0.id == clips[0].id })
  }
}

extension HistoryUITests {
  func testImageFiltersIncludeDirectImageLinks() {
    let photo = Clip(content: "Clipboard image", kind: "image")
    let link = Clip(content: "https://example.org/photo.webp?size=large", kind: "url", pinned: true)
    let web = Clip(content: "https://example.org/article", kind: "url")
    var detected = Clip(content: "https://example.org/media/123", kind: "url")
    detected.preview = LinkMetadata(resolvedUrl: detected.content, directImage: true)
    let clips = [photo, link, web, detected]
    let index = HistoryIndex(clips)
    for filter in [
      QuickFilter(historySection: "image", folder: nil, types: []),
      QuickFilter(types: ["image"]),
      QuickFilter(types: ["image", "code"]),
    ] {
      XCTAssertEqual(index.clips(matching: filter, in: clips), [photo, link, detected])
    }
    XCTAssertEqual(index.clips(matching: QuickFilter(section: .pinned, types: ["image"]), in: clips), [link])
    XCTAssertEqual(clips.filter(HistorySearch("type:image").matches), [photo, link, detected])
    XCTAssertEqual(index.clips(matching: QuickFilter(types: ["url"]), in: clips), [link, web, detected])
    XCTAssertTrue(HistorySearch("type:image").hasFilters)
    XCTAssertFalse(HistorySearch("photo").hasFilters)
  }

  func testStructuredHistorySearchChecksLinksAndOCR() {
    var item = Clip(
      content:
        #"{"document":"https://files.example.org/a.pdf","video":"https://elsewhere.example/a.mp4"}"#,
      kind: "json")
    item.cacheOCR("Text")
    XCTAssertTrue(
      HistorySearch("has:ocr has:url host:example.org urlkind:download ext:pdf").matches(item))
    XCTAssertFalse(HistorySearch("host:files.example.org urlkind:video").matches(item))
    XCTAssertFalse(HistorySearch("has:no-url").matches(item))
    XCTAssertFalse(HistorySearch("has:no-ocr").matches(item))
    XCTAssertTrue(HistorySearch("has:no-url").matches(Clip(content: "offline", kind: "text")))
  }
}

extension HistoryUITests {
  @MainActor func testPasteWaitsForActivationAndHonorsCancellation() async {
    var checks = 0
    var pasted = 0
    await PasteActivation.afterActivation(
      status: {
        checks += 1
        return checks == 8 ? .ready : .waiting
      }, paste: { pasted += 1 }, delay: .zero)
    XCTAssertEqual(checks, 8)
    XCTAssertEqual(pasted, 1)
    await PasteActivation.afterActivation(status: { .cancel }, paste: { pasted += 1 }, delay: .zero)
    XCTAssertEqual(pasted, 1)
    var timeouts = 0
    await PasteActivation.afterActivation(
      status: { .waiting }, paste: { pasted += 1 }, delay: .zero, timedOut: { timeouts += 1 })
    XCTAssertEqual(pasted, 1)
    XCTAssertEqual(timeouts, 1)
  }
}

extension HistoryUITests {
  func testGlassAccessibilityAndLimits() {
    let style = GlassStyle(mode: .liquid, transparency: 0.72, intensity: 1, motion: .spring)
    XCTAssertTrue(style.liquid)
    XCTAssertFalse(style.resolved(reduceTransparency: true, reduceMotion: false, increasedContrast: false).enabled)
    XCTAssertFalse(style.resolved(reduceTransparency: false, reduceMotion: false, increasedContrast: true).enabled)
    XCTAssertNil(style.resolved(reduceTransparency: false, reduceMotion: true, increasedContrast: false).animation)
    XCTAssertFalse(GlassStyle(mode: .classic, transparency: 1).enabled)
    XCTAssertFalse(GlassStyle(mode: .liquid, transparency: 0).enabled)
    XCTAssertTrue(GlassStyle(mode: .frosted, transparency: 0.9).enabled)
    for language in AppLanguage.names.keys {
      for key in ["glass_tint", "glass_motion", "glass_transparency", "glass_style"] {
        XCTAssertNotEqual(AppLanguage.text(key, language: language), key)
      }
    }
  }

  func testLiquidGlassPreservesReadingSurfacesAtMaximum() {
    var style = GlassStyle(mode: .liquid)
    func layers() -> [Double] {
      [style.paneOpacity(reading: false), style.paneOpacity(reading: true),
       style.cardOpacity(in: .light), style.insetOpacity, style.cardOpacity(in: .dark)]
    }
    for step in 1...100 {
      let previous = layers()
      style.transparency = Double(step) / 100
      for (before, after) in zip(previous, layers()) { XCTAssertLessThan(after, before) }
      XCTAssertEqual(layers(), layers().sorted())
    }
    XCTAssertGreaterThanOrEqual(style.paneOpacity(reading: false), 0.2)
    XCTAssertGreaterThanOrEqual(style.paneOpacity(reading: true), 0.35)
    XCTAssertGreaterThanOrEqual(style.cardOpacity(in: .light), 0.5)
    XCTAssertGreaterThanOrEqual(style.insetOpacity, 0.5)
    style = style.resolved(reduceTransparency: true, reduceMotion: false, increasedContrast: false)
    XCTAssertTrue(layers().allSatisfy { $0 == 1 })
  }

  @MainActor func testGlassLayouts() async throws {
    try await checkGlassLayout(transparency: 0.72)
    try await checkGlassLayout(transparency: 1)
  }

  @MainActor private func checkGlassLayout(transparency: Double) async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let sample = Clip(content: "Danh sách công việc\n• Kiểm tra giao diện\n• Xem lại lịch hẹn", kind: "text", source: "Notes")
    XCTAssertTrue(store.update {
      $0.clips = [sample, Clip(content: "let theme = Color.indigo", kind: "code", source: "Xcode"),
                  Clip(content: "#3254FA", kind: "color", source: "Design")]
    })
    store.selected = sample.id
    let style = GlassStyle(mode: .liquid, transparency: transparency, colored: true)
    for dark in [false, true] {
      for mini in [false, true] {
        let size = mini ? CGSize(width: 850, height: 282) : CGSize(width: 1000, height: 580)
        let window = NSPanel(contentRect: CGRect(origin: .zero, size: size),
          styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let content = mini
          ? AnyView(QuickView(store: store, register: { _ in }, finish: { _ in }))
          : AnyView(MainView(store: store))
        let view = NSHostingView(rootView: content.environment(\.clipboardGlass, style)
          .environment(\.colorScheme, dark ? .dark : .light)
          .environment(\.locale, Locale(identifier: "vi"))
          .frame(width: size.width, height: size.height))
        window.contentView = view
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(420))
        XCTAssertEqual(view.bounds.size, size)
        func activeBlurs(_ node: NSView) -> Int {
          let children = node.subviews.reduce(0) { $0 + activeBlurs($1) }
          guard let effect = node as? NSVisualEffectView, effect.state == .active,
            effect.blendingMode == .behindWindow, effect.alphaValue == 1,
            !effect.isHiddenOrHasHiddenAncestor else { return children }
          return children + 1
        }
        XCTAssertGreaterThanOrEqual(activeBlurs(view), mini ? 1 : 3)
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.lifetime = .keepAlways
        attachment.name = "Glass-\(transparency)-\(mini ? "mini" : "main")-\(dark ? "dark" : "light")"
        add(attachment)
      }
    }
  }
}

extension HistoryUITests {
  @MainActor func testCollectionIconLifecycle() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let storage = Storage(directory: root)
    let store = Store(storage: storage, board: board)
    for icon in CollectionIcon.symbols {
      XCTAssertNotNil(NSImage(systemSymbolName: icon, accessibilityDescription: nil), icon)
    }
    XCTAssertFalse(store.createCollection("Invalid", icon: "missing.symbol"))
    XCTAssertFalse(CollectionIcon.valid("🎯🌈"))
    XCTAssertTrue(store.createCollection("New", icon: "briefcase"))
    XCTAssertTrue(store.renameCollection("New", to: "Renamed"))
    XCTAssertEqual(try storage.load().folderIcon("Renamed"), "briefcase")
    XCTAssertTrue(store.update { $0.setFolderIcon("👩🏻‍💻", for: "Renamed") })
    let imported = try ClipArchive.parse(ClipArchive.history(store.library))
    var restored = Library()
    restored.mergeImportedHistory(imported)
    XCTAssertEqual(restored.folderIcon("Renamed"), "👩🏻‍💻")
    restored.setFolderIcon("folder", for: "Renamed")
    XCTAssertEqual(restored.folderIcon("Renamed"), "folder")
    XCTAssertTrue(store.deleteCollection("Renamed"))
    XCTAssertTrue(store.createCollection("Renamed"))
    XCTAssertEqual(store.library.folderIcon("Renamed"), "folder")
  }
}

extension HistoryUITests {
  func testThemeSwatchesHaveDistinctValuesAndStableKeys() {
    let keys = Palette.colors.map(\.0)
    XCTAssertEqual(Set(keys).count, keys.count)
    XCTAssertEqual(Set(Palette.colors.map(\.1)).count, keys.count)
    XCTAssertEqual(Palette.color("indigo"), Palette.color(rgb: 0x5E5CE6))
    XCTAssertEqual(Palette.color("pastel_slate"), Palette.color(rgb: 0x78909C))
    for group in Palette.groups {
      XCTAssertFalse(group.swatches.isEmpty)
      for language in AppLanguage.names.keys {
        XCTAssertNotEqual(AppLanguage.text(group.title, language: language), group.title)
      }
    }
  }
}
