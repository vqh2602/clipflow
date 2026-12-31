import CryptoKit
import Security
import SwiftUI

struct Release: Decodable {
  struct Asset: Decodable {
    let name: String
    let browser_download_url: URL
    let digest: String?
  }
  let tag_name: String
  let body: String?
  let assets: [Asset]
  let html_url: URL?
  let prerelease: Bool?
  let draft: Bool?

  static let source = URL(string: "https://github.com/vqh2602/clipflow")!
  static let page = source.appending(path: "releases")
  static let api = URL(
    string: "https://api.github.com/repos/vqh2602/clipflow/releases?per_page=30")!
  static let current =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"

  static func version(_ value: String) -> [Int]? {
    let tag = value.hasPrefix("v") ? String(value.dropFirst()) : value
    guard tag.range(of: #"^[0-9]+(?:\.[0-9]+){0,2}$"#, options: .regularExpression) != nil
    else { return nil }
    let components = tag.split(separator: ".")
    let numbers = components.compactMap { Int($0) }
    guard numbers.count == components.count else { return nil }
    return numbers + Array(repeating: 0, count: 3 - numbers.count)
  }

  static func newer(_ remote: String, than local: String) -> Bool {
    guard let remote = version(remote), let local = version(local) else { return false }
    return local.lexicographicallyPrecedes(remote)
  }

  static func trusted(_ url: URL, pathPrefix: String) -> Bool {
    guard url.scheme == "https", url.host == "github.com", url.port == nil,
      url.user == nil, url.password == nil
    else { return false }
    let currentPath = "/vqh2602/clipflow/releases/" + pathPrefix
    let legacyPath = "/vqh2602/paste_plus/releases/" + pathPrefix
    return url.path.hasPrefix(currentPath) || url.path.hasPrefix(legacyPath)
  }

  var releasePage: URL {
    if let html_url, Self.trusted(html_url, pathPrefix: "tag/") {
      return html_url
    }
    return Self.page
  }

  var asset: Asset? {
    assets.first { candidate in
      let url = candidate.browser_download_url
      return candidate.name.lowercased() == "clipflow-macos-swift.zip"
        && url.lastPathComponent.lowercased() == candidate.name.lowercased()
        && Self.trusted(url, pathPrefix: "download/")
    }
  }
  var downloadableAsset: Asset? {
    guard let asset, let digest = asset.digest,
      digest.range(of: #"^sha256:[0-9a-f]{64}$"#, options: .regularExpression) != nil
    else { return nil }
    return asset
  }

  static func newestNative(in releases: [Self]) -> Self? {
    releases.filter {
      $0.draft != true && $0.prerelease != true && $0.asset != nil && version($0.tag_name) != nil
    }.max { newer($1.tag_name, than: $0.tag_name) }
  }

  static func check() async throws -> Self? {
    var request = URLRequest(url: api, timeoutInterval: 15)
    request.setValue("ClipFlowApp", forHTTPHeaderField: "User-Agent")
    request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    return newestNative(in: try JSONDecoder().decode([Self].self, from: data))
  }
}

enum UpgradeError: LocalizedError {
  case digest, archive, wrongApp, signature
  var errorDescription: String? {
    switch self {
    case .digest: return "Cannot verify the downloaded archive."
    case .archive: return "Failed to extract the release."
    case .wrongApp: return "The release does not contain a newer native ClipFlow app."
    case .signature: return "The new app’s signature does not match this installation."
    }
  }
}
struct StagedUpdate: Sendable {
  let app: URL
  let directory: URL
  func discard() { try? FileManager.default.removeItem(at: directory) }
}

enum Installer {
  static func verify(_ url: URL, current: Bundle) throws {
    guard let bundle = Bundle(url: url), bundle.bundleIdentifier == "com.clipflow.native",
      bundle.bundleIdentifier == current.bundleIdentifier,
      let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
      let installed = current.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
      Release.newer(version, than: installed)
    else { throw UpgradeError.wrongApp }
    var currentCode: SecStaticCode?
    var candidate: SecStaticCode?
    let flags = SecCSFlags(rawValue: 0)
    guard
      SecStaticCodeCreateWithPath(current.bundleURL as CFURL, flags, &currentCode) == errSecSuccess,
      let currentCode,
      SecStaticCodeCreateWithPath(url as CFURL, flags, &candidate) == errSecSuccess, let candidate
    else { throw UpgradeError.signature }
    var info: CFDictionary?
    guard
      SecCodeCopySigningInformation(
        currentCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
    else { throw UpgradeError.signature }
    var requirement: SecRequirement?
    if (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] != nil {
      guard SecCodeCopyDesignatedRequirement(currentCode, flags, &requirement) == errSecSuccess,
        requirement != nil
      else { throw UpgradeError.signature }
    }
    let check = SecCSFlags(
      rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
    guard SecStaticCodeCheckValidity(candidate, check, requirement) == errSecSuccess else {
      throw UpgradeError.signature
    }
  }
  static func stage(_ archive: URL, asset: Release.Asset, current: Bundle) throws -> StagedUpdate {
    guard let digest = asset.digest,
      digest == "sha256:"
        + SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe)).map({
          String(format: "%02x", $0)
        }).joined()
    else { throw UpgradeError.digest }
    let fm = FileManager.default
    let dir = try fm.url(
      for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: current.bundleURL,
      create: true)
    do {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
      process.arguments = ["-x", "-k", archive.path, dir.path]
      try process.run()
      process.waitUntilExit()
      guard process.terminationStatus == 0,
        let enumerator = fm.enumerator(
          at: dir, includingPropertiesForKeys: nil,
          options: [.skipsHiddenFiles, .skipsPackageDescendants])
      else { throw UpgradeError.archive }
      for case let url as URL in enumerator where url.pathExtension == "app" {
        guard url.resolvingSymlinksInPath().path.hasPrefix(dir.resolvingSymlinksInPath().path + "/")
        else { throw UpgradeError.archive }
        try verify(url, current: current)
        return StagedUpdate(app: url, directory: dir)
      }
      throw UpgradeError.wrongApp
    } catch {
      try? fm.removeItem(at: dir)
      throw error
    }
  }
  static func replace(_ staged: URL, current: Bundle) throws {
    try verify(staged, current: current)
    let backup = "ClipFlow-backup-" + UUID().uuidString + ".app"
    _ = try FileManager.default.replaceItemAt(
      current.bundleURL, withItemAt: staged, backupItemName: backup,
      options: [.withoutDeletingBackupItem, .usingNewMetadataOnly])
  }
}
@MainActor final class UpdateController: ObservableObject {
  @Published private(set) var latest: Release?
  @Published private(set) var message = ""
  @Published private(set) var working = false
  @Published private(set) var progress: Progress?
  @Published private(set) var staged: StagedUpdate?
  @Published private(set) var needsRestart = false
  @Published var show = false
  private var task: URLSessionDownloadTask?
  private var ticket: UUID?

  @Published private(set) var notice: String?
  private var schedule: Task<Void, Never>?
  private let preferences: UserDefaults
  private let fetch: () async throws -> Release?
  var notify: ((String) -> Void)?
  var clearNotification: (() -> Void)?

  init(preferences: UserDefaults = .standard, fetch: @escaping () async throws -> Release? = Release.check) {
    self.preferences = preferences
    self.fetch = fetch
  }

  static func title(_ tag: String) -> String {
    AppLanguage.text("update_available_version").replacingOccurrences(of: "@v", with: tag)
  }

  // Owned by the app controller so hiding the main window doesn't stop tray checks.
  func setAutomatic(_ enabled: Bool) {
    if !enabled {
      schedule?.cancel()
      schedule = nil
      notice = nil
      clearNotification?()
      return
    }
    guard schedule == nil else { return }
    schedule = Task { [weak self] in
      do {
        try await Task.sleep(for: .seconds(3))
        while !Task.isCancelled, self != nil {
          await self?.check(automatic: true)
          try await Task.sleep(for: .seconds(6 * 60 * 60))
        }
      } catch { return }
    }
  }

  func dismissNotice() {
    if let tag = notice {
      preferences.set(tag, forKey: "dismissedUpdateVersion")
    }
    notice = nil
    clearNotification?()
  }

  func openUpdate() {
    dismissNotice()
    show = true
    if latest == nil { Task { await check() } }
  }

  func check(automatic: Bool = false) async {
    guard !working, staged == nil, !needsRestart else { return }
    working = true
    let previousMessage = message
    defer {
      working = false
      if Task.isCancelled { message = previousMessage }
    }
    message = AppLanguage.text("checking_updates")
    do {
      let release = try await fetch()
      guard !Task.isCancelled else { return }
      if let release, Release.newer(release.tag_name, than: Release.current) {
        latest = release
        let tag = release.tag_name
        message = Self.title(tag)
        if automatic && !show && preferences.string(forKey: "dismissedUpdateVersion") != tag {
          if notice != tag {
            notice = tag
            notify?(tag)
          }
        } else {
          dismissNotice()
        }
      } else {
        latest = nil
        notice = nil
        clearNotification?()
        message = AppLanguage.text(
          release == nil ? "native_update_unavailable" : "native_up_to_date")
      }
    } catch {
      if !Task.isCancelled { message = AppLanguage.text("update_check_failed") }
    }
  }

  func download() {
    guard !working, staged == nil, !needsRestart, let asset = latest?.downloadableAsset else {
      return
    }
    dismissNotice()
    let attempt = UUID()
    ticket = attempt
    working = true
    message = AppLanguage.text("native_update_downloading")
    let download = URLSession.shared.downloadTask(with: asset.browser_download_url) {
      [weak self] url, response, error in
      let result = Result<StagedUpdate, Error> {
        guard let url, (response as? HTTPURLResponse)?.statusCode == 200 else {
          throw error ?? URLError(.badServerResponse)
        }
        return try Installer.stage(url, asset: asset, current: .main)
      }
      DispatchQueue.main.async {
        guard let self, self.ticket == attempt else {
          if case .success(let update) = result { update.discard() }
          return
        }
        self.ticket = nil
        self.task = nil
        self.working = false
        self.progress = nil
        switch result {
        case .success(let update):
          self.staged = update
          self.message = AppLanguage.text("native_update_ready")
        case .failure(let error): self.message = error.localizedDescription
        }
      }
    }
    task = download
    progress = download.progress
    download.resume()
  }

  func cancelDownload() {
    guard let task else { return }
    ticket = nil
    self.task = nil
    task.cancel()
    working = false
    progress = nil
    message = AppLanguage.text("native_update_canceled")
  }

  func discardUpdate() {
    staged?.discard()
    staged = nil
    message = ""
  }

  func install() {
    guard let staged, !working else { return }
    do {
      try Installer.replace(staged.app, current: .main)
      discardUpdate()
      needsRestart = true
      restart()
    } catch { message = error.localizedDescription }
  }

  func restart() {
    guard needsRestart else { return }
    do { try ApplicationRestart.request() } catch {
      message = AppLanguage.text("restart_app_failed")
    }
  }
}

struct UpdateBanner: View {
  @ObservedObject var updates: UpdateController

  var body: some View {
    if let tag = updates.notice {
      HStack(spacing: 12) {
        Button(action: updates.openUpdate) {
          HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").font(.title).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
              Text(verbatim: UpdateController.title(tag)).font(.headline)
              Text("update_view").font(.callout).foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        Button(action: updates.dismissNotice) {
          Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
        }.buttonStyle(.plain).accessibilityLabel(Text("close")).help("close")
      }.padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4).padding(16)
    }
  }
}

struct UpdateView: View {
  @ObservedObject var updates: UpdateController
  @AppStorage("automaticUpdates") var auto = true
  @State var confirm = false
  @State private var licenses = false
  var body: some View {
    Form {
      Section {
        LabeledContent {
          Text(verbatim: Release.current).foregroundStyle(.secondary)
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text("ClipFlow").font(.headline)
            Text("about_tagline").font(.caption).foregroundStyle(.secondary)
          }
        }
        Link("github_source", destination: Release.source)
        Button("open_source_licenses") { licenses = true }
      }
      Section("check_updates") {
        Toggle("update_automatic", isOn: $auto)
        Button("check_updates") { Task { await updates.check() } }
          .disabled(updates.working || updates.staged != nil || updates.needsRestart)
        if !updates.message.isEmpty { Text(verbatim: updates.message) }
        if let progress = updates.progress {
          ProgressView(progress)
          Button("cancel") { updates.cancelDownload() }
        }
        if updates.needsRestart {
          Button("restart_app") { updates.restart() }
        } else if updates.staged != nil {
          Button("native_update_install") { confirm = true }.confirmationDialog(
            "native_update_confirm", isPresented: $confirm, titleVisibility: .visible
          ) { Button("native_update_install") { updates.install() } }
          Button("cancel") { updates.discardUpdate() }
        } else if let release = updates.latest, !updates.working {
          if release.downloadableAsset != nil {
            Button("native_update_download") { updates.download() }
          } else {
            Text("native_update_digest_missing").font(.caption).foregroundStyle(.secondary)
          }
        }
        if updates.working && updates.progress == nil { ProgressView().controlSize(.small) }
        Link("Releases", destination: updates.latest?.releasePage ?? Release.page)
      }
      if let notes = updates.latest?.body {
        Section("Release notes") { Text(notes).textSelection(.enabled) }
      }
    }.formStyle(.grouped)
      .sheet(isPresented: $licenses) { LicenseSheet() }
  }
}

struct LicenseSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var selected = "ClipFlow"
  static let entries = ["ClipFlow", "llama.cpp", "phone_numbers_parser"]

  static func text(for name: String, bundle: Bundle = .main) -> String? {
    let resource = (name == "llama.cpp" ? "llama" : name) + "-LICENSE"
    guard let path = bundle.url(forResource: resource, withExtension: "txt") else { return nil }
    return try? String(contentsOf: path, encoding: .utf8)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("open_source_licenses", systemImage: "doc.text").font(.title2.bold())
      Picker("open_source_licenses", selection: $selected) {
        ForEach(Self.entries, id: \.self) { Text(verbatim: $0).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
      ScrollView {
        if let license = Self.text(for: selected) {
          Text(verbatim: license).font(.system(.caption, design: .monospaced))
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
      }.frame(height: 260)
      HStack {
        Spacer()
        Button("close") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 540)
  }
}
