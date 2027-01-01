import Carbon
import SwiftUI
import UniformTypeIdentifiers

enum Duplicate: String, Codable, CaseIterable { case bringToTop, keepPosition, createNew }
struct HistoryPolicy: Codable, Equatable {
  static let kinds = [
    "text", "url", "email", "phone", "code", "color", "json", "jwt", "emoji", "file", "image",
  ]
  static let minimumLengthRange = 1...1000
  static let maximumLengthRange = 1...2_000_000
  static let imageLimitRange = 1...100
  static let retentionRange = 0...3650
  static let itemLimitRange = 1...100_000
  static let storageLimitRange = 1...16_384
  var allowed = Set(kinds)
  var minimum = 1, maximum = 100000, imageMB = 20, days = 30, limit = 5000, storageMB = 512
  var imagesFirst = true, pins = true, collections = true
  var sensitive = true, otp = true, tokens = true, identity = true, windows = true
  var duplicate = Duplicate.bringToTop
  private var duplicateSuppression: Bool?
  var ignoreDuplicates: Bool {
    get { duplicateSuppression ?? (duplicate != .createNew) }
    set { duplicateSuppression = newValue }
  }
  var effectiveDuplicateMode: Duplicate {
    get { ignoreDuplicates ? duplicate : .createNew }
    set {
      duplicate = newValue
      ignoreDuplicates = newValue != .createNew
    }
  }
  var imageByteLimit: Int { imageMB * 1_048_576 }
  func accepts(_ clip: Clip) -> Bool {
    guard allowed.contains(clip.kind) else { return false }
    let text = clip.normalized
    if sensitive && Clip.sensitive(text, otp: otp, tokens: tokens, identity: identity) {
      return false
    }
    if let bytes = clip.image { return bytes.count <= imageByteLimit }
    return text.utf16.count >= minimum && text.utf16.count <= maximum
  }
  func protected(_ clip: Clip) -> Bool {
    (pins && clip.pinned) || (collections && !clip.folders.isEmpty)
  }
  func prune(_ library: inout Library, now: Date = Date()) {
    let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
    func newestFirst(_ clips: [Clip]) -> [Clip] {
      clips.enumerated().sorted {
        if $0.element.date == $1.element.date { return $0.offset < $1.offset }
        return $0.element.date > $1.element.date
      }.map(\.element)
    }
    let overCount: Set<String> =
      library.clips.count > limit
      ? Set(newestFirst(library.clips).dropFirst(max(0, limit)).map(\.id))
      : []
    library.clips.removeAll { clip in
      !protected(clip) && (overCount.contains(clip.id) || (days > 0 && clip.date < cutoff))
    }
    var usage = HistoryStorageUsage(library)
    let cap = storageMB * 1_048_576
    guard usage.bytes > cap else { return }
    var candidates = newestFirst(library.clips).reversed().filter { !protected($0) }
    if imagesFirst {
      candidates = candidates.filter { $0.image != nil } + candidates.filter { $0.image == nil }
    }
    var remove = Set<String>()
    for item in candidates {
      if usage.bytes <= cap { break }
      usage.remove(item)
      remove.insert(item.id)
    }
    library.clips.removeAll { remove.contains($0.id) }
  }
  static func isSensitiveContext(
    _ application: NSRunningApplication, checkingPasteTarget: Bool = false
  ) -> Bool {
    // Browsers enable Secure Event Input while a password control is focused.
    // Check it before Accessibility so protection still works when AX access
    // has not been granted yet.
    if IsSecureEventInputEnabled() {
      return true
    }
    guard (checkingPasteTarget && PastePermissions.supportsScopedAccess) || AXIsProcessTrusted()
    else { return false }
    let applicationElement = AXUIElementCreateApplication(application.processIdentifier)
    AXUIElementSetMessagingTimeout(applicationElement, 0.25)

    var focusedValue: CFTypeRef?
    if AXUIElementCopyAttributeValue(
      applicationElement,
      kAXFocusedUIElementAttribute as CFString,
      &focusedValue
    ) == .success, let focusedElement = focusedValue as! AXUIElement? {
      for attribute in [kAXRoleAttribute, kAXSubroleAttribute] {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(focusedElement, attribute as CFString, &value) == .success,
          value as? String == "AXSecureTextField"
        { return true }
      }
    }

    var windowValue: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(
        applicationElement,
        kAXFocusedWindowAttribute as CFString,
        &windowValue
      ) == .success,
      let focusedWindow = windowValue as! AXUIElement?
    else {
      return false
    }
    var titleValue: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(
        focusedWindow,
        kAXTitleAttribute as CFString,
        &titleValue
      ) == .success,
      let title = (titleValue as? String)?.lowercased()
    else {
      return false
    }
    let sensitiveTitles = [
      "password", "passcode", "sign in", "log in", "login", "authentication",
      "verify identity", "payment", "banking", "mật khẩu", "đăng nhập", "xác thực",
      "thanh toán", "ngân hàng",
    ]
    return sensitiveTitles.contains { title.contains($0) }
  }
}
extension Clip {
  var normalized: String {
    content.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(
      in: .whitespacesAndNewlines)
  }
  var estimatedMetadataBytes: Int {
    let base = content.utf8.count + note.utf8.count + (metadataJSON?.utf8.count ?? 0) + 256
    return base + (originalFormats?.size ?? 0)
  }
}

