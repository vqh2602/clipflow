import CryptoKit
import Foundation
import LocalAuthentication

// The private key stays in the Secure Enclave. The persisted representation is bound to this device.
struct DeviceUnlock: Codable, Equatable {
  let device: Data
  let ephemeral: Data
  let sealed: Data
  static var available: Bool {
    SecureEnclave.isAvailable
      && LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
  }
  static func wrappingKey(_ secret: SharedSecret, salt: Data) -> SymmetricKey {
    secret.hkdfDerivedSymmetricKey(
      using: SHA256.self, salt: salt, sharedInfo: Data("com.clipflow.native.vault.touchid.v1".utf8),
      outputByteCount: 32)
  }
  init(key: SymmetricKey, salt: Data) throws {
    var error: Unmanaged<CFError>?
    guard
      let access = SecAccessControlCreateWithFlags(
        nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .userPresence],
        &error)
    else { throw VaultCipher.Failure.invalidKey }
    let hardware = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
    let session = P256.KeyAgreement.PrivateKey()
    let shared = try session.sharedSecretFromKeyAgreement(with: hardware.publicKey)
    let wrapping = Self.wrappingKey(shared, salt: salt)
    device = hardware.dataRepresentation
    ephemeral = session.publicKey.x963Representation
    guard let box = try AES.GCM.seal(key.withUnsafeBytes { Data($0) }, using: wrapping).combined
    else { throw VaultCipher.Failure.invalidKey }
    sealed = box
  }
  func unlock(salt: Data) throws -> SymmetricKey {
    let context = LAContext()
    context.localizedReason = AppLanguage.text("vault_unlock_sub")
    let hardware = try SecureEnclave.P256.KeyAgreement.PrivateKey(
      dataRepresentation: device, authenticationContext: context)
    let other = try P256.KeyAgreement.PublicKey(x963Representation: ephemeral)
    let shared = try hardware.sharedSecretFromKeyAgreement(with: other)
    let data = try AES.GCM.open(
      AES.GCM.SealedBox(combined: sealed), using: Self.wrappingKey(shared, salt: salt))
    return SymmetricKey(data: data)
  }
}

struct VaultOptions: Codable {
  var device: DeviceUnlock?
  var failures = 0
  // A correctly encrypted empty vault preserves the current password after an opt-in wipe.
  var emptyVault: Data?
  mutating func registerFailure(_ payload: inout Data?) -> Bool {
    failures += 1
    guard failures >= 5, let emptyVault, let payloadData = payload,
      emptyVault.prefix(16) == payloadData.prefix(16)
    else { return false }
    payload = emptyVault
    failures = 0
    return true
  }
}
