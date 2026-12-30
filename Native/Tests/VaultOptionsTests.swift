import AppKit
import CryptoKit
import SwiftUI
import XCTest

@testable import ClipFlow

final class VaultOptionsTests: XCTestCase {
  @MainActor func testPasswordFieldAcceptsInputInMainWindow() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let board = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      try? FileManager.default.removeItem(at: directory)
    }
    let store = Store(storage: Storage(directory: directory), board: board)
    let window = NSWindow(
      contentRect: NSRect(x: 100, y: 100, width: 1050, height: 660),
      styleMask: [.titled], backing: .buffered, defer: false)
    let host = NSHostingView(rootView: MainView(store: store))
    window.contentView = host
    window.alphaValue = 0
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    store.showVault = true

    func passwordField(in root: NSView) -> NSSecureTextField? {
      (root as? NSSecureTextField) ?? root.subviews.lazy.compactMap(passwordField(in:)).first
    }
    var field: NSSecureTextField?
    for _ in 0..<100 {
      field = passwordField(in: host)
      if field?.currentEditor() != nil { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let password = try XCTUnwrap(field)
    XCTAssertTrue(password.isEnabled)
    let editor = try XCTUnwrap(password.currentEditor())
    XCTAssertTrue(editor.isEditable)
    editor.insertText("example-test-password")
    XCTAssertEqual(editor.string, "example-test-password")
  }

  func testOptInWipe() throws {
    let key = SymmetricKey(size: .bits256)
    let salt = Data(repeating: 1, count: 16)
    let original = salt + (try VaultCipher.seal([Clip(content: "sample", kind: "text")], key: key))
    var current: Data? = original
    var options = VaultOptions()
    for _ in 1...6 { XCTAssertFalse(options.registerFailure(&current)) }
    XCTAssertEqual(current, original)
    options = VaultOptions(emptyVault: salt + (try VaultCipher.seal([], key: key)))
    for _ in 1...4 { XCTAssertFalse(options.registerFailure(&current)) }
    XCTAssertEqual(current, original)
    XCTAssertTrue(options.registerFailure(&current))
    XCTAssertEqual(options.failures, 0)
    XCTAssertTrue(try VaultCipher.open(Data(XCTUnwrap(current).dropFirst(16)), key: key).isEmpty)
  }
}