struct HistoryStorageUsage {
  private(set) var bytes: Int
  private var imageReferences: [String: Int] = [:]

  init(_ library: Library) {
    bytes = library.vault?.count ?? 0
    for clip in library.clips {
      bytes += clip.estimatedMetadataBytes
      if let image = clip.image {
        let key = clip.imageKey ?? Storage.imageName(for: image)
        if imageReferences[key, default: 0] == 0 { bytes += image.count }
        imageReferences[key, default: 0] += 1
      }
    }
  }

  mutating func remove(_ clip: Clip) {
    bytes -= clip.estimatedMetadataBytes
    guard let image = clip.image else { return }
    let key = clip.imageKey ?? Storage.imageName(for: image)
    guard let count = imageReferences[key], count > 0 else { return }
    if count == 1 {
      bytes -= image.count
      imageReferences[key] = nil
    } else {
      imageReferences[key] = count - 1
    }
  }
}

extension Library {
  var estimatedBytes: Int { HistoryStorageUsage(self).bytes }
}

enum HistoryClearScope: String, Identifiable {
  case unpinned, all
  var id: Self { self }
  var title: LocalizedStringKey { self == .all ? "clear_all_confirm_title" : "clear_unpinned" }
  var notice: String { self == .all ? "all_cleared" : "unpinned_cleared" }

  func remove(from library: inout Library) {
    library.clips.removeAll { self == .all || !$0.pinned }
  }
}

private struct NumberPreference: View {
  let title: LocalizedStringKey
  @Binding var value: Int
  let range: ClosedRange<Int>
  let unit: LocalizedStringKey

  private var limitedValue: Binding<Int> {
    Binding(
      get: { value },
      set: { value = min(range.upperBound, max(range.lowerBound, $0)) })
  }

  var body: some View {
    LabeledContent(title) {
      HStack(spacing: 6) {
        TextField(title, value: limitedValue, format: .number.grouping(.never))
          .labelsHidden()
          .multilineTextAlignment(.trailing)
          .frame(width: 82)
        Text(unit).foregroundStyle(.secondary)
        Stepper(title, value: limitedValue, in: range).labelsHidden()
      }
    }
  }
}

struct HistoryPreferences: View {
  @ObservedObject var store: Store
  @AppStorage("targetTranslationLanguage") private var target = "vi"
  @AppStorage("closeAfterCopy") private var closeAfterCopy = false
  @AppStorage("autoPreviews") private var autoPreviews = false

