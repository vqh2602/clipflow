import CryptoKit
import XCTest

@testable import ClipFlow

final class ServiceTests: XCTestCase {
  func testTranslation() throws {
    let url = try XCTUnwrap(Translation.request(text: "a+b & c", target: "vi").url)
    XCTAssertTrue(url.absoluteString.contains("q=a%2Bb%20%26%20c"))
    let data = Data(#"[[["Xin ","Hi"],["chào","there"]],null,"en"]"#.utf8)
    XCTAssertEqual(try Translation.parse(data), "Xin chào")
    let mixed = Data(#"[[null,["Hola","Hello"],42,[" mundo"," world"]]]"#.utf8)
    XCTAssertEqual(try Translation.parse(mixed), "Hola mundo")
    let explicit = try XCTUnwrap(Translation.request(text: "Hello", target: "es", source: "en").url)
    XCTAssertTrue(explicit.absoluteString.contains("sl=en"))
    XCTAssertThrowsError(try Translation.request(text: "Hello", target: "es", source: "invalid"))
    XCTAssertThrowsError(try Translation.parse(Data("[]".utf8)))
  }
  func testUpdates() throws {
    XCTAssertTrue(Release.newer("v1.10.0", than: "1.9.2"))
    XCTAssertFalse(Release.newer("v2.0", than: "2.0.0"))
    let data = Data(
      #"{"tag_name":"1.1.2","assets":[{"name":"clipflow-macos.zip","browser_download_url":"https://example.org/app.zip"},{"name":"ClipFlow-macOS-Swift.zip","browser_download_url":"https://github.com/vqh2602/paste_plus/releases/download/v1.1.2/clipflow-macos-swift.zip"}]}"#
        .utf8)
    let release = try JSONDecoder().decode(Release.self, from: data)
    let asset = try XCTUnwrap(release.asset)
    XCTAssertEqual(asset.name, "ClipFlow-macOS-Swift.zip")
    XCTAssertThrowsError(
      try Installer.stage(URL(fileURLWithPath: "/missing"), asset: asset, current: .main))
    XCTAssertThrowsError(try Installer.verify(Bundle.main.bundleURL, current: .main))
  }
}

extension ServiceTests {
  func testInstallInTemporaryDirectory() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    func run(_ path: String, _ args: [String]) throws {
      let p = Process()
      p.executableURL = URL(fileURLWithPath: path)
      p.arguments = args
      try p.run()
      p.waitUntilExit()
      XCTAssertEqual(p.terminationStatus, 0)
    }
    func fixture(_ name: String, _ version: String) throws -> URL {
      let app = root.appendingPathComponent(name + ".app", isDirectory: true)
      let contents = app.appendingPathComponent("Contents", isDirectory: true)
      let folder = contents.appendingPathComponent("MacOS", isDirectory: true)
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
      try fm.copyItem(
        at: URL(fileURLWithPath: "/usr/bin/true"), to: folder.appendingPathComponent("ClipFlow"))
      let info = [
        "CFBundleIdentifier": "com.clipflow.native", "CFBundleName": "ClipFlow",
        "CFBundlePackageType": "APPL", "CFBundleExecutable": "ClipFlow", "CFBundleVersion": "1",
        "CFBundleShortVersionString": version,
      ]
      try PropertyListEncoder().encode(info).write(
        to: contents.appendingPathComponent("Info.plist"))
      try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
      return app
    }
    let old = try fixture("Old", "1.0.0")
    let new = try fixture("New", "99.0.0")
    let current = try XCTUnwrap(Bundle(url: old))
    let zip = root.appendingPathComponent("release.zip")
    try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", new.path, zip.path])
    let sha = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }
      .joined()
    let asset = Release.Asset(
      name: "clipflow-macos-swift.zip", browser_download_url: zip, digest: "sha256:" + sha)
    let staged = try Installer.stage(zip, asset: asset, current: current)
    defer { staged.discard() }
    try Installer.replace(staged.app, current: current)
    let info = try PropertyListDecoder().decode(
      [String: String].self,
      from: Data(contentsOf: old.appendingPathComponent("Contents/Info.plist")))
    XCTAssertEqual(info["CFBundleShortVersionString"], "99.0.0")
    XCTAssertTrue(
      try fm.contentsOfDirectory(atPath: root.path).contains { $0.hasPrefix("ClipFlow-backup-") })
  }
}

extension ServiceTests {
  func testPastePermissionsDistinguishKeyboardAndScopedAccess() {
    let missing = PastePermissions(accessibility: false, keyboardEvents: false)
    XCTAssertNil(missing.method(scopedAccess: false))
    XCTAssertEqual(missing.method(scopedAccess: true), .menu)
    let keyboardOnly = PastePermissions(accessibility: false, keyboardEvents: true)
    XCTAssertEqual(keyboardOnly.method(scopedAccess: false), .keyboard)
    XCTAssertEqual(keyboardOnly.method(scopedAccess: true), .keyboard)
    let accessibilityOnly = PastePermissions(accessibility: true, keyboardEvents: false)
    XCTAssertNil(accessibilityOnly.method(scopedAccess: false))
    XCTAssertEqual(accessibilityOnly.method(scopedAccess: true), .menu)
    let both = PastePermissions(accessibility: true, keyboardEvents: true)
    XCTAssertEqual(both.method(scopedAccess: false), .keyboard)
    XCTAssertEqual(both.method(scopedAccess: true), .keyboard)
  }

  func testAccessibilityResetIsLimitedToClipFlowSwift() {
    XCTAssertEqual(
      AccessibilityAccess.resetArguments(bundleID: "com.clipflow.native"),
      ["reset", "Accessibility", "com.clipflow.native"])
    XCTAssertNil(AccessibilityAccess.resetArguments(bundleID: "com.clipflow.clipflow"))
    XCTAssertNil(AccessibilityAccess.resetArguments(bundleID: ""))
  }

