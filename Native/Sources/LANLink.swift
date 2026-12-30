import CryptoKit
import Foundation
import Network
import Security

@MainActor final class LANLink: Identifiable {
  let id = UUID()
  let connection: NWConnection
  let expected: String?
  let local: LANHandshake
  private var outgoing = false
  private final class CertificateBox: @unchecked Sendable { var value: Data? }
  private let box: CertificateBox
  private var fingerprint: Data? { box.value }
  private(set) var challenge: LANChallenge?
  private(set) var ready = false
  private(set) var closed = false
  private(set) var localOK = false
  private var remoteOK = false
  private var timeout: Task<Void, Never>?
  private var deadline = Date.distantPast
  var maxBytes = 30 * 1_048_576
  var trust: () -> [String: LANPeer] = { [:] }
  var request: (LANChallenge) -> Bool = { _ in false }
  var authorize: (LANPeer) throws -> Void = { _ in throw LANError.untrusted }
  var onReady: () -> Void = {}
  var onPacket: (Packet) throws -> Void = { _ in }
  var onClose: (Error?) -> Void = { _ in }
  var pairingDeadline: Date? {
    challenge?.code != nil && !ready && !closed ? deadline : nil
  }
  var peerID: String? { challenge?.peer.id ?? expected }
  static func server(_ identity: LANIdentity) throws -> NWParameters {
    let tls = NWProtocolTLS.Options()
    sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
    sec_protocol_options_set_local_identity(
      tls.securityProtocolOptions, try identity.serverIdentity())
    return NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
  }
  init(identity: LANIdentity, name: String, incoming: NWConnection) throws {
    local = try LANHandshake(identity, name: name)
    connection = incoming
    expected = nil
    box = CertificateBox()
  }
  init(identity: LANIdentity, name: String, endpoint: NWEndpoint, expected: String?, pin: Data?)
    throws
  {
    local = try LANHandshake(identity, name: name)
    self.expected = expected
    let tls = NWProtocolTLS.Options()
    sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
    let holder = CertificateBox()
    box = holder
    outgoing = true
    // Configure verification before start. First contact is authenticated by both users comparing the signed transcript code.
    sec_protocol_options_set_verify_block(
      tls.securityProtocolOptions,
      { _, trust, complete in
        let certs =
          SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue())
          as? [SecCertificate]
        guard let leaf = certs?.first else {
          complete(false)
          return
        }
        let digest = Data(SHA256.hash(data: SecCertificateCopyData(leaf) as Data))
        DispatchQueue.main.async {
          holder.value = digest
          complete(pin == nil || digest == pin)
        }
      }, DispatchQueue.global())
    connection = NWConnection(to: endpoint, using: Self.client(tls))
  }
  static func client(_ tls: NWProtocolTLS.Options) -> NWParameters {
    NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
  }
  func start() {
    expire(10)
    connection.stateUpdateHandler = { [weak self] state in
      DispatchQueue.main.async {
        guard let self, !self.closed else { return }
        switch state {
        case .ready:
          self.send(self.local.hello)
          self.read()
        case .failed(let error): self.close(error)
        case .cancelled: self.close()
        default: break
        }
      }
    }
    connection.start(queue: .main)
  }
  func expire(_ seconds: Int) {
    timeout?.cancel()
    deadline = Date().addingTimeInterval(Double(seconds))
    timeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled { self?.close(LANError.closed) }
    }
  }
  func close(_ error: Error? = nil) {
    guard !closed else { return }
    closed = true
    ready = false
    timeout?.cancel()
    connection.cancel()
    onClose(error)
  }
  func send(_ packet: Packet) {
    guard !closed else { return }
    do {
      let bytes = try LANWire.frame(packet, limit: maxBytes)
      connection.send(
        content: bytes,
        completion: .contentProcessed { [weak self] error in
          if let error { DispatchQueue.main.async { self?.close(error) } }
        })
    } catch { close(error) }
  }
  func read() {
    guard !closed else { return }
    receive(4) { link, header in
      let count = try LANWire.size(header, limit: link.ready ? link.maxBytes : 16384)
      link.receive(count) { link, body in
        guard let packet = try JSONSerialization.jsonObject(with: body) as? Packet else {
          throw LANError.malformed
        }
        try link.handle(packet)
        link.read()
      }
    }
  }
  private func receive(_ n: Int, _ completion: @escaping (LANLink, Data) throws -> Void) {
    connection.receive(minimumIncompleteLength: n, maximumLength: n) {
      [weak self] data, _, _, error in
      DispatchQueue.main.async {
        guard let self, !self.closed else { return }
        guard let data, data.count == n else {
          self.close(error)
          return
        }
        do { try completion(self, data) } catch { self.close(error) }
      }
    }
  }
  private func handle(_ message: Packet) throws {
    if ready {
      try onPacket(message)
      return
    }
    guard Date() < deadline else { throw LANError.closed }
    if let challenge {
      guard !remoteOK else { throw LANError.untrusted }
      try challenge.verify(message)
      remoteOK = true
      try finish()
    } else {
      if outgoing && fingerprint == nil { throw LANError.certificate }
      let candidate = try local.accept(
        message, expected: expected, trusted: trust(), fingerprint: fingerprint)
      challenge = candidate
      expire(candidate.code == nil ? 8 : 60)
      guard request(candidate) else { throw LANError.untrusted }
      if candidate.code == nil { confirm() }
    }
  }
  func confirm() {
    guard let challenge, !closed, !localOK, Date() < deadline else { return }
    localOK = true
    send(challenge.proof)
    do { try finish() } catch { close(error) }
  }
  private func finish() throws {
    guard let challenge, remoteOK, localOK, !closed, !ready else { return }
    try authorize(challenge.peer)
    ready = true
    timeout?.cancel()
    onReady()
  }
}
