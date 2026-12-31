import SwiftUI
import XCTest

@testable import ClipFlow

final class NotchTests: XCTestCase {
  func testRevealKeepsCenterAndTopDuringExpansion() {
    let viewport = CGRect(x: 0, y: 0, width: 660, height: 298)
    var reveal = NotchReveal(size: CGSize(width: 264, height: 38), island: false)
    for size in [CGSize(width: 264, height: 38), CGSize(width: 462, height: 168), viewport.size] {
      reveal.animatableData = AnimatablePair(size.width, size.height)
      let bounds = reveal.path(in: viewport).boundingRect
      XCTAssertEqual(bounds.midX, viewport.midX)
      XCTAssertEqual(bounds.minY, viewport.minY)
      XCTAssertEqual(bounds.size, size)
    }
  }

  func testCountdown() {
    var timer = Countdown()
    let start = Date()
    timer.configure(.reminder, options: NotchConfig())
    timer.toggle(now: start)
    timer.tick(now: start.addingTimeInterval(300))
    XCTAssertEqual(timer.progress, 0.5)
    timer.toggle(now: start.addingTimeInterval(300))
    timer.tick(now: start.addingTimeInterval(400))
    XCTAssertEqual(timer.remaining, 300)
    timer.toggle(now: start.addingTimeInterval(400))
    timer.tick(now: start.addingTimeInterval(700))
    XCTAssertNil(timer.deadline)
    XCTAssertEqual(timer.clock, "00:00")
  }
}

extension NotchTests {
  @MainActor func testClipboardPanelScrollTargets() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    XCTAssertTrue(
      store.update {
        $0.clips = (1...12).map { Clip(content: "Clip \($0)", kind: "text") }
        $0.folders = Set((1...16).map { "Category \($0)" })
      })
    let panel = HorizontalScrollPanel(
      contentRect: NSRect(x: 80, y: 120, width: 660, height: 200),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let host = NSHostingView(rootView: NotchClipboard(store: store, paste: { _ in }))
    host.sizingOptions = []
    panel.contentView = host
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }

    for _ in 0..<100 {
      if panel.cardList?.enclosingScrollView != nil,
        panel.categoryList?.enclosingScrollView != nil
      {
        break
      }
      try await Task.sleep(for: .milliseconds(10))
    }
    let cards = try XCTUnwrap(panel.cardList?.enclosingScrollView).contentView
    let categories = try XCTUnwrap(panel.categoryList?.enclosingScrollView).contentView
    let cardStart = cards.bounds.origin
    let categoryStart = categories.bounds.origin
    let cardLocation = cards.convert(NSPoint(x: cards.bounds.midX, y: cards.bounds.midY), to: nil)
    let categoryLocation = categories.convert(
      NSPoint(x: categories.bounds.midX, y: categories.bounds.midY), to: nil)

    let screen = try XCTUnwrap(NSScreen.screens.first)
    func sendWheel(at location: NSPoint, vertical: Int32 = 0, horizontal: Int32 = 0) throws {
      let wheel = try XCTUnwrap(CGEvent(
        scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
        wheel1: vertical, wheel2: horizontal, wheel3: 0))
      let screenLocation = panel.convertPoint(toScreen: location)
      wheel.location = CGPoint(x: screenLocation.x, y: screen.frame.maxY - screenLocation.y)
      panel.sendEvent(try XCTUnwrap(NSEvent(cgEvent: wheel)))
    }