  func testAboutLicensesArePackaged() throws {
    let clipFlow = try XCTUnwrap(LicenseSheet.text(for: "ClipFlow"))
    let runtime = try XCTUnwrap(LicenseSheet.text(for: "llama.cpp"))
    XCTAssertTrue(clipFlow.contains("MIT License"))
    XCTAssertTrue(clipFlow.contains("ClipFlow Authors"))
    XCTAssertTrue(runtime.contains("MIT"))
  }
}

extension ServiceTests {
  func testReleaseSelectionSeparatesNativeFromFlutter() throws {
    let releases = Data(
      """
      [
        {"tag_name":"v9.0.0","assets":[
          {"name":"clipflow-macos.zip","browser_download_url":"https://github.com/vqh2602/paste_plus/releases/download/v9.0.0/clipflow-macos.zip"}
        ]},
        {"tag_name":"v3.0.0","prerelease":true,"assets":[
          {"name":"clipflow-macos-swift.zip","browser_download_url":"https://github.com/vqh2602/paste_plus/releases/download/v3.0.0/clipflow-macos-swift.zip"}
        ]},
        {"tag_name":"v2.3.0","html_url":"https://github.com/vqh2602/clipflow/releases/tag/v2.3.0","assets":[
          {"name":"clipflow-macos-swift.zip","browser_download_url":"https://github.com/vqh2602/clipflow/releases/download/v2.3.0/clipflow-macos-swift.zip","digest":"sha256:\(String(repeating: "a", count: 64))"}
        ]},
        {"tag_name":"v2.1.0","assets":[
          {"name":"clipflow-macos-swift.zip","browser_download_url":"https://github.com/vqh2602/paste_plus/releases/download/v2.1.0/clipflow-macos-swift.zip"}
        ]}
      ]
      """.utf8)
    let decoded = try JSONDecoder().decode([Release].self, from: releases)
    XCTAssertNil(decoded[0].asset)
    XCTAssertNil(decoded[3].downloadableAsset)
    let release = try XCTUnwrap(Release.newestNative(in: decoded))
    XCTAssertEqual(release.tag_name, "v2.3.0")
    XCTAssertEqual(release.releasePage.lastPathComponent, "v2.3.0")
    XCTAssertNotNil(release.downloadableAsset)
    XCTAssertFalse(Release.newer("v9.0.0-rc1", than: "2.0.0"))
  }
}

extension ServiceTests {
  @MainActor func testUpdateNotificationOpensOnlyOnClick() async throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    var tag = "v901.0.1"
    var calls = 0
    let updates = UpdateController(preferences: prefs) {
      calls += 1
      return Release(tag_name: tag, body: "Notes", assets: [], html_url: nil, prerelease: false, draft: false)
    }
    var notifications = [String]()
    updates.notify = { notifications.append($0) }
    await updates.check(automatic: true)
    XCTAssertFalse(updates.show)
    XCTAssertEqual(updates.notice, tag)
    await updates.check(automatic: true)
    XCTAssertEqual(notifications, [tag])
    updates.openUpdate()
    XCTAssertTrue(updates.show)
    XCTAssertNil(updates.notice)
    XCTAssertNil(updates.progress)
    XCTAssertEqual(updates.latest?.body, "Notes")
    XCTAssertEqual(calls, 2)
    updates.show = false
    await updates.check(automatic: true)
    XCTAssertNil(updates.notice)
    tag = "v901.0.2"
    await updates.check(automatic: true)
    XCTAssertEqual(updates.notice, tag)
    XCTAssertEqual(notifications.count, 2)
    updates.setAutomatic(false)
    XCTAssertNil(updates.notice)
    await updates.check()
    XCTAssertNil(updates.notice)
    XCTAssertEqual(updates.latest?.tag_name, tag)
    tag = Release.current
    await updates.check(automatic: true)
    XCTAssertNil(updates.latest)
    XCTAssertNil(updates.notice)
    XCTAssertEqual(notifications.count, 2)
  }

  @MainActor func testUpdateNoticeDismissalPersistsAndColdOpenFetches() async throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let release = Release(tag_name: "v901.2.3", body: nil, assets: [], html_url: nil, prerelease: false, draft: false)
    let first = UpdateController(preferences: prefs) { release }
    await first.check(automatic: true)
    first.dismissNotice()
    XCTAssertFalse(first.show)
    let next = UpdateController(preferences: prefs) { release }
    await next.check(automatic: true)
    XCTAssertNil(next.notice)
    let cold = UpdateController(preferences: prefs) { release }
    cold.openUpdate()
    XCTAssertTrue(cold.show)
    for _ in 0..<50 where cold.latest == nil { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertEqual(cold.latest?.tag_name, release.tag_name)
    XCTAssertNil(cold.notice)
    XCTAssertNil(cold.progress)
  }
}

extension ServiceTests {
  @MainActor func testAutomaticCheckStartsOnceAndStopsCleanly() async throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    var calls = 0
    let updates = UpdateController(preferences: prefs) {
      calls += 1
      try await Task.sleep(for: .seconds(30))
      return nil
    }
    updates.setAutomatic(true)
    updates.setAutomatic(true)
    defer { updates.setAutomatic(false) }
    for _ in 0..<80 where !updates.working { try await Task.sleep(for: .milliseconds(60)) }
    XCTAssertEqual(calls, 1)
    updates.setAutomatic(false)
    for _ in 0..<50 where updates.working { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertFalse(updates.working)
    XCTAssertTrue(updates.message.isEmpty)
    XCTAssertNil(updates.notice)
  }
}
