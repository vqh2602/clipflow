import AppKit
import Network
import XCTest

@testable import ClipFlow

final class SyncTests: XCTestCase {
  @MainActor func testTwoLibraries() async throws {
    let suite = UUID().uuidString
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let board = NSPasteboard.withUniqueName()
    let senderBoard = NSPasteboard.withUniqueName()
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer {
      defaults.removePersistentDomain(forName: suite)
      board.releaseGlobally()
      senderBoard.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    var options = SharingOptions()
    options.enabled = true
    options.connectedNotice = false
    defaults.set(try JSONEncoder().encode(options), forKey: "sharing.v2")
    let sender = Sharing(defaults: defaults, saveTrust: { _ in })
    let receiver = Sharing(defaults: defaults, saveTrust: { _ in })
    let a = Store(
      storage: Storage(directory: root.appendingPathComponent("a")), board: senderBoard,
      sharing: sender)
    let b = Store(
      storage: Storage(directory: root.appendingPathComponent("b")), board: board, sharing: receiver
    )
    let sample = Clip(content: "sample clip", kind: "text", pinned: true, folders: ["Work"])
    XCTAssertTrue(
      a.update {
        $0.folders.insert("Work")
        $0.clips = [sample]
        $0.vault = Data([1, 2, 3])
      })
    let alice = try LANIdentity()
    let bob = try LANIdentity()
    let params = try LANLink.server(bob)
    params.requiredInterfaceType = .loopback
    let server = try NWListener(using: params)
    defer {
      server.cancel()
      sender.stop()
      receiver.stop()
    }
    server.newConnectionHandler = { conn in
      DispatchQueue.main.async {
        do { try receiver.attach(LANLink(identity: bob, name: "B", incoming: conn)) } catch {
          XCTFail(error.localizedDescription)
        }
      }
    }
    server.stateUpdateHandler = { state in
      guard case .ready = state, let port = server.port else { return }
      DispatchQueue.main.async {
        do {
          try sender.attach(
            LANLink(
              identity: alice, name: "A", endpoint: .hostPort(host: "127.0.0.1", port: port),
              expected: bob.id, pin: nil))
        } catch { XCTFail(error.localizedDescription) }
      }
    }
    server.start(queue: .main)
    func waitFor(_ check: () -> Bool) async throws {
      for _ in 0..<300 {
        if check() { return }
        try await Task.sleep(for: .milliseconds(10))
      }
      XCTFail("Timeout: " + sender.error + " / " + receiver.error)
    }
    try await waitFor {
      sender.link(bob.id)?.challenge != nil && receiver.link(alice.id)?.challenge != nil
    }
    let outbound = try XCTUnwrap(sender.link(bob.id))
    let inbound = try XCTUnwrap(receiver.link(alice.id))
    XCTAssertEqual(outbound.challenge?.code, inbound.challenge?.code)
    XCTAssertNotNil(outbound.pairingDeadline)
    XCTAssertEqual(outbound.challenge?.peer.appVersion, Release.current)
    outbound.confirm()
    try await Task.sleep(for: .milliseconds(80))
    XCTAssertFalse(outbound.ready)
    XCTAssertTrue(b.library.clips.isEmpty)
    inbound.confirm()
    try await waitFor { sender.pending[outbound.id]?.delivered.contains(sample.id) == true }
    XCTAssertNil(outbound.pairingDeadline)
    XCTAssertEqual(b.library.clips.first?.folders, ["Work"])
    XCTAssertEqual(b.library.clips.first?.pinned, true)
    XCTAssertNil(b.library.vault)
    XCTAssertNil(board.string(forType: .string))
    a.modify(sample) { $0.pinned = false }
    try await waitFor { b.library.clips.first?.pinned == false }
    XCTAssertNil(board.string(forType: .string))
    sender.broadcast(sample)
    try await waitFor { board.string(forType: .string) == "sample clip" }
    XCTAssertEqual(b.library.clips.count, 1)
    a.folder = "Work"
    let stableID = a.library.folderID("Work")
    XCTAssertTrue(a.renameCollection("Work", to: "Draft"))
    XCTAssertTrue(a.renameCollection("Draft", to: "Intermediate"))
    XCTAssertTrue(a.renameCollection("Intermediate", to: "Projects"))
    XCTAssertEqual(a.folder, "Projects")
    XCTAssertEqual(a.library.folderID("Projects"), stableID)
    try await waitFor {
      b.library.folders.contains("Projects") && !b.library.folders.contains("Work")
        && b.library.clips.first?.folders == ["Projects"]
    }
    try await waitFor {
      sender.pending[outbound.id]?.jobs.isEmpty == true
        && sender.pending[outbound.id]?.message == nil
    }
    XCTAssertEqual(b.library.folders, ["Projects"])
    XCTAssertTrue(a.createCollection("Work", icon: "briefcase"))
    XCTAssertNotEqual(a.library.folderID("Work"), stableID)
    try await waitFor { b.library.folderIcon("Work") == "briefcase" }
    XCTAssertTrue(a.update { $0.setFolderIcon("🚀", for: "Work") })
    try await waitFor { b.library.folderIcon("Work") == "🚀" }
    XCTAssertTrue(a.update { $0.changeFolder("Projects", to: nil) })
    try await waitFor { !b.library.folders.contains("Projects") }
    XCTAssertTrue(b.library.folders.contains("Work"))
    XCTAssertTrue(b.library.clips.first?.folders.isEmpty == true)
    try await waitFor {
      sender.loadCheckpoint(for: bob.id).collections.values.contains("Work")
        && sender.pending[outbound.id]?.message == nil
        && sender.pending[outbound.id]?.jobs.isEmpty == true
    }
    let prior = try XCTUnwrap(sender.loadCheckpoint(for: bob.id).clips[sample.id])
    board.clearContents()
    board.setString("Local clipboard", forType: .string)
    // Change the library without broadcasting to model a change while disconnected.
    XCTAssertTrue(
      a.update(remote: true) {
        $0.changeFolder("Work", to: nil)
        $0.clips[0].pinned = true
      })
    sender.sync(outbound)
    try await waitFor {
      !b.library.folders.contains("Work") && b.library.clips.first?.pinned == true
        && sender.loadCheckpoint(for: bob.id).clips[sample.id] != prior
    }
    XCTAssertEqual(board.string(forType: .string), "Local clipboard")
    XCTAssertEqual(b.library.clips.count, 1)
    XCTAssertTrue(sender.loadCheckpoint(for: bob.id).collections.isEmpty)
    sender.sync(outbound)
    XCTAssertTrue(sender.pending[outbound.id]?.jobs.isEmpty == true)
    XCTAssertNil(sender.pending[outbound.id]?.message)
    sender.block(bob.id)
    XCTAssertTrue(sender.trusted[bob.id]?.blocked == true)
    XCTAssertTrue(sender.connected.isEmpty)
  }
}

extension SyncTests {
  func testSharingStatusShowsUnknownAndExpiredStates() {
    XCTAssertEqual(SharingDisplay.quality(latency: nil, connected: true), "not_available")
    XCTAssertEqual(SharingDisplay.quality(latency: 18, connected: true), "quality_excellent")
    XCTAssertEqual(SharingDisplay.quality(latency: 60, connected: true), "quality_good")
    XCTAssertEqual(SharingDisplay.quality(latency: 150, connected: true), "quality_fair")
    XCTAssertEqual(SharingDisplay.quality(latency: 151, connected: true), "quality_poor")
    XCTAssertEqual(SharingDisplay.quality(latency: 20, connected: false), "quality_offline")
    let now = Date()
    XCTAssertEqual(SharingDisplay.seconds(until: now.addingTimeInterval(1.1), now: now), 2)
    XCTAssertEqual(SharingDisplay.seconds(until: now.addingTimeInterval(-5), now: now), 0)
  }
}

extension SyncTests {
  func testReconnectScheduleMatchesFlutterBoundaries() {
    let attempts = 1...5
    XCTAssertEqual(
      attempts.compactMap {
        ReconnectSchedule.delay(attempt: $0, preferred: true, immediate: false)
      },
      [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(16)])
    XCTAssertEqual(
      ReconnectSchedule.delay(attempt: 1, preferred: false, immediate: true), .milliseconds(600))
    XCTAssertEqual(
      ReconnectSchedule.delay(attempt: 2, preferred: false, immediate: false), .milliseconds(2600))
    XCTAssertNil(ReconnectSchedule.delay(attempt: 6, preferred: true, immediate: false))
  }
}
