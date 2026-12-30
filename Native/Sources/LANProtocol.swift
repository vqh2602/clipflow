import CryptoKit
import Foundation
import Network
import Security

typealias Packet = [String: Any]
enum LANError: Error { case malformed, untrusted, oversize, certificate, closed }
enum LANWire {
  static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
  static func bytes(_ count: Int) throws -> Data {
    var bytes = [UInt8](repeating: 0, count: count)
    guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else {
      throw LANError.certificate
    }
    return Data(bytes)
  }
  static func frame(_ packet: Packet, limit: Int) throws -> Data {
    let body = try JSONSerialization.data(withJSONObject: packet, options: .withoutEscapingSlashes)
    guard body.count <= limit, let length = UInt32(exactly: body.count) else {
      throw LANError.oversize
    }
    return withUnsafeBytes(of: length.bigEndian) { Data($0) } + body
  }
  static func size(_ header: Data, limit: Int) throws -> Int {
    guard header.count == 4 else { throw LANError.malformed }
    let n = header.reduce(0) { $0 * 256 + Int($1) }
    guard n > 0, n <= limit else { throw LANError.oversize }
    return n
  }
  static func canonical(_ a: Packet, _ b: Packet) throws -> Data {
    // Dart's jsonEncode preserves map insertion order. Sorted-key JSON would sign different bytes.
    let fields = [
      "deviceId", "identityKey", "ephemeralKey", "nonce", "protocolVersion", "timestamp",
    ]
    func entry(_ hello: Packet) throws -> String {
      let pairs = try fields.map { key -> String in
        guard let value = hello[key] else { throw LANError.malformed }
        let encoded = try JSONSerialization.data(
          withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return "\"" + key + "\":" + String(decoding: encoded, as: UTF8.self)
      }
      return "{" + pairs.joined(separator: ",") + "}"
    }
    guard let left = a["deviceId"] as? String, let right = b["deviceId"] as? String, left != right
    else { throw LANError.malformed }
    let sorted = left < right ? [a, b] : [b, a]
    return try Data(("[" + sorted.map(entry).joined(separator: ",") + "]").utf8)
  }
}
struct LANIdentity: Codable {
  let id: String
  let signingKey: Data
  let tlsKey: Data
  let certificate: Data
  init() throws {
    id = try LANWire.bytes(18).base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
    signingKey = Curve25519.Signing.PrivateKey().rawRepresentation
    let key = P256.Signing.PrivateKey()
    tlsKey = key.x963Representation
    certificate = try LocalCertificate.issue(key)
  }
  static func load() throws -> Self {
    let saved = try Keyring.get("lan.identity.v2")
    if !saved.isEmpty { return try JSONDecoder().decode(Self.self, from: Data(saved.utf8)) }
    let identity = try Self()
    try Keyring.set(
      String(decoding: try JSONEncoder().encode(identity), as: UTF8.self),
      account: "lan.identity.v2")
    return identity
  }
  func serverIdentity() throws -> sec_identity_t {
    let attributes =
      [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
      as CFDictionary
    guard let key = SecKeyCreateWithData(tlsKey as CFData, attributes, nil),
      let cert = SecCertificateCreateWithData(nil, certificate as CFData),
      let identity = SecIdentityCreate(nil, cert, key), let result = sec_identity_create(identity)
    else { throw LANError.certificate }
    return result
  }
}
// Small self-signed X.509 leaf for Network.framework. Pairing authenticates the Ed25519 identity.
private enum LocalCertificate {
  static func field(_ tag: UInt8, _ body: Data) -> Data {
    let count = body.count
    let length: [UInt8] =
      count < 128
      ? [UInt8(count)]
      : count < 256 ? [129, UInt8(count)] : [130, UInt8(count >> 8), UInt8(count & 255)]
    return Data([tag] + length) + body
  }
  static func issue(_ key: P256.Signing.PrivateKey) throws -> Data {
    let alg = Data([0x30, 10, 6, 8, 42, 134, 72, 206, 61, 4, 3, 2])
    let name = field(
      48, field(49, field(48, Data([6, 3, 85, 4, 3]) + field(12, Data("ClipFlow".utf8)))))
    let dates = field(
      48, field(23, Data("240101000000Z".utf8)) + field(23, Data("491231235959Z".utf8)))
    var body = Data([160, 3, 2, 1, 2])
    body += field(2, Data([1]) + (try LANWire.bytes(15)))
    body += alg
    body += name
    body += dates
    body += name
    body += key.publicKey.derRepresentation
    let tbs = field(48, body)
    let signature = try key.signature(for: tbs)
    return field(48, tbs + alg + field(3, Data([0]) + signature.derRepresentation))
  }
}
struct LANPeer: Codable, Identifiable {
  let id: String
  var name: String
  var platform: String
  var key: Data
  var fingerprint: Data?
  var blocked = false
  var appVersion: String? = nil
}
struct LANHandshake {
  let identity: LANIdentity
  let exchange = Curve25519.KeyAgreement.PrivateKey()
  let hello: Packet
  init(_ identity: LANIdentity, name: String) throws {
    self.identity = identity
    let signer = try Curve25519.Signing.PrivateKey(rawRepresentation: identity.signingKey)
    hello = [
      "type": "hello", "deviceId": identity.id, "deviceName": name, "platform": "macos",
      "appVersion": Release.current, "protocolVersion": "2",
      "identityKey": signer.publicKey.rawRepresentation.base64EncodedString(),
      "ephemeralKey": exchange.publicKey.rawRepresentation.base64EncodedString(),
      "nonce": try LANWire.bytes(24).base64EncodedString(), "timestamp": LANWire.now,
    ]
  }
  func accept(_ message: Packet, expected: String?, trusted: [String: LANPeer], fingerprint: Data?)
    throws -> LANChallenge
  {
    func data(_ key: String, _ length: Int) throws -> Data {
      guard let raw = message[key] as? String, let bytes = Data(base64Encoded: raw),
        bytes.count == length
      else { throw LANError.malformed }
      return bytes
    }
    guard message["type"] as? String == "hello", message["protocolVersion"] as? String == "2",
      let id = message["deviceId"] as? String, id != identity.id,
      id.wholeMatch(of: #/[a-zA-Z0-9_-]{1,100}/#) != nil,
      expected == nil || expected == id,
      let name = message["deviceName"] as? String, name.utf8.count <= 256,
      let platform = message["platform"] as? String, platform.utf8.count <= 64,
      let stamp = message["timestamp"] as? Int64, abs(Double(stamp) - Double(LANWire.now)) <= 120000
    else { throw LANError.malformed }
    let key = try data("identityKey", 32)
    _ = try data("nonce", 24)
    if let known = trusted[id] {
      guard !known.blocked, known.key == key else { throw LANError.untrusted }
      if let pin = known.fingerprint, let fingerprint, pin != fingerprint {
        throw LANError.untrusted
      }
    }
    let shared = try exchange.sharedSecretFromKeyAgreement(
      with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: data("ephemeralKey", 32)))
    let transcript = try LANWire.canonical(hello, message)
    let digest = SHA256.hash(data: shared.withUnsafeBytes { Data($0) } + transcript)
    let number = digest.prefix(4).reduce(0) { $0 * 256 + Int($1) } % 1_000_000
    let signature = try Curve25519.Signing.PrivateKey(rawRepresentation: identity.signingKey)
      .signature(for: transcript)
    let peer = LANPeer(
      id: id, name: name, platform: platform, key: key,
      fingerprint: fingerprint ?? trusted[id]?.fingerprint,
      appVersion: (message["appVersion"] as? String).map { String($0.prefix(32)) })
    return LANChallenge(
      peer: peer, code: trusted[id] == nil ? String(format: "%06d", number) : nil,
      transcript: transcript, signature: signature)
  }
}
struct LANChallenge {
  let peer: LANPeer
  let code: String?
  let transcript: Data
  let signature: Data
  var kind: String { code == nil ? "auth" : "pair_confirm" }
  var proof: Packet { ["type": kind, "signature": signature.base64EncodedString()] }
  func verify(_ message: Packet) throws {
    guard message["type"] as? String == kind, let encoded = message["signature"] as? String,
      let sig = Data(base64Encoded: encoded),
      try Curve25519.Signing.PublicKey(rawRepresentation: peer.key).isValidSignature(
        sig, for: transcript)
    else { throw LANError.untrusted }
  }
}
