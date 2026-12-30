import Network
import XCTest

@testable import ClipFlow

final class LoopbackTests: XCTestCase {
  @MainActor func testTLSRoundTrip() async throws {
    let one = try LANIdentity()
    let two = try LANIdentity()
    let params = try LANLink.server(one)
    params.requiredInterfaceType = .loopback
    let listener = try NWListener(using: params)
    var incoming: LANLink?
    var outgoing: LANLink?
    var codes = [String]()
    let done = expectation(description: "authenticated packet and acknowledgement")
    func configure(_ link: LANLink) {
      link.request = { [weak link] challenge in
        guard let code = challenge.code else { return false }
        codes.append(code)
        link?.confirm()
        return true
      }
      link.authorize = { _ in }
      link.onClose = { error in if let error { XCTFail("TLS closed: \(error)") } }
    }
    listener.newConnectionHandler = { connection in
      DispatchQueue.main.async {
        do {
          let link = try LANLink(identity: one, name: "Receiver", incoming: connection)
          incoming = link
          configure(link)
          link.onPacket = { [weak link] packet in
            XCTAssertEqual(packet["text"] as? String, "Xin chào")
            link?.send(["type": "ack", "ok": true])
          }
          link.start()
        } catch { XCTFail(String(describing: error)) }
      }
    }
    listener.stateUpdateHandler = { state in
      DispatchQueue.main.async {
        guard case .ready = state, let port = listener.port else { return }
        do {
          let link = try LANLink(
            identity: two, name: "Sender", endpoint: .hostPort(host: "127.0.0.1", port: port),
            expected: one.id, pin: nil)
          outgoing = link
          configure(link)
          link.onReady = { [weak link] in link?.send(["type": "clipboard", "text": "Xin chào"]) }
          link.onPacket = { packet in
            XCTAssertEqual(packet["ok"] as? Bool, true)
            done.fulfill()
          }
          link.start()
        } catch { XCTFail(String(describing: error)) }
      }
    }
    listener.start(queue: .main)
    await fulfillment(of: [done], timeout: 12)
    XCTAssertEqual(codes.count, 2)
    XCTAssertEqual(codes.first, codes.last)
    outgoing?.close()
    incoming?.close()
    listener.cancel()
  }
}
