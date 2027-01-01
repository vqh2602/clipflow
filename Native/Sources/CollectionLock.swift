import CryptoKit
import LocalAuthentication
import SwiftUI

struct CollectionLock: Codable, Equatable {
  let salt: Data
  let verifier: Data
  let touchID: Bool

  init(password: String, touchID: Bool) throws {
    salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    verifier = try VaultCipher.seal([], key: VaultCipher.derive(password, salt: salt))
    self.touchID = touchID
  }

  func accepts(_ password: String) -> Bool {
    (try? VaultCipher.open(verifier, key: VaultCipher.derive(password, salt: salt))) != nil
  }
}

extension Library {
  func protection(_ name: String) -> CollectionLock? { collectionLocks?[folderID(name)] }

  func excludingProtected() -> Library {
    guard collectionLocks?.isEmpty == false else { return self }
    var result = self
    result.clips.removeAll { clip in clip.folders.contains { protection($0) != nil } }
    return result
  }
}

struct LockRequest: Identifiable {
  enum Action { case create, open, remove }
  let id = UUID()
  let name: String
  let action: Action
}

extension Store {
  func openCollection(_ name: String) {
    guard library.folders.contains(name) else { return }
    if library.protection(name) != nil && unlockedFolder != name {
      showMain()
      lockRequest = LockRequest(name: name, action: .open)
    } else {
      folder = name
      typeFilters.removeAll()
    }
  }

  func relock() {
    guard unlockedFolder != nil else { return }
    unlockedFolder = nil
    selected = nil
    itemRequest = nil
    deletion = nil
  }
}

struct CollectionLockSheet: View {
  @ObservedObject var store: Store
  let request: LockRequest
  @State private var password = ""
  @State private var confirm = ""
  @State private var touch = false
  @State private var busy = false
  @State private var error = ""
  @FocusState private var focused: Bool

  var body: some View {
    let creating = request.action == .create
    let lock = store.library.protection(request.name)
    let available = LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    VStack(alignment: .leading, spacing: 14) {
      Label(Library.display(request.name), systemImage: "lock.fill").font(.headline)
      SecureField("vault_password", text: $password).focused($focused)
      if creating {
        SecureField("vault_confirm_password", text: $confirm)
        if available { Toggle("Touch ID", isOn: $touch) }
        Text("collection_lock_hint").font(.callout).foregroundStyle(.secondary)
        Text("collection_backup_hint").font(.caption).foregroundStyle(.secondary)
        if !password.isEmpty && password.count < 6 { Text("vault_password_min") }
        else if !confirm.isEmpty && confirm != password { Text("vault_password_mismatch") }
      } else if lock?.touchID == true && available {
        Button("Touch ID", systemImage: "touchid") { submit(lock, biometric: true) }
      }
      if !error.isEmpty { Text(verbatim: error).foregroundStyle(.red) }
      HStack {
        Button("cancel") { store.lockRequest = nil }.keyboardShortcut(.cancelAction)
        Spacer()
        if busy { ProgressView().controlSize(.small) }
        Button(LocalizedStringKey(creating ? "collection_lock" :
          request.action == .remove ? "collection_unprotect" : "vault_unlock")) {
          submit(lock, biometric: false)
        }.keyboardShortcut(.defaultAction)
          .disabled(password.isEmpty || (creating && (password.count < 6 || password != confirm)))
      }
    }.padding(24).frame(width: 380).disabled(busy).onAppear { focused = true }
  }

  private func submit(_ lock: CollectionLock?, biometric: Bool) {
    let name = request.name
    let id = store.library.folderID(name)
    let secret = password
    let useTouch = touch
    busy = true
    Task { @MainActor in
      defer { busy = false }
      let newLock: CollectionLock?
      if request.action == .create {
        guard lock == nil else { return }
        newLock = await Task.detached { try? CollectionLock(password: secret, touchID: useTouch) }.value
        guard newLock != nil else { error = AppLanguage.text("clipboard_update_failed"); return }
      } else {
        guard let lock else { return }
        newLock = nil
        if biometric {
          guard lock.touchID, (try? await LAContext().evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, localizedReason: Library.display(name))) == true
          else { error = AppLanguage.text("vault_device_auth_failed"); return }
        } else {
          guard await Task.detached(operation: { lock.accepts(secret) }).value else {
            error = AppLanguage.text("vault_invalid_password")
            password = ""
            return
          }
        }
      }
      guard store.lockRequest?.id == request.id, store.library.folders.contains(name),
            store.library.folderID(name) == id, store.library.protection(name) == lock else { return }
      if request.action == .open {
        store.folder = name
        store.unlockedFolder = name
        store.typeFilters.removeAll()
      } else {
        store.relock()
        guard store.update({ data in
          if data.collectionLocks == nil { data.collectionLocks = [:] }
          data.collectionLocks?[id] = newLock
        }) else { error = AppLanguage.text("clipboard_update_failed"); return }
        store.selected = nil
        if store.folder == name { store.folder = nil }
      }
      store.lockRequest = nil
    }
  }
}
