import SwiftUI
import UniformTypeIdentifiers

@MainActor enum BackupSettings {
  static let boolKeys = [
    "aiEnabled", "soundEnabled", "showInDock", "closeAfterCopy", "runInTray",
    "hideDuringScreenSharing", "automaticUpdates", "ambientAnimated", "glassColor", "notchGlass",
  ]
  static let stringKeys = [
    "language", "themeMode", "accentColor", "targetTranslationLanguage", "cloudImageHost", "aiMode",
    "notchBackground", "fileHost", "tmp0.cc.ttl", "qurl.sh.ttl",
  ]
  static func capture(_ store: Store) -> Packet {
    let p = store.policy
    let n = Notch.shared.config
    let s = store.sharing.options
    let d = UserDefaults.standard
    var output: Packet = [
      "monitoringEnabled": store.monitoring, "selectedAiModel": ModelManager.shared.selected,
      "excludedApplications": ExcludedApplications.names(
        d.string(forKey: "excluded") ?? ExcludedApplications.defaults),
    ]
    for key in boolKeys + stringKeys { output[key] = d.object(forKey: key) }
    for key in ["ambientTheme", "ambientSpeed", "ambientOpacity", "ambientBrightness", "ambientBlur",
                "notchTransparency", "glassMode", "glassTransparency", "glassIntensity", "glassMotion"] {
      output[key] = d.object(forKey: key)
    }
    output["hasCompletedOnboarding"] = d.bool(forKey: "hasCompletedOnboarding")
    output["openAtLogin"] = LoginRegistration.registered
    output["autoPreviews"] = d.bool(forKey: "autoPreviews")
    output["duplicateBehavior"] = p.duplicate.rawValue
    output["ignoreDuplicates"] = p.ignoreDuplicates
    output["allowedTypes"] = Array(p.allowed)
    output["contentTypesVersion"] = 2
    output["touchNotchEnabled"] = Notch.isEnabled(d)
    output["touchNotchStyle"] = n.island ? "dynamic_island" : "macbook_notch"
    for tab in WidgetTab.allCases {
      output["touchNotchShow" + tab.rawValue.capitalized] = n.tabs.contains(tab)
    }
    output["ignoreSensitive"] = p.sensitive
    output["ignoreOtp"] = p.otp
    output["ignoreLongToken"] = p.tokens
    output["ignoreFinancialAndIdentity"] = p.identity
    output["protectSensitiveWindows"] = p.windows
    output["deleteImagesFirst"] = p.imagesFirst
    output["protectPinned"] = p.pins
    output["protectCollections"] = p.collections
    output["touchNotchHoverExpand"] = n.hover
    output["touchNotchAutoCollapse"] = n.collapse
    output["touchNotchShowWaveform"] = n.wave
    output["localSharingEnabled"] = s.enabled
    output["deviceDiscoverable"] = s.discoverable
    output["autoConnectTrustedDevices"] = s.reconnect
    output["autoSyncClipboard"] = s.automatic
    output["syncPinnedItemsOnly"] = s.pinnedOnly
    output["allowReceivingImages"] = s.images
    output["notifyDeviceConnected"] = s.connectedNotice
    output["notifyClipboardReceived"] = s.receivedNotice
    output["allConnectionsPaused"] = s.paused
    output["minTextLength"] = p.minimum
    output["maxTextLength"] = p.maximum
    output["maxImageMb"] = p.imageMB
    output["retentionDays"] = p.days
    output["maxItems"] = p.limit
    output["maxDatabaseMb"] = p.storageMB
    output["sharingMaxImageMb"] = s.imageMB
    output["touchNotchPomodoroWorkMinutes"] = n.work
    output["touchNotchPomodoroBreakMinutes"] = n.rest
    output["deviceDisplayName"] = s.name
    output.merge(ShortcutArchive.capture(store.keys.binding)) { _, new in new }
    return output
  }
  @discardableResult static func apply(_ input: Packet, store: Store) -> [String] {
    var warnings: [String] = []
    var p = store.policy
    var n = Notch.shared.config
    var s = store.sharing.options
    let d = UserDefaults.standard
    for key in boolKeys { if let value = input[key] as? Bool { d.set(value, forKey: key) } }
    for key in stringKeys {
      if let value = input[key] as? String, value.utf8.count < 100 { d.set(value, forKey: key) }
    }
    if let scene = input["ambientTheme"] as? String, AmbientTheme(rawValue: scene) != nil {
      let local = AmbientTheme.custom.url("mp4", custom: d.string(forKey: "ambientCustom") ?? "")
      if scene != "custom" || local.map({ FileManager.default.fileExists(atPath: $0.path) }) == true {
        d.set(scene, forKey: "ambientTheme")
      }
    }
    for (key, limits) in ["ambientOpacity": 10.0...100, "ambientBrightness": -40.0...40,
                          "ambientBlur": 0.0...20, "ambientSpeed": 0.5...1.25] {
      if let amount = input[key] as? Double, limits.contains(amount) { d.set(amount, forKey: key) }
    }
    if let mode = input["glassMode"] as? String, GlassStyle.Mode(rawValue: mode) != nil {
      d.set(mode, forKey: "glassMode")
    }
    if let motion = input["glassMotion"] as? String, GlassStyle.Motion(rawValue: motion) != nil {
      d.set(motion, forKey: "glassMotion")
    }
    if let amount = input["notchTransparency"] as? Double, (0...100).contains(amount) {
      d.set(amount, forKey: "notchTransparency")
    }
    if let amount = input["glassTransparency"] as? Double, (0...100).contains(amount) {
      d.set(amount, forKey: "glassTransparency")
    }
    if let strength = input["glassIntensity"] as? Int, (0...2).contains(strength) {
      d.set(strength, forKey: "glassIntensity")
    }
    if let enabled = input["autoPreviews"] as? Bool { d.set(enabled, forKey: "autoPreviews") }
    if let enabled = input["monitoringEnabled"] as? Bool { store.monitoring = enabled }
    if let model = input["selectedAiModel"] as? String,
      model == "apple" || GGUFModel.catalog.contains(where: { $0.id == model })
    {
      ModelManager.shared.selected = model
    }
    if let apps = input["excludedApplications"] as? [String] {
      d.set(
        ExcludedApplications.names(apps.joined(separator: ",")).joined(separator: ", "),
        forKey: "excluded")
    }
    if let behavior = input["duplicateBehavior"] as? String,
      let mode = Duplicate(rawValue: behavior)
    {
      p.duplicate = mode
    }
    if let ignore = input["ignoreDuplicates"] as? Bool { p.ignoreDuplicates = ignore }
    if let allowed = allowedTypes(input) { p.allowed = allowed }
    if let name = input["deviceDisplayName"] as? String, !name.isEmpty, name.utf8.count <= 63 {
      s.name = name
    }
    if let style = input["touchNotchStyle"] as? String { n.island = style == "dynamic_island" }
    for tab in WidgetTab.allCases {
      if let enabled = input["touchNotchShow" + tab.rawValue.capitalized] as? Bool {
        if enabled { n.tabs.insert(tab) } else { n.tabs.remove(tab) }
      }
    }
    if n.tabs.isEmpty { n.tabs.insert(.clipboard) }

    if let b = input["ignoreSensitive"] as? Bool { p.sensitive = b }
    if let b = input["ignoreOtp"] as? Bool { p.otp = b }
    if let b = input["ignoreLongToken"] as? Bool { p.tokens = b }
    if let b = input["ignoreFinancialAndIdentity"] as? Bool { p.identity = b }
    if let b = input["protectSensitiveWindows"] as? Bool { p.windows = b }
    if let b = input["deleteImagesFirst"] as? Bool { p.imagesFirst = b }
    if let b = input["protectPinned"] as? Bool { p.pins = b }
    if let b = input["protectCollections"] as? Bool { p.collections = b }
    if let b = input["touchNotchHoverExpand"] as? Bool { n.hover = b }
    if let b = input["touchNotchAutoCollapse"] as? Bool { n.collapse = b }
    if let b = input["touchNotchShowWaveform"] as? Bool { n.wave = b }
    if let b = input["localSharingEnabled"] as? Bool { s.enabled = b }
    if let b = input["deviceDiscoverable"] as? Bool { s.discoverable = b }
    if let b = input["autoConnectTrustedDevices"] as? Bool { s.reconnect = b }
    if let b = input["autoSyncClipboard"] as? Bool { s.automatic = b }
    if let b = input["syncPinnedItemsOnly"] as? Bool { s.pinnedOnly = b }
    if let b = input["allowReceivingImages"] as? Bool { s.images = b }
    if let b = input["notifyDeviceConnected"] as? Bool { s.connectedNotice = b }
    if let b = input["notifyClipboardReceived"] as? Bool { s.receivedNotice = b }
    if let b = input["allConnectionsPaused"] as? Bool { s.paused = b }
    if let i = input["minTextLength"] as? Int, HistoryPolicy.minimumLengthRange.contains(i) {
      p.minimum = i
    }
    if let i = input["maxTextLength"] as? Int, HistoryPolicy.maximumLengthRange.contains(i) {
      p.maximum = i
    }
    if let i = input["maxImageMb"] as? Int, HistoryPolicy.imageLimitRange.contains(i) {
      p.imageMB = i
    }
    if let i = input["retentionDays"] as? Int, i == -1 || HistoryPolicy.retentionRange.contains(i) {
      p.days = max(0, i)
    }
    if let i = input["maxItems"] as? Int, HistoryPolicy.itemLimitRange.contains(i) { p.limit = i }
    if let i = input["maxDatabaseMb"] as? Int, HistoryPolicy.storageLimitRange.contains(i) {
      p.storageMB = i
    }
    if let i = input["sharingMaxImageMb"] as? Int, (1...100).contains(i) { s.imageMB = i }
    if let i = input["touchNotchPomodoroWorkMinutes"] as? Int, (1...120).contains(i) { n.work = i }
    if let i = input["touchNotchPomodoroBreakMinutes"] as? Int, (1...120).contains(i) { n.rest = i }
    store.policy = p
    Notch.shared.config = n
    if let enabled = input["touchNotchEnabled"] as? Bool {
      d.set(enabled, forKey: "notch")
      Notch.shared.show(enabled)
      store.keys.setNotch(enabled)
    }
    store.sharing.options = s
    if !store.keys.restore(input), !store.keys.error.isEmpty {
      warnings.append(store.keys.error)
    }
    if let requested = input["openAtLogin"] as? Bool {
      do { try LoginRegistration.set(requested) } catch {
        warnings.append(AppLanguage.text("open_at_login_failed"))
      }
    }
    if input["hasCompletedOnboarding"] as? Bool == true {
      d.set(true, forKey: "hasCompletedOnboarding")
    }
    return warnings
  }

