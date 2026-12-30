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
    XCTAssertEqual(config.visibleTabs(aiEnabled: true), [.notes, .ai])
    XCTAssertEqual(config.visibleTabs(aiEnabled: false), [.notes])
    config.tabs.remove(.ai)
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
