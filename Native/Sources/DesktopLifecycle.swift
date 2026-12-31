import UserNotifications
import ServiceManagement
import SwiftUI

@MainActor final class DesktopLifecycle: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
  private var status: NSStatusItem?
  private weak var store: Store?
  private weak var updates: UpdateController?
  private var openSettings: (() -> Void)?

  private static let notificationID = "com.clipflow.native.update"
  private var pendingUpdate = false
  private var notificationTask: Task<Void, Never>?

  func applicationWillFinishLaunching(_ notification: Notification) {
    if NSClassFromString("XCTestCase") == nil {
      UNUserNotificationCenter.current().delegate = self
    }
  }

  private func notifyUpdate(_ tag: String) {
    guard !(NSApp.isActive && store?.keys.mainWindow?.occlusionState.contains(.visible) == true),
          UserDefaults.standard.string(forKey: "notifiedUpdateVersion") != tag else { return }
    notificationTask?.cancel()
    notificationTask = Task { [weak self] in
      let center = UNUserNotificationCenter.current()
      let status = await center.notificationSettings().authorizationStatus
      if status == .notDetermined {
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
      } else if status == .denied { return }
      guard !Task.isCancelled, self?.updates?.notice == tag else { return }
      let content = UNMutableNotificationContent()
      content.title = "ClipFlow · " + UpdateController.title(tag)
      content.body = AppLanguage.text("update_view")
      content.userInfo = ["version": tag]
      let request = UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: nil)
      do {
        try await center.add(request)
        if !Task.isCancelled {
          UserDefaults.standard.set(tag, forKey: "notifiedUpdateVersion")
        }
      } catch {
        // The in-app banner and menu remain available without system notifications.
      }
    }
  }

  private func clearUpdateNotification() {
    notificationTask?.cancel()
    notificationTask = nil
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    center.removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                          didReceive response: UNNotificationResponse) async {
    let request = response.notification.request
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
          let version = request.content.userInfo["version"] as? String else { return }
    let identifier = request.identifier
    await MainActor.run {
      guard identifier == Self.notificationID, Release.newer(version, than: Release.current) else { return }
      UserDefaults.standard.set(version, forKey: "dismissedUpdateVersion")
      openUpdate()
    }
  }

  private func openUpdate() {
    guard let updates, let store else { pendingUpdate = true; return }
    pendingUpdate = false
    if let window = store.keys.mainWindow, window.isMiniaturized { window.deminiaturize(nil) }
    store.showMain()
    updates.openUpdate()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    DispatchQueue.global(qos: .utility).async { ClipboardDrag.removeExpiredImages() }
    if ProcessInfo.processInfo.arguments.contains("--request-quick-paste-access") {
      AccessibilityAccess.request()
    }
    if ProcessInfo.processInfo.arguments.contains("--diagnose-quick-paste") {
      PastePermissions.logCurrentAuthorization()
    }
  }

  func bind(store: Store, updates: UpdateController, openSettings: @escaping () -> Void) {
    self.store = store
    self.updates = updates
    self.openSettings = openSettings
    updates.notify = { [weak self] tag in self?.notifyUpdate(tag) }
    updates.clearNotification = { [weak self] in self?.clearUpdateNotification() }
    if pendingUpdate { openUpdate() }
  }

  func update(dock: Bool, tray: Bool) {
    NSApp.setActivationPolicy(dock ? .regular : .accessory)
    let menuVisible = tray || !dock
    if !menuVisible, let status {
      NSStatusBar.system.removeStatusItem(status)
      self.status = nil
    } else if menuVisible, status == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
      if let button = item.button {
        let image = Bundle.main.url(forResource: "TrayIcon", withExtension: "png")
          .flatMap(NSImage.init(contentsOf:))
        image?.size = NSSize(width: 16, height: 16)
        image?.isTemplate = true
        button.image =
          image ?? NSImage(systemSymbolName: "clipboard", accessibilityDescription: "ClipFlow")
        button.toolTip = AppLanguage.text("main_window")
        button.setAccessibilityLabel("ClipFlow")
        button.target = self
        button.action = #selector(activateStatusItem)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
      }
      status = item
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    guard let store else { return true }
    store.showMain()
    return false
  }

  @objc private func activateStatusItem() {
    guard let status, let button = status.button else { return }
    if NSApp.currentEvent?.type == .rightMouseUp
      || NSApp.currentEvent?.modifierFlags.contains(.control) == true
    {
      let menu = makeMenu()
      menu.delegate = self
      status.menu = menu
      button.performClick(nil)
    } else {
      showMain()
    }
  }

  func menuDidClose(_ menu: NSMenu) {
    status?.menu = nil
  }

  private func makeMenu() -> NSMenu {
    let menu = NSMenu()
    func add(_ key: String, _ action: Selector) -> NSMenuItem {
      let item = NSMenuItem(title: AppLanguage.text(key), action: action, keyEquivalent: "")
      item.target = self
      menu.addItem(item)
      return item
    }
    _ = add("main_window", #selector(showMain))
    _ = add("open_quick_panel", #selector(showQuick))
    let notch = add("Touch Notch", #selector(toggleNotch))
    notch.state = Notch.isEnabled() ? .on : .off
    menu.addItem(.separator())
    let updateItem = add("check_updates", #selector(checkForUpdates))
    if let tag = updates?.latest?.tag_name {
      updateItem.title = UpdateController.title(tag)
    }
    let monitoring = add("clipboard_monitoring", #selector(toggleMonitoring))
    monitoring.state = store?.monitoring == true ? .on : .off
    if let store, !store.publicLibrary.clips.isEmpty {
      let history = NSMenu(title: AppLanguage.text("Clipboard"))
      for clip in store.publicLibrary.clips.prefix(8) {
        let item = NSMenuItem(
          title: String(clip.cardText.prefix(48)), action: #selector(copyRecent(_:)),
          keyEquivalent: "")
        item.target = self
        item.representedObject = clip.id
        history.addItem(item)
      }
      let submenu = NSMenuItem(title: history.title, action: nil, keyEquivalent: "")
      submenu.submenu = history
      menu.addItem(submenu)
    }
    _ = add("Settings…", #selector(showSettings))
    menu.addItem(.separator())
    _ = add("quit_app", #selector(quit))
    return menu
  }

  @objc private func showMain() { store?.showMain() }
  @objc private func showQuick() { store?.quick() }
  @objc private func toggleMonitoring() { store?.monitoring.toggle() }
  @objc private func showSettings() {
    NSApp.activate(ignoringOtherApps: true)
    openSettings?()
  }
  @objc private func quit() { NSApp.terminate(nil) }

  @objc private func toggleNotch() {
    let enabled = !Notch.isEnabled()
    UserDefaults.standard.set(enabled, forKey: "notch")
    Notch.shared.show(enabled)
    store?.keys.setNotch(enabled)
  }

  @objc private func checkForUpdates() { openUpdate() }

  @objc private func copyRecent(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? String, let store,
      let item = store.publicLibrary.clips.first(where: { $0.id == id })
    else { return }
    store.copy(item)
  }
}

@MainActor final class MainWindowCloseBehavior: NSObject, NSWindowDelegate {
  private weak var window: NSWindow?
  private weak var underlying: NSWindowDelegate?
  private let menuVisible: () -> Bool

  init(
    menuVisible: @escaping () -> Bool = {
      let defaults = UserDefaults.standard
      let dock = defaults.object(forKey: "showInDock") as? Bool ?? true
      let tray = defaults.object(forKey: "runInTray") as? Bool ?? true
      return tray || !dock
    }
  ) {
    self.menuVisible = menuVisible
    super.init()
  }

  func install(on window: NSWindow) {
    guard self.window !== window || window.delegate !== self else { return }
    uninstall()
    self.window = window
    underlying = window.delegate
    window.delegate = self
  }

  func uninstall() {
    if let window, window.delegate === self { window.delegate = underlying }
    window = nil
    underlying = nil
  }

  override func responds(to selector: Selector!) -> Bool {
    super.responds(to: selector) || underlying?.responds(to: selector) == true
  }

  override func forwardingTarget(for selector: Selector!) -> Any? {
    if underlying?.responds(to: selector) == true { return underlying }
    return super.forwardingTarget(for: selector)
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard underlying?.windowShouldClose?(sender) ?? true else { return false }
    guard sender.attachedSheet == nil, menuVisible() else { return true }
    sender.orderOut(nil)
    return false
  }
}

enum LoginRegistration {
  static var registered: Bool {
    isRegistered(SMAppService.mainApp.status) || LoginLaunchAgent.exists
  }

  static func isRegistered(_ status: SMAppService.Status) -> Bool {
    status == .enabled || status == .requiresApproval
  }

  static func set(_ enabled: Bool) throws {
    let service = SMAppService.mainApp
    if enabled {
      guard !isRegistered(service.status), !LoginLaunchAgent.exists else { return }
      do {
        try service.register()
      } catch {
        if isRegistered(service.status) { return }
        let failure = error as NSError
        // Service Management can fail to resolve the running bundle after an app update.
        guard failure.domain == "SMAppServiceErrorDomain", failure.code == Int(EPERM),
          Bundle.main.bundleURL.deletingLastPathComponent().path == "/Applications"
        else { throw error }
        try LoginLaunchAgent.install()
      }
    } else {
      if isRegistered(service.status) {
        do {
          try service.unregister()
        } catch {
          if service.status != .notRegistered { throw error }
        }
      }
      try LoginLaunchAgent.remove()
    }
  }

  static func repair() throws {
    try set(false)
    try set(true)
  }
}

private enum LoginLaunchAgent {
  private static let label = "com.clipflow.native.open-at-login"
  private static var plist: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
      .appendingPathComponent(label + ".plist")
  }

  static var exists: Bool { FileManager.default.fileExists(atPath: plist.path) }
  static var needsApproval: Bool {
    exists && SMAppService.statusForLegacyPlist(at: plist) == .requiresApproval
  }

  static func install() throws {
    let properties: [String: Any] = [
      "Label": label,
      "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundleURL.path],
      "AssociatedBundleIdentifiers": ["com.clipflow.native"],
      "LimitLoadToSessionType": "Aqua",
      "RunAtLoad": true,
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0)
    try FileManager.default.createDirectory(
      at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: plist, options: .atomic)
  }

  static func remove() throws {
    if exists { try FileManager.default.removeItem(at: plist) }
  }
}

struct LaunchAtLoginSetting: View {
  @State private var status = SMAppService.mainApp.status
  @State private var failure: String?
  @State private var launchAgentExists = false
  @State private var launchAgentNeedsApproval = false
  private var registered: Bool { LoginRegistration.isRegistered(status) || launchAgentExists }

  private var needsApproval: Bool { status == .requiresApproval || launchAgentNeedsApproval }

  var body: some View {
    Group {
      Toggle(
        "Launch at login",
        isOn: Binding(get: { registered }, set: { enabled in
          updateRegistration { try LoginRegistration.set(enabled) }
        }))
      if needsApproval {
        Text("login_items_hint").font(.caption).foregroundStyle(.secondary)
      }
      if needsApproval || failure != nil {
        Button("open_login_items") { SMAppService.openSystemSettingsLoginItems() }
      }
      if registered {
        Button("repair_login_item") { updateRegistration(LoginRegistration.repair) }
      }
      if let failure {
        VStack(alignment: .leading) {
          Text("open_at_login_failed")
          Text(verbatim: failure)
        }.font(.caption).foregroundStyle(.red)
      }
    }
    .onAppear { refreshStatus() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in refreshStatus() }
  }

  private func updateRegistration(_ change: () throws -> Void) {
    failure = nil
    do { try change() } catch { failure = error.localizedDescription }
    refreshStatus()
  }

  private func refreshStatus() {
    status = SMAppService.mainApp.status
    launchAgentExists = LoginLaunchAgent.exists
    launchAgentNeedsApproval = LoginLaunchAgent.needsApproval
  }
}