  nonisolated static func allowedTypes(_ input: Packet) -> Set<String>? {
    guard let allowed = input["allowedTypes"] as? [String] else { return nil }
    var kinds = Set(allowed).intersection(HistoryPolicy.kinds)
    let version = input["contentTypesVersion"] as? Int ?? 0
    if version < 1 { kinds.insert("emoji") }
    if version < 2 { kinds.insert("jwt") }
    return kinds
  }
}
struct BackupView: View {
  @ObservedObject var store: Store
  @State var password = ""
  @State var includeHistory = true
  @State var busy = false
  @State var status = ""
  @State var imported: ClipArchive?
  @State var confirm = false
  var body: some View {
    Section("Encrypted backup") {
      SecureField("Backup password", text: $password)
      Toggle("Include ordinary history and images on export", isOn: $includeHistory)
      if includeHistory && store.library.collectionLocks?.isEmpty == false {
        Text("collection_backup_hint").font(.caption)
      }
      Text("Backups exclude Vault contents, Keychain credentials, device pairings and model files.")
        .font(.caption)
      HStack {
        Button("Export .clipflow…") { export() }
        Button("Import .clipflow…") { read() }
        if busy { ProgressView().controlSize(.small) }
      }.disabled(busy || password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      if !status.isEmpty { Text(status).font(.caption) }
    }.confirmationDialog(
      "Apply settings and merge \(imported?.library?.clips.count ?? 0) items? This may change monitoring, LAN sharing and launch at login preferences.",
      isPresented: $confirm, titleVisibility: .visible, presenting: imported
    ) { archive in
      Button("Restore") {
        restore(archive)
        imported = nil
      }
      Button("Cancel", role: .cancel) { imported = nil }
    }
  }
  func export() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "ClipFlow.clipflow"
    guard panel.runModal() == .OK, let file = panel.url else { return }
    let archive = ClipArchive(
      settings: BackupSettings.capture(store), library: includeHistory ? store.publicLibrary : nil)
    let secret = password
    password = ""
    busy = true
    status = ""
    Task {
      defer { busy = false }
      do {
        try await Task.detached {
          try archive.encode(password: secret).write(to: file, options: .atomic)
        }.value
        status = "Backup saved."
      } catch { status = error.localizedDescription }
    }
  }
  func read() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "clipflow") ?? .data]
    guard panel.runModal() == .OK, let file = panel.url else { return }
    let secret = password
    password = ""
    busy = true
    status = ""
    Task {
      defer { busy = false }
      do {
        imported = try await Task.detached {
          try ClipArchive.decode(Data(contentsOf: file, options: .mappedIfSafe), password: secret)
        }.value
        confirm = true
      } catch { status = error.localizedDescription }
    }
  }
  func restore(_ archive: ClipArchive) {
    var count = 0
    if let source = archive.library {
      let success = store.update(remote: true) { count = $0.mergeImportedHistory(source) }
      if !success {
        status = "Could not restore history."
        return
      }
    }
    let warnings = BackupSettings.apply(archive.settings, store: store)
    status = (["Restored settings and \(count) items."] + warnings).joined(separator: " ")
  }
}
