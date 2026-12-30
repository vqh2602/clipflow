import AppKit
import XCTest

@testable import ClipFlow

final class ChatHistoryTests: XCTestCase {
  func testRetentionAndPinnedSessions() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let file = root.appending(path: "history.plist")
    defer { try? FileManager.default.removeItem(at: root) }
    var book = ChatBook()
    let now = Date()
    book.current.turns = (0..<30).map {
      ModelTurn(role: "user", text: "item \($0)", timestamp: now)
    }
    book.current.pinned = true
    try book.write(file, now: now)
    let current = try ChatBook.read(file, now: now).current
    XCTAssertEqual(current.turns.count, 24)
    XCTAssertEqual(current.turns.first?.text, "item 6")
    XCTAssertTrue(
      try ChatBook.read(file, now: now.addingTimeInterval(7 * 86400)).current.turns.isEmpty)
    for i in 1...25 {
      book.switchTo(SavedChat(turns: [ModelTurn(role: "user", text: "Question \(i)")]))
    }
    XCTAssertEqual(book.saved.count, 20)
    XCTAssertTrue(book.saved[0].pinned)
    XCTAssertEqual(book.saved[1].title, "Question 24")
    let selected = book.saved[1]
    book.switchTo(selected)
    XCTAssertEqual(book.current.id, selected.id)
    XCTAssertFalse(book.saved.contains { $0.id == selected.id })
  }
  @MainActor func testRestoreReferencesAndExcludeSensitive() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let store = Store(storage: Storage(directory: root), board: board)
    let item = Clip(content: "https://example.com/private-path", kind: "url")
    XCTAssertTrue(store.update { $0.record(item) })
    let chat = Conversation()
    chat.loadBook(store, selected: nil)
    chat.route("show links", store: store) { XCTFail("Unexpected model request") }
    for _ in 0..<250 where chat.busy { try await Task.sleep(for: .milliseconds(8)) }
    XCTAssertEqual(chat.activeIDs, [item.id])
    chat.persist()
    let bytes = try Data(contentsOf: store.chatFile)
    XCTAssertNil(bytes.range(of: Data(item.content.utf8)))
    let restored = Conversation()
    restored.loadBook(store, selected: nil)
    XCTAssertEqual(restored.activeIDs, [item.id])
    XCTAssertEqual(restored.turns, chat.turns)
    XCTAssertNil(restored.pending)
    restored.switchChat(store)
    XCTAssertTrue(restored.activeIDs.isEmpty)
    XCTAssertEqual(restored.book.saved.count, 1)
    let before = try Data(contentsOf: store.chatFile)
    let hidden = Conversation()
    hidden.loadBook(store, selected: Clip(content: "123456", kind: "text"))
    hidden.turns.append(ModelTurn(role: "user", text: "secret"))
    hidden.persist()
    XCTAssertEqual(try Data(contentsOf: store.chatFile), before)
  }
}