  var body: some View {
    Form {
      Section("Clipboard") {
        Toggle("clipboard_monitoring", isOn: $store.monitoring)
        Picker("duplicate_behavior", selection: $store.policy.effectiveDuplicateMode) {
          Text("bring_to_top").tag(Duplicate.bringToTop)
          Text("create_new").tag(Duplicate.createNew)
          Text("keep_position").tag(Duplicate.keepPosition)
        }
        NumberPreference(
          title: "min_length", value: $store.policy.minimum,
          range: HistoryPolicy.minimumLengthRange, unit: "chars_unit")
        NumberPreference(
          title: "max_length", value: $store.policy.maximum,
          range: HistoryPolicy.maximumLengthRange, unit: "chars_unit")
        NumberPreference(
          title: "max_image_size", value: $store.policy.imageMB,
          range: HistoryPolicy.imageLimitRange, unit: "MB")
        DisclosureGroup("allowed_content_types") {
          ForEach(HistoryPolicy.kinds, id: \.self) { kind in
            Toggle(
              LocalizedStringKey(kind),
              isOn: Binding(
                get: { store.policy.allowed.contains(kind) },
                set: { on in
                  if on {
                    store.policy.allowed.insert(kind)
                  } else {
                    store.policy.allowed.remove(kind)
                  }
                }))
          }
        }
      }
      Section {
        Toggle("close_after_copy", isOn: $closeAfterCopy)
        Toggle("auto_previews", isOn: $autoPreviews)
        Picker("translation_language", selection: $target) {
          ForEach(Translation.languages.keys.sorted(), id: \.self) { key in
            Text(Translation.languages[key] ?? key).tag(key)
          }
        }
      }
      FileHostSettings()
      HostingSettings()
    }.formStyle(.grouped)
  }
}

struct StoragePreferences: View {
  @ObservedObject var store: Store
  @State private var cleaning = false
  @State private var clearing: HistoryClearScope?
  @State private var notice = ""

  var body: some View {
    Form {
      Section("retention_and_limits") {
        Text(
          "\(store.library.clips.count) " + AppLanguage.text("items_unit") + " · "
            + ByteCountFormatter.string(
              fromByteCount: Int64(store.library.estimatedBytes), countStyle: .file))
        NumberPreference(
          title: "retention_period", value: $store.policy.days,
          range: HistoryPolicy.retentionRange,
          unit: store.policy.days == 0 ? "unlimited" : "days_unit")
        NumberPreference(
          title: "max_items", value: $store.policy.limit,
          range: HistoryPolicy.itemLimitRange, unit: "items_unit")
        NumberPreference(
          title: "max_database_size", value: $store.policy.storageMB,
          range: HistoryPolicy.storageLimitRange, unit: "MB")
      }
      Section("cleanup_rules") {
        Toggle("delete_images_first", isOn: $store.policy.imagesFirst)
        Toggle("protect_pinned", isOn: $store.policy.pins)
        Toggle("protect_collections", isOn: $store.policy.collections)
        Button("Clean now") { cleaning = true }.confirmationDialog(
          "Delete items outside the current limits?", isPresented: $cleaning
        ) {
          Button("Clean", role: .destructive) {
            if store.cleanHistory() { notice = AppLanguage.text("cleanup_finished") }
          }
        }
      }
      BackupView(store: store)
      Section {
        Button("clear_unpinned", role: .destructive) { clearing = .unpinned }
          .disabled(!store.library.clips.contains(where: { !$0.pinned }))
        Button("clear_all_history", role: .destructive) { clearing = .all }
          .disabled(store.library.clips.isEmpty)
        if !notice.isEmpty { Text(verbatim: notice).font(.caption) }
        if let message = store.message { Text(verbatim: message).font(.caption) }
      }
    }.formStyle(.grouped)
      .confirmationDialog(
        clearing?.title ?? "clear_all_confirm_title",
        isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }),
        titleVisibility: .visible, presenting: clearing
      ) { scope in
        Button("clear", role: .destructive) {
          if store.clearHistory(scope) { notice = AppLanguage.text(scope.notice) }
        }
      } message: { scope in
        Text(scope == .all ? "clear_all_confirm_msg" : "clear_unpinned_sub")
      }
  }
}

enum ExcludedApplications {
  static let defaults = "1Password, Keychain Access"

  static func names(_ value: String) -> [String] {
    var output: [String] = []
    for part in value.split(separator: ",") {
      let name = part.trimmingCharacters(in: .whitespacesAndNewlines)
      if !name.isEmpty
        && !output.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
      {
        output.append(name)
      }
    }
    return output
  }

  static func matches(_ application: String, exclusions: String) -> Bool {
    names(exclusions).contains { application.localizedCaseInsensitiveContains($0) }
  }
}

