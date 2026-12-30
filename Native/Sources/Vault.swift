import CommonCrypto
import CryptoKit
import SwiftUI

enum VaultCipher {
  enum Failure: Error { case invalidKey }
  static func derive(_ password: String, salt: Data, rounds: UInt32 = 600000) throws -> SymmetricKey
  {
    var bytes = [UInt8](repeating: 0, count: 32)
    let status = password.withCString { pointer in
      salt.withUnsafeBytes { raw in
        CCKeyDerivationPBKDF(
          CCPBKDFAlgorithm(kCCPBKDF2), pointer, password.utf8.count,
          raw.bindMemory(to: UInt8.self).baseAddress, salt.count,
          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &bytes, 32)
      }
    }
    guard status == kCCSuccess else { throw Failure.invalidKey }
    return SymmetricKey(data: bytes)
  }
  static func seal(_ clips: [Clip], key: SymmetricKey) throws -> Data {
    let data = try PropertyListEncoder().encode(clips)
    guard let sealed = try AES.GCM.seal(data, using: key).combined else { throw Failure.invalidKey }
    return sealed
  }
  static func open(_ payload: Data, key: SymmetricKey) throws -> [Clip] {
    let data = try AES.GCM.open(AES.GCM.SealedBox(combined: payload), using: key)
    return try PropertyListDecoder().decode([Clip].self, from: data)
  }
}
struct VaultView: View {
  @ObservedObject var store: Store
  let incoming: Clip?
  var settingsOnly = false
  var requestDisable = false
  var close: (() -> Void)?
  @Environment(\.dismiss) var dismiss
  @Environment(\.colorScheme) private var scheme
  @State private var password = ""
  @State private var confirmation = ""
  private enum PasswordField { case password, confirmation }
  @FocusState private var focusedPassword: PasswordField?
  @State private var key: SymmetricKey?
  @State private var clips: [Clip] = []
  @State private var unlockedSnapshot: Data?
  @State private var error = ""
  @State private var secret = ""
  @State private var busy = false
  @State private var changing = false
  @State private var confirmWipe = false
  @State private var authenticating = false
  @State private var search = ""
  @State private var editing: Clip?
  @State private var deleting: Clip?
  @State private var disable = false
  @State private var generation = UUID()
  private var passwordValidationError: String? {
    if password.count < 6 { return AppLanguage.text("vault_password_min") }
    if password != confirmation { return AppLanguage.text("vault_password_mismatch") }
    return nil
  }

  private func itemActions(_ clip: Clip, key: SymmetricKey) -> some View {
    HStack(spacing: 6) {
      Button("Copy", systemImage: "doc.on.doc") {
        if !store.copyPrivate(clip) { error = AppLanguage.text("copy_failed") }
      }.buttonStyle(.bordered).fixedSize()
      if let target = store.vaultDestination, !target.isTerminated,
        let name = target.localizedName
      {
        Button {
          guard !target.isTerminated, store.pastePrivate(clip, to: target) else {
            error = AppLanguage.text("copy_failed")
            return
          }
          lock()
          closeVault()
        } label: {
          Image(systemName: "arrow.up.forward.app")
        }.buttonStyle(.bordered)
          .accessibilityLabel(Text(verbatim: AppLanguage.text("copy_and_paste") + " → " + name))
          .help("copy_and_paste")
      }
      Menu {
        Button(clip.pinned ? LocalizedStringKey("unpin") : LocalizedStringKey("pin")) {
          var item = clip
          item.pinned.toggle()
          replace(item, key: key)
        }
        Button("edit_clipboard") { editing = clip }
        Button("Restore") { restore(clip, key: key) }
        Button("Delete", role: .destructive) { deleting = clip }
      } label: {
        Image(systemName: "ellipsis")
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .iconHint("vault_item_actions")
    }.controlSize(.regular)
  }

  private func closeVault() {
    if let close { close() } else { dismiss() }
  }

  private func passwordField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
    SecureField(title, text: text)
      .font(.title3)
      .textFieldStyle(.plain)
      .padding(.horizontal, 14)
      .frame(minHeight: 44)
      .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
  }