    try sendWheel(at: cardLocation, vertical: -3)
    XCTAssertGreaterThan(cards.bounds.minX, cardStart.x)
    XCTAssertEqual(categories.bounds.origin, categoryStart)
    try sendWheel(at: cardLocation, vertical: 3)
    XCTAssertEqual(cards.bounds.origin, cardStart)
    try sendWheel(at: categoryLocation, vertical: -3, horizontal: 1)
    XCTAssertGreaterThan(categories.bounds.minX, categoryStart.x)
    XCTAssertEqual(cards.bounds.origin, cardStart)
    try sendWheel(at: categoryLocation, horizontal: 3)
    XCTAssertEqual(categories.bounds.origin, categoryStart)
  }

  @MainActor func testCalendarDateStripScrollsWithMouseWheel() async throws {
    let panel = HorizontalScrollPanel(
      contentRect: NSRect(x: 80, y: 120, width: 628, height: 65),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let host = NSHostingView(rootView: NotchDays(date: .constant(.now), events: []))
    host.sizingOptions = []
    panel.contentView = host
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }

    for _ in 0..<100 {
      if panel.calendarDays?.enclosingScrollView != nil { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let viewport = try XCTUnwrap(panel.calendarDays?.enclosingScrollView).contentView
    let start = viewport.bounds.minX
    let location = viewport.convert(
      NSPoint(x: viewport.bounds.midX, y: viewport.bounds.midY), to: nil)
    let screenLocation = panel.convertPoint(toScreen: location)
    let screen = try XCTUnwrap(NSScreen.screens.first)
    let wheel = try XCTUnwrap(CGEvent(
      scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
      wheel1: -3, wheel2: 0, wheel3: 0))
    wheel.location = CGPoint(x: screenLocation.x, y: screen.frame.maxY - screenLocation.y)
    panel.sendEvent(try XCTUnwrap(NSEvent(cgEvent: wheel)))
    XCTAssertGreaterThan(viewport.bounds.minX, start)
  }

  func testTimerWhileRunning() {
    var clock = Countdown()
    let start = Date(timeIntervalSince1970: 100)
    clock.toggle(now: start)
    clock.adjust(minutes: 1, now: start.addingTimeInterval(40))
    XCTAssertEqual(clock.remaining, 1500)
    XCTAssertEqual(clock.deadline, start.addingTimeInterval(1540))
    clock.adjust(minutes: 200, now: start.addingTimeInterval(40))
    XCTAssertEqual(clock.total, 10800)
    clock.toggle(now: start.addingTimeInterval(41))
    clock.adjust(minutes: -200)
    XCTAssertEqual(clock.total, 60)
    XCTAssertNil(clock.deadline)
  }
  func testSavedNotchEntryDecodesWithOldImportField() throws {
    let json = ##"""
      {"id":"D889DE82-4DEC-4687-A964-C307B724582D","text":"Ghi chú","date":0,
       "checked":true,"color":"#FF0088","flutterID":"note-2"}
      """##
    let entry = try JSONDecoder().decode(NotchEntry.self, from: Data(json.utf8))
    XCTAssertEqual(entry.text, "Ghi chú")
    XCTAssertTrue(entry.checked)
    XCTAssertEqual(entry.color, "#FF0088")
  }
  @MainActor func testCalendarDateRange() {
    let today = Date()
    let days = NotchDays.days(around: today)
    XCTAssertEqual(days.count, 31)
    XCTAssertTrue(Calendar.current.isDate(days[15], inSameDayAs: today))
  }
}

extension NotchTests {
  func testMediaStateUsesTypedFields() throws {
    let response = NSAppleEventDescriptor.list()
    let title = "Demo ||| title"
    let fields: [NSAppleEventDescriptor] = [
      .init(string: "paused"), .init(string: title), .init(string: "Artist"),
      .init(string: "Album"), .init(double: 180.5), .init(double: 190.0),
      .init(boolean: true), .init(string: "unsupported"),
    ]
    for (index, field) in fields.enumerated() {
      response.insert(field, at: index + 1)
    }
    let state = try XCTUnwrap(MediaState(app: .music, response: response))
    XCTAssertEqual(state.title, title)
    XCTAssertEqual(state.position, 180.5)
    XCTAssertEqual(state.shuffle, true)
    XCTAssertNil(state.repeating)
    XCTAssertFalse(state.playing)
    XCTAssertNil(MediaState(app: .music, response: .list()))
  }

  func testMediaCommandsAreBoundToSource() throws {
    let repeatMusic = try XCTUnwrap(Media.Action.repeatQueue.script(for: .music))
    XCTAssertTrue(repeatMusic.contains("com.apple.Music"))
    XCTAssertTrue(repeatMusic.contains("set song repeat to all"))
    let shuffleSpotify = try XCTUnwrap(Media.Action.shuffle.script(for: .spotify))
    XCTAssertTrue(shuffleSpotify.contains("com.spotify.client"))
    XCTAssertTrue(shuffleSpotify.contains("set shuffling to (not shuffling)"))
    XCTAssertNil(Media.Action.seek(.infinity).script(for: .spotify))
    XCTAssertNil(Media.Action.seek(-1).script(for: .music))
  }
}

extension NotchTests {
  func testFluidRevealNeverMovesTheAnchorOrExceedsPanel() {
    let rect = CGRect(x: 0, y: 0, width: 660, height: 298)
    for island in [false, true] {
      for step in 0...60 {
        let fraction = CGFloat(step) / 60
        let size = CGSize(width: 44 + 616 * fraction, height: 26 + 272 * fraction)
        let path = NotchReveal(size: size, island: island).path(in: rect)
        XCTAssertEqual(path.boundingRect.midX, rect.midX, accuracy: 0.001)
        XCTAssertEqual(path.boundingRect.minY, 0, accuracy: 0.001)
        XCTAssertEqual(path.boundingRect.height, size.height, accuracy: 0.001)
        XCTAssertTrue(path.contains(CGPoint(x: rect.midX, y: size.height - 1)))
        if step == 30 {
          XCTAssertFalse(path.contains(CGPoint(x: rect.midX + 120, y: size.height - 4)))
        }
      }
    }
  }
}

extension NotchTests {
  @MainActor func testDialEntryLeavesRunningCountdownIntact() async throws {
    var countdown = Countdown()
    countdown.adjust(minutes: 180)
    let start = Date()
    countdown.toggle(now: start)
    countdown.tick(now: start.addingTimeInterval(900))
    let deadline = countdown.deadline
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.alphaValue = 0
    defer { panel.orderOut(nil) }
    for reduced in [false, true] {
      let view = NSHostingView(rootView: NotchTimerDial(timer: countdown, accent: .indigo, reduceMotion: reduced)
        .background(.black).environment(\.colorScheme, .dark))
      panel.contentView = view
      panel.orderFrontRegardless()
      try await Task.sleep(for: .milliseconds(720))
      XCTAssertEqual(view.fittingSize, CGSize(width: 100, height: 100))
      XCTAssertEqual(countdown.deadline, deadline)
      XCTAssertEqual(countdown.clock, "165:00")
      let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: rep)
      let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
      let snapshot = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
      snapshot.name = reduced ? "Dial reduced motion" : "Dial"
      snapshot.lifetime = .keepAlways
      add(snapshot)
    }
  }
}

extension NotchTests {
  func testNotchChatMigrationAndOptOut() throws {
    var old = NotchConfig()
    old.widgetVersion = nil
    old.tabs = [.notes]
    let encoder = JSONEncoder()
    var config = try JSONDecoder().decode(NotchConfig.self, from: encoder.encode(old))
    config.migrateWidgets()
    XCTAssertEqual(config.visibleTabs(aiEnabled: true), [.notes, .ai, .share, .translate])
    XCTAssertEqual(config.visibleTabs(aiEnabled: false), [.notes, .share, .translate])
    config.tabs.remove(.ai)
    config.tabs.remove(.share)
    config.tabs.remove(.translate)
    var saved = try JSONDecoder().decode(NotchConfig.self, from: encoder.encode(config))
    saved.migrateWidgets()
    XCTAssertEqual(saved.tabs, [.notes])
    saved.tabs = [.ai]
    XCTAssertEqual(saved.visibleTabs(aiEnabled: false), [.clipboard])
  }

  @MainActor func testQuickChatStateAndLayout() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let session = NotchChatSession()
    let chat = session.conversation
    let size = CGSize(width: 628, height: 194)
    let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    let view = NSHostingView(rootView: NotchChat(store: store, chat: session)
      .frame(width: size.width, height: size.height)
      .background(.black).environment(\.colorScheme, .dark)
      .environment(\.locale, Locale(identifier: "vi")))
    panel.contentView = view
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    func capture(_ name: String) async throws {
      try await Task.sleep(for: .milliseconds(490))
      XCTAssertEqual(view.bounds.size, size)
      let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: rep)
      let image = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
      let attachment = XCTAttachment(data: image, uniformTypeIdentifier: "public.png")
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    try await capture("Quick chat")
    let clip = Clip(content: "https://example.org", kind: "url")
    XCTAssertTrue(store.update { $0.clips = [clip] })
    chat.route("Tìm liên kết hôm nay", store: store, understand: {
      AgentIntent(operation: .search, kind: "url", period: .today)
    }) { XCTFail("Expected a local result") }
    try await capture("Quick chat results")
    XCTAssertEqual(chat.activeIDs, [clip.id])
    chat.route("Ghim mục thứ nhất", store: store, understand: {
      AgentIntent(operation: .command)
    }) { XCTFail("Expected confirmation") }
    try await capture("Quick chat confirmation")
    XCTAssertNotNil(chat.pending)
    XCTAssertFalse(store.library.clips[0].pinned)
    chat.decide(false, store: store)
    session.draft = "Draft"
    session.reset()
    XCTAssertTrue(chat.turns.isEmpty && chat.pages.isEmpty && chat.activeIDs.isEmpty)
    XCTAssertTrue(session.draft.isEmpty)
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.chatFile.path))
    XCTAssertFalse(store.library.clips[0].pinned)
  }
}

extension NotchTests {
  func testArithmeticDoesNotSearchQuickChatHistory() {
    let wrong = AgentIntent(operation: .analyze)
    let question = "Tính 21 + 21, trả lời bằng số."
    XCTAssertEqual(AgentIntent.resolve(wrong, question: question, hasSelection: false)?.operation, .chat)
    XCTAssertEqual(AgentIntent.resolve(wrong, question: "Tính tổng hóa đơn trong clipboard", hasSelection: false)?.operation, .analyze)
  }
}

extension NotchTests {
  func testAlarmFiresOnceAndIgnoresPause() {
    var timer = Countdown()
    let start = Date()
    timer.configure(.custom, options: NotchConfig(), custom: 1)
    timer.toggle(now: start)
    timer.toggle(now: start.addingTimeInterval(20))
    XCTAssertFalse(timer.tick(now: start.addingTimeInterval(70)))
    timer.toggle(now: start.addingTimeInterval(75))
    XCTAssertFalse(timer.tick(now: start.addingTimeInterval(114)))
    XCTAssertTrue(timer.tick(now: start.addingTimeInterval(116)))
    XCTAssertFalse(timer.tick(now: start.addingTimeInterval(120)))
    timer.toggle(now: start.addingTimeInterval(121))
    XCTAssertEqual(timer.remaining, 60)
    XCTAssertTrue(timer.tick(now: start.addingTimeInterval(181)))
  }

  func testLocalLyricsTimingAndFallback() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func read() -> TrackLyrics? { TrackLyrics.local(artist: "A", title: "B", directory: root) }
    XCTAssertNil(read())
    try Data("First\r\nSecond".utf8).write(to: root.appending(path: "A - B.txt"))
    XCTAssertEqual(read()?.lines.count, 2)
    XCTAssertNil(read()?.active(at: 3))
    try Data("[offset:100]\n[00:02.20][00:08]Two\n[00:01]One".utf8)
      .write(to: root.appending(path: "A - B.lrc"))
    let timed = try XCTUnwrap(read())
    XCTAssertEqual(timed.lines.map(\.text), ["One", "Two", "Two"])
    XCTAssertNil(timed.active(at: 0.5))
    XCTAssertEqual(timed.active(at: 2.11), 1)
    XCTAssertEqual(timed.active(at: 8), 2)
    XCTAssertEqual(timed.active(at: 1), 0)
    XCTAssertNil(TrackLyrics("[ti:Example]\n  "))
  }

  @MainActor func testAlarmAndLyricsLayout() async throws {
    let lyrics = try XCTUnwrap(TrackLyrics("[00:01]Dòng đầu tiên\n[00:02]Dòng thứ hai\n[00:04]Dòng cuối"))
    let body = VStack(spacing: 8) {
      NotchAlarm(mode: .focus, total: 1500, accent: .purple, dismiss: {}, restart: {})
        .frame(width: 660, height: 260)
      LyricsPanel(lyrics: lyrics, position: 3, playing: false, accent: .purple)
        .frame(width: 272, height: 190)
    }.background(.black).environment(\.colorScheme, .dark)
      .environment(\.locale, Locale(identifier: "vi"))
    let view = NSHostingView(rootView: body)
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 660, height: 458),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.contentView = view
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(530))
    XCTAssertEqual(view.bounds.size, CGSize(width: 660, height: 458))
    let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let attachment = XCTAttachment(data: try XCTUnwrap(rep.representation(using: .png, properties: [:])),
                                  uniformTypeIdentifier: "public.png")
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}

extension NotchTests {
  @MainActor func testGlassTintOnlyFadesWhenExpanded() throws {
    for height in [26, 260] {
      for base in [Color.black, Color.purple] {
        let expanded = height == 260
        let amount = NotchGlassTint.strength(expanded: expanded, enabled: true,
          transparency: 80, reduceTransparency: false, contrast: .standard)
        XCTAssertEqual(amount, expanded ? 0.8 : 0)
        let view = NotchGlassTint(base: base, amount: amount)
          .frame(width: 16, height: CGFloat(height))
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(ImageRenderer(content: view).cgImage))
        func alpha(_ y: Int) throws -> CGFloat {
          try XCTUnwrap(bitmap.colorAt(x: 8, y: y)).alphaComponent
        }
        XCTAssertEqual(try alpha(1), 1, accuracy: 0.01)
        XCTAssertEqual(try alpha(height / 3), 1, accuracy: 0.01)
        if !expanded {
          for y in 0..<height { XCTAssertEqual(try alpha(y), 1, accuracy: 0.01) }
          continue
        }
        XCTAssertGreaterThan(try alpha(height / 2), try alpha(height * 3 / 4))
        XCTAssertGreaterThan(try alpha(height * 3 / 4), try alpha(height - 1))
        XCTAssertLessThan(try alpha(height - 1), 0.42)
      }
    }
  }
}

extension NotchTests {
  func testAutomaticLyricsMatch() throws {
    let query = LyricsQuery(title: "Thử + A&B", artist: "Demo", album: "Album", duration: 100)
    let url = try XCTUnwrap(query.request?.url)
    XCTAssertEqual(url.host, "lrclib.net")
    XCTAssertTrue(url.absoluteString.contains("%2B"))
    XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map(\.value),
                   [query.title, query.artist])
    let data = Data("""
      [
        {"trackName":"Thử + A&B","artistName":"Other","duration":100,"syncedLyrics":"[00:01]Wrong artist"},
        {"trackName":"Thử + A&B","artistName":"Demo","duration":130,"syncedLyrics":"[00:01]Wrong version"},
        {"trackName":"Thử + A&B","artistName":"Demo","duration":100,"plainLyrics":"Plain"},
        {"trackName":"Thử + A&B","artistName":"DEMO","duration":101,"albumName":"Album","syncedLyrics":"[00:01]Example"}
      ]
      """.utf8)
    let result = try XCTUnwrap(query.bestMatch(in: data))
    XCTAssertTrue(result.timed)
    XCTAssertEqual(result.lines.first?.text, "Example")
    XCTAssertNil(try query.bestMatch(in: Data("[]".utf8)))
    XCTAssertNil(try LyricsQuery(title: "Other", artist: query.artist, album: "", duration: 100).bestMatch(in: data))
    XCTAssertNil(LyricsQuery(title: "A", artist: "", album: "", duration: 0).request)
  }
}

extension NotchTests {
  func testIncompleteSearchEntriesDoNotHideSyncedLyrics() throws {
    let query = LyricsQuery(title: "Love Options", artist: "BESTie", album: "Mini Album Repackage", duration: 192)
    let data = Data("""
      [
        {"trackName":"Love Options","artistName":"BESTie","duration":null,"syncedLyrics":"[00:01]Missing duration"},
        {"trackName":"Love Options","artistName":"BESTIE","duration":194,"syncedLyrics":"[00:01]Alternate"},
        null,
        {"trackName":"Love Options","artistName":"BESTie","duration":192,"syncedLyrics":"[00:01]Fixture"},
        {"duration":"unknown"}
      ]
      """.utf8)
    let result = try XCTUnwrap(query.bestMatch(in: data))
    XCTAssertTrue(result.timed)
    XCTAssertEqual(result.lines.first?.text, "Fixture")
    XCTAssertThrowsError(try query.bestMatch(in: Data("not JSON".utf8)))
  }
}

extension NotchTests {
  func testNotchPronunciation() throws {
    let req = try Translation.request(text: "你好", target: "en", readings: true)
    let query = URLComponents(url: try XCTUnwrap(req.url), resolvingAgainstBaseURL: false)
    XCTAssertEqual(query?.queryItems?.filter { $0.name == "dt" }.compactMap(\.value), ["t", "rm"])
    let data = Data(#"[[["Hello world","你好"],[null,null,null,"Nǐ hǎo"]],null,"zh-CN"]"#.utf8)
    let value = try SpokenTranslation.parse(data, input: "你好", source: "auto", target: "en")
    XCTAssertEqual(value.language, "zh-CN")
    XCTAssertEqual(value.inputReading, "Nǐ hǎo")
    XCTAssertEqual(value.outputReading, "/həˈloʊ wɝld/")
    let reverse = Data(#"[[["你好","hello"],[null,null,"Nǐ hǎo","hello"]],null,"en"]"#.utf8)
    XCTAssertEqual(try SpokenTranslation.parse(reverse, input: "hello", source: "en", target: "zh-CN").outputReading, "Nǐ hǎo")
  }

  @MainActor func testTranslationCardAndSwap() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let session = NotchTranslationSession()
    session.target = "zh-CN"
    session.input = "Hello"
    session.result = SpokenTranslation(text: "你好", language: "en", inputReading: "/həˈloʊ/", outputReading: "Nǐ hǎo")
    let view = NSHostingView(rootView: NotchTranslation(session: session, store: store)
      .frame(width: 628, height: 194).background(.black)
      .environment(\.colorScheme, .dark).environment(\.locale, Locale(identifier: "vi")))
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 628, height: 194),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.contentView = view
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(580))
    XCTAssertEqual(view.bounds.size, CGSize(width: 628, height: 194))
    let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let attachment = XCTAttachment(data: try XCTUnwrap(rep.representation(using: .png, properties: [:])),
                                  uniformTypeIdentifier: "public.png")
    attachment.lifetime = .keepAlways
    add(attachment)
    session.swap()
    XCTAssertEqual(session.input, "你好")
    XCTAssertEqual(session.target, "en")
    XCTAssertEqual(session.result?.outputReading, "/həˈloʊ/")
    session.input = "new"
    XCTAssertNil(session.result)
  }
}

extension NotchTests {
  func testNotchTranslationRetriesWithoutReadings() async throws {
    var requests = [URLRequest]()
    let result = try await SpokenTranslation.resolve(input: "hello. im huy", source: "en", target: "vi") {
      requests.append($0)
      if requests.count == 1 { return Data("[]".utf8) }
      return Data(#"[[["Xin chào. ","hello. "],["tôi huy","im huy"]],null,"en"]"#.utf8)
    }
    XCTAssertEqual(result.text, "Xin chào. tôi huy")
    XCTAssertEqual(requests.map { $0.url?.host }, ["translate.googleapis.com", "translate.google.com"])
    XCTAssertFalse(requests.last?.url?.absoluteString.contains("dt=rm") ?? true)
  }
}

extension NotchTests {
  @MainActor func testTranslationReturnAndShiftReturn() throws {
    let model = Notch()
    model.expanded = true
    model.tab = .translate
    let panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
                           styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.model = model
    let editor = NSTextView(frame: panel.contentView!.bounds)
    editor.string = "hello"
    editor.setSelectedRange(NSRange(location: 5, length: 0))
    panel.contentView = editor
    XCTAssertTrue(panel.makeFirstResponder(editor))
    func press(_ flags: NSEvent.ModifierFlags) throws {
      let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber, context: nil,
        characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
      panel.sendEvent(event)
    }
    try press(.shift)
    XCTAssertEqual(editor.string, "hello\n")
    XCTAssertNil(model.translator.task)
    try press([])
    defer { model.translator.reset() }
    XCTAssertEqual(model.translator.input, "hello\n")
    XCTAssertNotNil(model.translator.task)
    XCTAssertEqual(editor.string, "hello\n")
  }
}

private final class TranslationLimitStub: URLProtocol {
  static let requests = NSLock()
  nonisolated(unsafe) static var count = 0
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    Self.requests.withLock { Self.count += 1 }
    let response = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil,
                                   headerFields: ["Retry-After": "120"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

extension NotchTests {
  func testTranslation429StopsRetryAndNextRequest() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [TranslationLimitStub.self]
    let network = TranslationNetwork(session: URLSession(configuration: config))
    TranslationLimitStub.requests.withLock { TranslationLimitStub.count = 0 }
    for _ in 0..<2 {
      do {
        _ = try await SpokenTranslation.resolve(input: "hello", source: "auto", target: "vi") {
          try await network.load($0)
        }
        XCTFail("Expected rate limit")
      } catch is TranslationNetwork.RateLimited {}
    }
    XCTAssertEqual(TranslationLimitStub.requests.withLock { TranslationLimitStub.count }, 1)
    let now = Date(timeIntervalSince1970: 0)
    XCTAssertEqual(TranslationNetwork.retryDate("120", now: now).timeIntervalSince(now), 120)
    XCTAssertEqual(TranslationNetwork.retryDate("Thu, 01 Jan 1970 00:03:00 GMT", now: now).timeIntervalSince(now), 180)
    XCTAssertEqual(TranslationNetwork.retryDate(nil, now: now).timeIntervalSince(now), 60)
  }

  func testShortTranslationLanguageDetection() {
    XCTAssertEqual(SpokenTranslation.detect("hello"), "en")
    XCTAssertEqual(SpokenTranslation.detect("hello. im huy"), "en")
    XCTAssertEqual(SpokenTranslation.detect("Xin chào"), "vi")
    XCTAssertEqual(SpokenTranslation.detect("hola"), "es")
    XCTAssertEqual(SpokenTranslation.detect("bonjour"), "fr")
  }

  @MainActor func testInstalledEnglishVietnameseTranslation() async throws {
    guard let result = try await SpokenTranslation.local(input: "hello", source: "auto", target: "vi")
    else { throw XCTSkip("Requires installed English and Vietnamese translation packs") }
    XCTAssertEqual(result.language, "en")
    XCTAssertTrue(result.text.lowercased().contains("chào"), result.text)
    XCTAssertNotNil(result.inputReading)

    let model = Notch()
    model.tab = .translate
    model.expanded = true
    model.translator.target = "vi"
    let panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
                           styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    panel.model = model
    let editor = NSTextView(frame: panel.contentView!.bounds)
    panel.contentView = editor
    XCTAssertTrue(panel.makeFirstResponder(editor))
    for input in ["hello", "hello. im huy"] {
      editor.string = input
      let enter = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
        characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
      panel.sendEvent(enter)
      let task = try XCTUnwrap(model.translator.task)
      await task.value
      XCTAssertNil(model.translator.failure)
      let translated = try XCTUnwrap(model.translator.result)
      XCTAssertEqual(translated.language, "en")
      XCTAssertTrue(translated.text.lowercased().contains("chào"), translated.text)
    }
  }
}

extension NotchTests {
  func testCardCometsStayOppositeThroughRoundedCorners() {
    let size = CGSize(width: 175, height: 143)
    let orbit = CardOrbit(size: size)
    var last = orbit.point(-1)
    for i in -1000...4000 {
      let phase = Double(i) / 1000
      let p = orbit.point(phase)
      let opposite = orbit.point(phase + 2)
      XCTAssertEqual(p.x + opposite.x, size.width, accuracy: 0.001)
      XCTAssertEqual(p.y + opposite.y, size.height, accuracy: 0.001)
      XCTAssertLessThan(hypot(p.x - last.x, p.y - last.y), 0.18)
      XCTAssertEqual(hypot(max(0, abs(p.x - 87.5) - 73.5), max(0, abs(p.y - 71.5) - 57.5)), 12.5, accuracy: 0.001)
      last = p
    }
  }
}

extension NotchTests {
  func testExternalPlayersAndSourceSelection() throws {
    let paused = try XCTUnwrap(MediaState(app: .youtubeMusic, data: Data(
      #"{"title":"Demo","artist":"Example","songDuration":90,"elapsedSeconds":102,"isPaused":true}"#.utf8)))
    let playing = try XCTUnwrap(MediaState(app: .vivaldi, data: Data(
      #"{"title":"Clip","service":"YouTube","videoId":"abc01234567","isPaused":false}"#.utf8)))
    XCTAssertEqual(paused.position, 90)
    XCTAssertFalse(paused.playing)
    XCTAssertEqual(playing.service, "YouTube")
    XCTAssertEqual(playing.duration, 0)
    XCTAssertEqual(Media.preferred([paused, playing], current: .youtubeMusic), playing)
    XCTAssertEqual(Media.preferred([paused], current: nil), paused)
    XCTAssertNil(MediaState(app: .youtubeMusic, data: Data("{}".utf8)))
    XCTAssertNil(Media.Action.shuffle.script(for: .vlc))
    XCTAssertTrue(Media.Action.toggle.script(for: .vlc)?.contains("org.videolan.vlc") == true)
    XCTAssertTrue(Media.Action.seek(40).script(for: .vlc)?.contains("set current time to 40") == true)
    XCTAssertNil(Media.Action.seek(.infinity).script(for: .vlc))
    XCTAssertNil(DesktopMusic.endpoint(.seek(.nan)))
    XCTAssertEqual(DesktopMusic.endpoint(.seek(45))?.1, 45)
    XCTAssertEqual(DesktopMusic.endpoint(.toggle)?.0, "toggle-play")
    XCTAssertFalse(playing.app.supportsLyrics)
    XCTAssertFalse(paused.app.supportsLyrics)
  }

  func testBrowserPlaybackTargetsAndCommands() throws {
    XCTAssertNil(BrowserMedia.script(.music))
    XCTAssertNil(BrowserMedia.javascript(action: .next, videoID: "invalid'ID!"))
    XCTAssertNil(BrowserMedia.javascript(action: .toggle))
    XCTAssertNil(BrowserMedia.javascript(action: .seek(-1), videoID: "abc01234567"))
    for app in MediaApp.allCases where app.browser {
      let script = try XCTUnwrap(BrowserMedia.script(app, action: .toggle, videoID: "abc01234567"))
      XCTAssertTrue(script.contains(app.bundleID))
      XCTAssertTrue(script.contains("https://music.youtube.com/watch?"))
      XCTAssertTrue(script.contains("https://www.youtube.com/watch?"))
      XCTAssertTrue(script.contains("id !== 'abc01234567'"))
      XCTAssertTrue(script.contains(app == .safari ? "do JavaScript" : "execute playerTab javascript"))
    }
  }
}
