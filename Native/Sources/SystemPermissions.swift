import ApplicationServices
import CoreGraphics
import OSLog
import SwiftUI

struct PastePermissions {
  private static let log = Logger(subsystem: "com.clipflow.native", category: "QuickPaste")
  enum Method { case keyboard, menu }

  let accessibility: Bool
  let keyboardEvents: Bool
  var systemWideAccessibility = false

  func method(scopedAccess: Bool) -> Method? {
    if keyboardEvents { return .keyboard }
    // Only the target's AX operation can establish whether scoped access works.
    return scopedAccess ? .menu : nil
  }

  static var current: Self {
    Self(
      accessibility: AXIsProcessTrusted(), keyboardEvents: CGPreflightPostEventAccess(),
      systemWideAccessibility: supportsScopedAccess && AccessibilityAccess.hasSystemWideAccess())
  }

  static func logCurrentAuthorization() {
    let report = current
    Self.log.notice("Accessibility: \(report.accessibility), all apps: \(report.systemWideAccessibility), keyboard posting: \(report.keyboardEvents).")
  }

  static var supportsScopedAccess: Bool {
    if #available(macOS 27.3, *) { return true }
    return false
  }

  static var settingsHint: LocalizedStringKey {
    if supportsScopedAccess { return "paste_permissions_scoped_hint" }
    if #available(macOS 27, *) { return "paste_permissions_device_hint" }
    return "paste_permissions_legacy_hint"
  }

  @MainActor static func requestKeyboardEvents() {
    if !CGRequestPostEventAccess() { AccessibilityAccess.openSettings() }
  }
}

enum AccessibilityAccess {
  static func hasSystemWideAccess(prompt: Bool = false) -> Bool {
    // These AX option values are available at runtime on 27.3. The 27.2 SDK does not expose them.
    AXIsProcessTrustedWithOptions([
      "AXTrustedCheckOptionTargetBundleIdentifier": "*",
      kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt,
    ] as CFDictionary)
  }

  @MainActor static func request() {
    if PastePermissions.supportsScopedAccess {
      // Register this running bundle in Settings' Recently Requested list.
      if !hasSystemWideAccess() { _ = hasSystemWideAccess(prompt: true) }
      openSettings()
      return
    }
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) { openSettings() }
  }

  @MainActor static func openSettings() {
    let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    NSWorkspace.shared.open(url)
  }

  static func resetArguments(bundleID: String) -> [String]? {
    guard bundleID == "com.clipflow.native" else { return nil }
    return ["reset", "Accessibility", bundleID]
  }

  static func reset(bundleID: String) -> Bool {
    guard let arguments = resetArguments(bundleID: bundleID) else { return false }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
    process.arguments = arguments
    do {
      try process.run()
      process.waitUntilExit()
      return process.terminationReason == .exit && process.terminationStatus == 0
    } catch { return false }
  }
}

enum ApplicationRestart {
  @MainActor static func request() throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    // Wait for the running instance to exit before opening the same bundle.
    let script = """
      i=0
      while kill -0 "$1" 2>/dev/null; do
        [ "$i" -lt 100 ] || exit 1
        i=$((i+1))
        /bin/sleep 0.1
      done
      exec /usr/bin/open "$2"
      """
    process.arguments = [
      "-c", script, "clipflow-restart", String(ProcessInfo.processInfo.processIdentifier),
      Bundle.main.bundleURL.path,
    ]
    try process.run()
    NSApp.terminate(nil)
  }
}

struct SystemPermissionSettings: View {
  @State private var permissions = PastePermissions.current
  @State private var resetting = false
  @State private var confirm = false
  @State private var error: LocalizedStringKey?

  var body: some View {
    Section("system_permissions") {
      PastePermissionRows(permissions: $permissions).disabled(resetting)
      if !PastePermissions.supportsScopedAccess {
        Button("paste_permissions_refresh") { permissions = .current }.disabled(resetting)
        Button("reset_permission") { confirm = true }.disabled(resetting)
      }
      Button("restart_app") {
        do { try ApplicationRestart.request() } catch { self.error = "restart_app_failed" }
      }.disabled(resetting)
      if resetting { ProgressView().controlSize(.small) }
      if let error { Text(error).foregroundStyle(.red).font(.caption) }
    }
    .onAppear { permissions = .current }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      permissions = .current
    }
    .confirmationDialog("reset_permission", isPresented: $confirm) {
      Button("reset", role: .destructive) { reset() }
    } message: {
      Text("reset_permission_sub")
    }
  }

  private func reset() {
    guard let bundleID = Bundle.main.bundleIdentifier else { return }
    resetting = true
    error = nil
    Task {
      let success = await Task.detached(priority: .userInitiated) {
        AccessibilityAccess.reset(bundleID: bundleID)
      }.value
      resetting = false
      if success {
        AccessibilityAccess.request()
        permissions = .current
      } else {
        error = "reset_permission_failed"
      }
    }
  }
}

struct PastePermissionRows: View {
  @Binding var permissions: PastePermissions

  var body: some View {
    if PastePermissions.supportsScopedAccess {
      LabeledContent("accessibility_permission") {
        if permissions.systemWideAccessibility {
          Label("granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        }
        Button("paste_permissions_open_settings") { AccessibilityAccess.request() }
      }
      if !permissions.systemWideAccessibility {
        Text(PastePermissions.settingsHint).font(.caption).foregroundStyle(.secondary)
      }
    } else {
      permissionRow("accessibility_permission", granted: permissions.accessibility) {
        AccessibilityAccess.request()
      }
      permissionRow("paste_keyboard_permission", granted: permissions.keyboardEvents) {
        PastePermissions.requestKeyboardEvents()
      }
      if !permissions.accessibility || !permissions.keyboardEvents {
        Text(PastePermissions.settingsHint).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func permissionRow(
    _ title: LocalizedStringKey, granted: Bool, request: @escaping () -> Void
  ) -> some View {
    LabeledContent(title) {
      if granted {
        Label("granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
      } else {
        Button {
          request()
          permissions = .current
        } label: {
          Label("paste_permission_missing", systemImage: "exclamationmark.circle")
        }.help("grant_permission")
      }
    }
  }
}
