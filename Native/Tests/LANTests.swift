import CryptoKit
import XCTest

@testable import ClipFlow

final class LANTests: XCTestCase {
  func testPairAndReconnect() throws {
    let a = try LANIdentity()
    let b = try LANIdentity()
    _ = try a.serverIdentity()
    let alice = try LANHandshake(a, name: "A")
    let bob = try LANHandshake(b, name: "B")
    let pin = Data(SHA256.hash(data: b.certificate))
    let left = try alice.accept(bob.hello, expected: b.id, trusted: [:], fingerprint: pin)
    let right = try bob.accept(alice.hello, expected: nil, trusted: [:], fingerprint: nil)
    XCTAssertEqual(left.code, right.code)
    XCTAssertEqual(left.code?.count, 6)
    try left.verify(right.proof)
    try right.verify(left.proof)
    XCTAssertThrowsError(try left.verify(left.proof))
    let next = try LANHandshake(a, name: "A")
    let reconnect = try next.accept(
      bob.hello, expected: b.id, trusted: [b.id: left.peer], fingerprint: pin)
    XCTAssertNil(reconnect.code)
    XCTAssertThrowsError(try reconnect.verify(right.proof))
    XCTAssertThrowsError(
      try next.accept(bob.hello, expected: b.id, trusted: [b.id: left.peer], fingerprint: Data()))
    var blocked = left.peer
    blocked.blocked = true
    XCTAssertThrowsError(
      try next.accept(bob.hello, expected: b.id, trusted: [b.id: blocked], fingerprint: pin))
  }
  func testDartOrderAndFrame() throws {
    var packet: Packet = [
      "deviceId": "z", "identityKey": "a/", "nonce": "n", "timestamp": 123, "ephemeralKey": "ep",
      "protocolVersion": "2",
    ]
    let second = packet
    packet["deviceId"] = "a"
    let expected =
      #"[{"deviceId":"a","identityKey":"a/","ephemeralKey":"ep","nonce":"n","protocolVersion":"2","timestamp":123},{"deviceId":"z","identityKey":"a/","ephemeralKey":"ep","nonce":"n","protocolVersion":"2","timestamp":123}]"#
    XCTAssertEqual(try LANWire.canonical(second, packet), Data(expected.utf8))
    let frame = try LANWire.frame(packet, limit: 1024)
    XCTAssertEqual(try LANWire.size(frame.prefix(4), limit: 1024), frame.count - 4)
    XCTAssertThrowsError(try LANWire.size(Data([255, 255, 255, 255]), limit: 1024))
  }
}
extension LANTests {
  func testCollectionOrderRoundTripsAndKeepsLocalCollectionOrder() throws {
    let body = SharedClip.folder("Zulu", id: "z", sortOrder: 1)
    let frame = try LANWire.frame(body, limit: 1024)
    let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: frame.dropFirst(4)) as? Packet)
    var library = Library()
    library.includeImportedCollection("Local", id: "local", sortOrder: 2)
    library.receiveSharedCollection("Alpha", key: "peer:a", order: 3)
    library.receiveSharedCollection("Zulu", key: "peer:z", order: decoded["sortOrder"] as? Int)
    XCTAssertEqual(library.orderedFolders, ["Zulu", "Local", "Alpha"])
    library.receiveSharedCollection("Local", key: "peer:l", order: 10)
    XCTAssertEqual(library.folderSortOrder("Local"), 2)
    library.receiveSharedCollection("Alpha", key: "peer:a", order: 0)
    XCTAssertEqual(library.orderedFolders, ["Alpha", "Zulu", "Local"])

    let legacy = Data(#"{"clips":{},"collections":{"z":"Zulu"}}"#.utf8)
    var checkpoint = try JSONDecoder().decode(SyncCheckpoint.self, from: legacy)
    XCTAssertNil(checkpoint.collectionSortOrders)
    checkpoint.record(.collection(id: "z", name: "Zulu", sortOrder: 1))
    XCTAssertEqual(checkpoint.collectionSortOrders?["z"], 1)
    checkpoint.record(.collection(id: "z", name: nil, sortOrder: nil))
    XCTAssertNil(checkpoint.collectionSortOrders?["z"])
  }

  func testSharedContentPolicy() throws {
    var options = SharingOptions()
    var policy = HistoryPolicy()
    let packet: Packet = ["text": "hello", "isPinned": true, "collections": [["name": "Work"]]]
    let clip = try SharedClip.parse(packet, options: options, policy: policy, source: "Phone")
    XCTAssertTrue(clip.pinned)
    XCTAssertEqual(clip.folders, ["Work"])
    XCTAssertThrowsError(
      try SharedClip.parse(["text": "123456"], options: options, policy: policy, source: "Phone"))
    XCTAssertEqual(
      try SharedClip.parse(
        ["text": "/tmp/sample"], options: options, policy: policy, source: "Phone"
      ).kind, "text")
    options.images = false
    XCTAssertThrowsError(
      try SharedClip.parse(["image": "AAAA"], options: options, policy: policy, source: "Phone"))
    policy.maximum = 3
    XCTAssertThrowsError(
      try SharedClip.parse(packet, options: options, policy: policy, source: "Phone"))
  }
}