struct PrivacyPreferences: View {
  @ObservedObject var store: Store
  @AppStorage("excluded") private var excluded = ExcludedApplications.defaults
  @AppStorage("hideDuringScreenSharing") private var hidden = false
  @State private var managingVault = false
  @State private var requestDisable = false
  @State private var addingApp = false
  @State private var appName = ""
  @State private var runningApps: [String] = []
  private var excludedNames: [String] { ExcludedApplications.names(excluded) }
  @State private var policy = false

  var body: some View {
    Form {
      Section("vault_title") {
        Toggle(
          "vault_enabled",
          isOn: Binding(
            get: { store.library.vault != nil },
            set: { enabled in
              requestDisable = !enabled
              managingVault = true
            }
          ))
        if store.library.vault != nil {
          Button("vault_settings") {
            requestDisable = false
            managingVault = true
          }
          Label("vault_encryption_title", systemImage: "lock.shield")
        }
      }
      Section("tab_privacy") {
        Text(
          "History is stored locally. Configure retention in Storage. Sensitive text filters may miss secrets."
        ).font(.caption)
        Toggle("protect_sensitive_windows", isOn: $store.policy.windows)
        Toggle("ignore_sensitive", isOn: $store.policy.sensitive)
        if store.policy.sensitive {
          Toggle("ignore_otp", isOn: $store.policy.otp)
          Toggle("ignore_long_token", isOn: $store.policy.tokens)
          Toggle("ignore_financial_identity", isOn: $store.policy.identity)
        }
        Toggle("hide_during_screen_sharing", isOn: $hidden)
        Text("Capture protection depends on macOS and the sharing app.")
          .font(.caption).foregroundStyle(.secondary)
        Button("view_policy") { policy = true }
      }
      Section("excluded_apps") {
        if excludedNames.isEmpty { Text("no_excluded_apps").foregroundStyle(.secondary) }
        ForEach(excludedNames, id: \.self) { name in
          HStack {
            Text(verbatim: name)
            Spacer()
            Button(role: .destructive) {
              excluded = excludedNames.filter { $0 != name }.joined(separator: ", ")
            } label: {
              Image(systemName: "minus.circle")
            }.iconHint("remove_excluded_app")
          }
        }
        Button("add_excluded_app_title", systemImage: "plus") {
          appName = ""
          runningApps = Set(
            NSWorkspace.shared.runningApplications
              .filter {
                $0.activationPolicy == .regular
                  && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
              }.compactMap(\.localizedName)
          )
          .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
          addingApp = true
        }.help("add_excluded_app_title")
      }
    }.formStyle(.grouped)
      .sheet(isPresented: $managingVault) {
        VaultView(store: store, incoming: nil, settingsOnly: true, requestDisable: requestDisable)
      }
      .sheet(isPresented: $addingApp) {
        VStack(alignment: .leading, spacing: 12) {
          Text("add_excluded_app_title").font(.headline)
          Text("add_excluded_app_msg").foregroundStyle(.secondary)
          TextField("exclude_app_placeholder", text: $appName).onSubmit(addApp)
          Button("select_app_finder", systemImage: "folder") { pickApp() }.help("select_app_finder")
          if !runningApps.isEmpty {
            Text("running_apps_title").font(.subheadline.bold())
            List(runningApps, id: \.self) { name in
              Button(name) { appName = name }.buttonStyle(.plain)
            }.frame(height: 160)
          }
          HStack {
            Spacer()
            Button("cancel") { addingApp = false }.keyboardShortcut(.cancelAction)
            Button("Add", action: addApp).keyboardShortcut(.defaultAction)
              .disabled(ExcludedApplications.names(appName).isEmpty)
          }
        }.padding(20).frame(width: 420)
      }
      .sheet(isPresented: $policy) { PrivacyPolicySheet() }
  }
  private func pickApp() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.treatsFilePackagesAsDirectories = false
    panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    panel.begin { response in
      guard response == .OK, let url = panel.url, addingApp else { return }
      let bundle = Bundle(url: url)
      appName =
        bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
        ?? url.deletingPathExtension().lastPathComponent
    }
  }
  private func addApp() {
    guard !ExcludedApplications.names(appName).isEmpty else { return }
    excluded = ExcludedApplications.names(excluded + "," + appName).joined(separator: ", ")
    addingApp = false
  }
}

struct PrivacyPolicySheet: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("privacy_policy", systemImage: "shield").font(.title2.bold())
      Text("privacy_native_policy").fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("close") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 480)
  }
}