  var body: some View {
    let colors = ClipboardColors(scheme: scheme)
    return VStack(alignment: .leading, spacing: 15) {
      HStack {
        Label("Private Vault", systemImage: "lock.shield").font(.title2.bold())
        Spacer()
        Button("Close", systemImage: "xmark") {
          lock()
          closeVault()
        }
        .labelStyle(.iconOnly).buttonStyle(.bordered).controlSize(.large)
        .keyboardShortcut(.cancelAction).help("Close")
      }
      if authenticating {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if let key {
        if changing {
          passwordField("New password", text: $password)
            .focused($focusedPassword, equals: .password)
            .onAppear { focusedPassword = .password }
            .onSubmit { if confirmation.isEmpty { focusedPassword = .confirmation } else { rotate() } }
          passwordField("Confirm new password", text: $confirmation)
            .focused($focusedPassword, equals: .confirmation)
            .onSubmit(rotate)
          Text("vault_password_min").font(.caption)
          Text("Changing the password also resets Touch ID.").font(.caption)
          HStack {
            Button("Cancel") {
              password = ""
              confirmation = ""
              changing = false
            }
            Button("Update password", action: rotate).keyboardShortcut(.defaultAction).disabled(busy)
          }
        } else if let incoming {
          Text("vault_move_confirm")
          Button("Move to Vault") { save([incoming] + clips, key: key, moving: incoming.id) }
        } else if settingsOnly {
          Form {
            Button("vault_change_password") { changing = true }
            if DeviceUnlock.available || store.library.vaultOptions?.device != nil {
              deviceAuthenticationToggle(key)
            }
            Toggle(
              "vault_wipe_after_five",
              isOn: Binding(
                get: { store.library.vaultOptions?.emptyVault != nil },
                set: { enabled in
                  if enabled {
                    confirmWipe = true
                  } else {
                    store.update { $0.vaultOptions?.emptyVault = nil }
                  }
                }
              ))
            Button("Disable Vault…", role: .destructive) { disable = true }
          }.formStyle(.grouped)
        } else {
          HStack(spacing: 10) {
            HStack(spacing: 8) {
              Image(systemName: "magnifyingglass").foregroundStyle(colors.secondaryText)
              TextField("vault_search", text: $search).textFieldStyle(.plain)
              if !search.isEmpty {
                Button { search = "" } label: {
                  Image(systemName: "xmark.circle.fill")
                }.buttonStyle(.plain).iconHint("clear_search")
              }
            }.padding(.horizontal, 12).frame(height: 36)
              .background(colors.card, in: RoundedRectangle(cornerRadius: 8))
              .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(colors.border).allowsHitTesting(false) }
            Menu("Security") {
              Button("Change password") { changing = true }
              if DeviceUnlock.available || store.library.vaultOptions?.device != nil {
                deviceAuthenticationToggle(key)
              }
              if store.library.vaultOptions?.emptyVault != nil {
                Button("Turn off erase after 5 failures") {
                  store.update { $0.vaultOptions?.emptyVault = nil }
                }
              } else {
                Button("Erase after 5 wrong passwords…") { confirmWipe = true }
              }
              Button("Disable Vault…") { disable = true }
            }
          }
          HStack(spacing: 10) {
            SecureField("New private text", text: $secret)
              .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 36)
              .background(colors.card, in: RoundedRectangle(cornerRadius: 8))
              .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(colors.border).allowsHitTesting(false) }
            Button("Save", systemImage: "plus") {
              if save([Clip(content: secret, kind: "text")] + clips, key: key) { secret = "" }
            }.buttonStyle(.bordered).disabled(secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
          let query = HistorySearch(search)
          let matches = clips.filter(query.matches)
          HStack {
            Text("vault_items").font(.subheadline.weight(.semibold))
            Text(matches.count.formatted()).font(.caption.monospacedDigit())
              .padding(.horizontal, 7).padding(.vertical, 3)
              .background(colors.border, in: Capsule())
            Spacer()
          }
          Group {
            if matches.isEmpty {
              ContentUnavailableView(
                search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  ? "vault_empty" : "no_matching_clips",
                systemImage: clips.isEmpty ? "lock.shield" : "magnifyingglass")
            } else {
              ScrollView {
                LazyVStack(spacing: 8) {
                  ForEach(matches) { clip in
                    HStack(alignment: .center, spacing: 12) {
                      VaultRowPreview(item: clip, colors: colors)
                        .frame(maxWidth: .infinity, alignment: .leading)
                      itemActions(clip, key: key)
                    }
                    .padding(12)
                    .background(colors.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(colors.border).allowsHitTesting(false) }
                  }
                }.padding(.trailing, 3).padding(.bottom, 2)
              }
            }
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
          .confirmationDialog(
            "delete_item_confirm",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
          ) { item in
            Button("delete", role: .destructive) {
              save(clips.filter { $0.id != item.id }, key: key)
            }
          }
          .sheet(item: $editing) { item in
            VaultEdit(item: item) { updated in
              guard let current = self.key else { return false }
              return replace(updated, key: current)
            }
          }
          Text("Copied private items are cleared from the clipboard after 30 seconds.").font(
            .caption)
        }
      } else {
        VStack(alignment: .leading, spacing: 14) {
          if store.library.vault == nil {
            Text(
              "Set a password of at least 6 characters for a new Swift vault. There is no password recovery."
            )
          }
          if let device = store.library.vaultOptions?.device {
            Button("vault_use_device_auth") { biometric(device) }.disabled(busy)
          }
          if let options = store.library.vaultOptions, options.emptyVault != nil {
            Text("Vault erases after \(max(0,5-options.failures)) more wrong passwords.")
              .foregroundStyle(.red)
          }
          passwordField("Password", text: $password)
            .focused($focusedPassword, equals: .password)
            .onAppear { focusedPassword = .password }
            .onSubmit {
              if store.library.vault == nil && confirmation.isEmpty {
                focusedPassword = .confirmation
              } else {
                unlock()
              }
            }
          if store.library.vault == nil {
            passwordField("Confirm password", text: $confirmation)
              .focused($focusedPassword, equals: .confirmation)
              .onSubmit(unlock)
          }
          Button(
            store.library.vault == nil
              ? LocalizedStringKey("Create Vault") : LocalizedStringKey("Unlock")
          ) { unlock() }.keyboardShortcut(.defaultAction).disabled(
            busy || password.isEmpty)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }.frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      Spacer()
    }
    .foregroundStyle(colors.text)
    .tint(colors.link)
    .padding(24)
    .frame(idealWidth: 720, maxWidth: 720, idealHeight: 520, maxHeight: 540)
      .disabled(busy)
      .confirmationDialog(
        "Permanently erase all vault items after five consecutive wrong passwords?",
        isPresented: $confirmWipe, titleVisibility: .visible
      ) {
        Button("Enable automatic erasure", role: .destructive) { if let key { enableWipe(key) } }
      }
      .confirmationDialog(
        "Move all vault items into unencrypted history?", isPresented: $disable,
        titleVisibility: .visible
      ) {
        Button("Disable Vault", role: .destructive) {
          guard accessIsCurrent else { return }
          store.update { data in
            for var clip in clips {
              data.privateIDs?.remove(clip.id)
              if data.clips.contains(where: { $0.id == clip.id }) { clip.id = UUID().uuidString }
              data.clips.append(clip)
            }
            data.clips.sort { $0.date > $1.date }
            data.vault = nil
            data.vaultOptions = nil
          }
          if store.library.vault == nil {
            lock()
            closeVault()
          }
        }
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
      ) { _ in
        guard !authenticating else { return }
        lock()
        closeVault()
      }
      .onChange(of: store.library.vault) { _, current in
        guard key != nil, unlockedSnapshot != current else { return }
        lock()
      }
      .onDisappear { lock() }
  }
  private var accessIsCurrent: Bool {
    unlockedSnapshot != nil && unlockedSnapshot == store.library.vault
  }
  func lock() {
    generation = UUID()
    editing = nil
    deleting = nil
    search = ""
    key = nil
    unlockedSnapshot = nil
    password = ""
    confirmation = ""
    secret = ""
    clips = []
  }
  func unlock() {
    guard !busy, !password.isEmpty else { return }
    let existing = store.library.vault
    if existing == nil, let passwordValidationError {
      error = passwordValidationError
      return
    }
    let token = generation
    let input = password
    busy = true
    error = ""
    password = ""
    confirmation = ""
    Task {
      defer { busy = false }
      do {
        let salt =
          existing.map { Data($0.prefix(16)) }
          ?? SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let derived = try await Task.detached { try VaultCipher.derive(input, salt: salt) }.value
        guard token == generation, existing == store.library.vault else { return }
        if let existing {
          do {
            clips = try VaultCipher.open(Data(existing.dropFirst(16)), key: derived)
          } catch CryptoKitError.authenticationFailure {
            var erased = false
            store.update { data in
              var options = data.vaultOptions ?? VaultOptions()
              erased = options.registerFailure(&data.vault)
              data.vaultOptions = options
            }
            self.error =
              erased && store.library.vault != existing
              ? "Vault erased after five failed attempts." : "Incorrect password or damaged vault."
            return
          }
          resetFailures()
        } else {
          let data = salt + (try VaultCipher.seal([], key: derived))
          store.update { $0.vault = data }
          guard store.library.vault == data else {
            error = "Could not save the vault."
            return
          }
        }
        unlockedSnapshot = store.library.vault
        key = derived
        if requestDisable && settingsOnly { disable = true }
      } catch { self.error = "Incorrect password or damaged vault." }
    }
  }
  func resetFailures() {
    if (store.library.vaultOptions?.failures ?? 0) > 0 {
      store.update { $0.vaultOptions?.failures = 0 }
    }
  }
  func enableWipe(_ key: SymmetricKey) {
    guard accessIsCurrent, let current = store.library.vault else { return }
    do {
      let empty = Data(current.prefix(16)) + (try VaultCipher.seal([], key: key))
      store.update { data in
        var options = data.vaultOptions ?? VaultOptions()
        options.emptyVault = empty
        options.failures = 0
        data.vaultOptions = options
      }
    } catch { self.error = error.localizedDescription }
  }
  private func deviceAuthenticationToggle(_ key: SymmetricKey) -> some View {
    Toggle("vault_device_auth", isOn: Binding(
      get: { store.library.vaultOptions?.device != nil },
      set: { enabled in
        if enabled {
          enableDevice(key)
        } else {
          store.update { $0.vaultOptions?.device = nil }
        }
      }))
  }
  func enableDevice(_ key: SymmetricKey) {
    guard accessIsCurrent, let current = store.library.vault else { return }
    do {
      let device = try DeviceUnlock(key: key, salt: Data(current.prefix(16)))
      store.update { data in
        var options = data.vaultOptions ?? VaultOptions()
        options.device = device
        data.vaultOptions = options
      }
    } catch { self.error = error.localizedDescription }
  }
  func biometric(_ device: DeviceUnlock) {
    guard let current = store.library.vault else { return }
    let token = generation
    authenticating = true
    busy = true
    error = ""
    Task {
      defer {
        authenticating = false
        busy = false
      }
      do {
        let derived = try await Task.detached { try device.unlock(salt: Data(current.prefix(16))) }
          .value
        guard token == generation, NSApp.isActive, store.library.vault == current else { return }
        clips = try VaultCipher.open(Data(current.dropFirst(16)), key: derived)
        password = ""
        unlockedSnapshot = store.library.vault
        key = derived
        if requestDisable && settingsOnly { disable = true }
        resetFailures()
      } catch { self.error = AppLanguage.text("vault_device_auth_failed") }
    }
  }
  func rotate() {
    guard !busy, accessIsCurrent else { return }
    if let passwordValidationError {
      error = passwordValidationError
      return
    }
    let token = generation
    let input = password
    let snapshot = store.library.vault
    busy = true
    password = ""
    confirmation = ""
    Task {
      defer { busy = false }
      do {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let next = try await Task.detached { try VaultCipher.derive(input, salt: salt) }.value
        guard generation == token, snapshot == store.library.vault else { return }
        let sealed = salt + (try VaultCipher.seal(clips, key: next))
        var options = VaultOptions()
        if store.library.vaultOptions?.emptyVault != nil {
          options.emptyVault = salt + (try VaultCipher.seal([], key: next))
        }
        store.update {
          $0.vault = sealed
          $0.vaultOptions = options
        }
        if store.library.vault == sealed {
          unlockedSnapshot = sealed
          key = next
          changing = false
          error = ""
        }
      } catch { self.error = error.localizedDescription }
    }
  }
  @discardableResult func replace(_ item: Clip, key: SymmetricKey) -> Bool {
    guard let index = clips.firstIndex(where: { $0.id == item.id }) else { return false }
    var next = clips
    next[index] = item
    return save(next, key: key)
  }
  func restore(_ item: Clip, key: SymmetricKey) {
    guard accessIsCurrent, let current = store.library.vault else { return }
    let next = clips.filter { $0.id != item.id }
    do {
      let sealed = Data(current.prefix(16)) + (try VaultCipher.seal(next, key: key))
      store.update { data in
        data.vault = sealed
        data.privateIDs?.remove(item.id)
        var restored = item
        restored.date = Date()
        if data.clips.contains(where: { $0.id == restored.id }) { restored.id = UUID().uuidString }
        data.clips.insert(restored, at: 0)
      }
      if store.library.vault == sealed {
        unlockedSnapshot = sealed
        clips = next
      }
    } catch { self.error = error.localizedDescription }
  }
  @discardableResult func save(_ next: [Clip], key: SymmetricKey, moving: String? = nil) -> Bool {
    guard accessIsCurrent, let current = store.library.vault else { return false }
    if moving != nil, let incoming, !store.library.clips.contains(incoming) {
      error = AppLanguage.text("clipboard_update_failed")
      return false
    }
    do {
      let data = Data(current.prefix(16)) + (try VaultCipher.seal(next, key: key))
      store.update { library in
        library.vault = data
        if let moving { library.removeForVault(moving) }
      }
      guard store.library.vault == data else {
        error = "Could not save."
        return false
      }
      unlockedSnapshot = data
      clips = next
      if moving != nil {
        lock()
        closeVault()
      }
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
}

private struct VaultRowPreview: View {
  let item: Clip
  let colors: ClipboardColors

  var body: some View {
    HStack(alignment: .top, spacing: 11) {
      Group {
        if let data = item.image, let image = NSImage(data: data) {
          Image(nsImage: image).resizable().scaledToFill()
        } else if item.kind == "color", let swatch = Swatch.parse(item.content) {
          swatch.color
        } else {
          Image(systemName: Clip.symbol(item.kind)).font(.system(size: 16, weight: .medium))
            .foregroundStyle(colors.link)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }.frame(width: 38, height: 38)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 6) {
          Text(verbatim: item.typeLabel).fontWeight(.semibold)
          if !item.source.isEmpty { Text(verbatim: item.source).lineLimit(1) }
          if item.pinned {
            Image(systemName: "pin.fill").accessibilityLabel(Text("pinned"))
          }
          Spacer(minLength: 4)
          Text(item.date, style: .relative).lineLimit(1).layoutPriority(1)
        }.font(.caption).foregroundStyle(colors.secondaryText)
        Text(verbatim: item.linkURL?.host.map { item.preview?.title ?? $0 }
          ?? (item.kind == "image" ? AppLanguage.text("image") : item.cardText))
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(item.linkURL == nil ? colors.text : colors.link)
          .lineLimit(2).truncationMode(.middle)
        if item.linkURL != nil {
          Text(verbatim: item.content)
            .font(.caption).foregroundStyle(colors.secondaryText)
            .lineLimit(1).truncationMode(.middle)
        }
        if !item.note.isEmpty {
          Label(item.note, systemImage: "note.text").font(.caption)
            .foregroundStyle(colors.secondaryText).lineLimit(1)
        }
      }
    }
  }
}

private struct VaultEdit: View {
  @State var item: Clip
  let save: (Clip) -> Bool
  @State private var failed = false
  @Environment(\.dismiss) var dismiss
  var body: some View {
    if item.kind == "image", item.image != nil {
      ImageEditor(item: item, note: $item.note) { original, bytes in
        var updated = original
        updated.note = item.note
        updated.replaceImage(bytes)
        return save(updated)
      }
    } else {
      textEditor
    }
  }

  private var textEditor: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("edit_clipboard").font(.headline)
      if item.kind != "file" && item.kind != "image" {
        TextEditor(text: $item.content).disableAutocorrection(true)
      }
      TextField("note", text: $item.note, axis: .vertical).lineLimit(1...4)
      if failed { Text("clipboard_update_failed").foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("cancel") { dismiss() }
        Button("save") {
          var updated = item
          if !["file", "image"].contains(item.kind) { updated.kind = Clip.classify(item.content) }
          if save(updated) { dismiss() } else { failed = true }
        }.disabled(item.kind != "image" && item.content.isEmpty)
      }
    }.padding().frame(width: 460, height: 320)
  }
}
