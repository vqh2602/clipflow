import Carbon
import AppKit
import ApplicationServices

// A native mixed drop lets the receiver choose just one representation.
// Intercept only our own drag over a recognized chat editor. Everywhere else
// the drag continues to expose its normal text, images and file URLs.
@MainActor struct ChatEditor {
  let app: NSRunningApplication
  let element: AXUIElement
  let frame: CGRect

  static func screenRect(_ rect: CGRect, desktopTop: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: desktopTop - rect.maxY, width: rect.width, height: rect.height)
  }

  static func isEditor(role: String?, subrole: String?, editable: Bool) -> Bool {
    guard subrole != "AXSecureTextField", subrole != "AXSearchField" else { return false }
    return role == "AXTextArea" || role == "AXTextField" || role == "AXComboBox" && editable
      || role == "AXGroup" && editable
  }

  static func chatWebsite(_ url: URL) -> Bool {
    guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
    return ["chatgpt.com", "chat.openai.com", "web.telegram.org", "chat.zalo.me",
            "web.whatsapp.com", "claude.ai", "gemini.google.com", "app.slack.com", "discord.com"].contains(host)
  }

  private static func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, key as CFString, &result) == .success else { return nil }
    return result
  }

  private static func parent(_ node: AXUIElement) -> AXUIElement? {
    guard let value = attribute(node, kAXParentAttribute), CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  private static func webChat(_ node: AXUIElement) -> Bool {
    var ancestor: AXUIElement? = node
    for _ in 0..<20 {
      guard let current = ancestor else { break }
      if attribute(current, kAXRoleAttribute) as? String == "AXWebArea" {
        let address = attribute(current, kAXURLAttribute) ?? attribute(current, kAXDocumentAttribute)
        if let url = address as? URL { return chatWebsite(url) }
        if let raw = address as? String,
           let url = URL(string: raw) { return chatWebsite(url) }
        return false
      }
      ancestor = parent(current)
    }
    return false
  }

  private static func bounds(_ node: AXUIElement) -> CGRect? {
    guard let pos = attribute(node, kAXPositionAttribute), CFGetTypeID(pos) == AXValueGetTypeID(),
          let size = attribute(node, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID()
    else { return nil }
    var rect = CGRect.zero
    guard AXValueGetValue(pos as! AXValue, .cgPoint, &rect.origin),
          AXValueGetValue(size as! AXValue, .cgSize, &rect.size), !rect.isEmpty, !rect.isInfinite
    else { return nil }
    return rect
  }

  static func at(_ point: CGPoint) -> Self? {
    guard let top = NSScreen.screens.first?.frame.maxY, !IsSecureEventInputEnabled() else { return nil }
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.12)
    var hit: AXUIElement?
    let x = Float(point.x), y = Float(top - point.y)
    if AXUIElementCopyElementAtPosition(system, x, y, &hit) != .success {
      // With scoped Accessibility the system-wide element may be unavailable.
      let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
      guard number > 0, let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow,
        CGWindowID(number)) as? [[String: Any]],
        let owner = windows.first?[kCGWindowOwnerPID as String] as? NSNumber,
        owner.int32Value != getpid() else { return nil }
      let application = AXUIElementCreateApplication(owner.int32Value)
      AXUIElementSetMessagingTimeout(application, 0.1)
      guard AXUIElementCopyElementAtPosition(application, x, y, &hit) == .success else { return nil }
    }
    guard let hit else { return nil }
    var pid: pid_t = 0
    guard AXUIElementGetPid(hit, &pid) == .success, pid != getpid(),
          let app = NSRunningApplication(processIdentifier: pid) else { return nil }
    // Electron and web chat clients can temporarily cover the input with
    // an upload surface during file drags. Also check the focused editor,
    // but only when its actual frame contains the pointer.
    let application = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(application, 0.12)
    var candidate: AXUIElement? = hit
    for index in 0...7 {
      if index == 7 {
        guard let focused = attribute(application, kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        candidate = (focused as! AXUIElement)
      }
      guard let node = candidate else { continue }
      let role = attribute(node, kAXRoleAttribute) as? String
      let subrole = attribute(node, kAXSubroleAttribute) as? String
      if role == "AXWindow" { candidate = nil; continue }
      if role == "AXButton" || subrole == "AXSecureTextField"
          || subrole == "AXSearchField" { return nil }
      if isEditor(role: role, subrole: subrole, editable: attribute(node, "AXEditable") as? Bool == true) {
        guard ClipboardSelection.chatApp(bundle: app.bundleIdentifier, name: app.localizedName) || webChat(node),
              let bounds = bounds(node) else { return nil }
        let frame = screenRect(bounds, desktopTop: top)
        guard frame.contains(point) else { return nil }
        return Self(app: app, element: node, frame: frame)
      }
      candidate = parent(node)
    }
    return nil
  }

  func focus() -> Bool {
    guard !app.isTerminated, !IsSecureEventInputEnabled() else { return false }
    if Self.attribute(element, kAXFocusedAttribute) as? Bool == true { return true }
    return AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
  }
}

@MainActor final class ChatDrop: NSView {
  private weak var store: Store?
  private let clips: [Clip]
  private weak var source: NSView?
  private var panel: NSPanel?
  private var editor: ChatEditor?
  private var lastCheck = -Double.infinity
  private var timer: Timer?
  private var accepted = false

  init(store: Store, clips: [Clip], source: NSView) {
    self.store = store
    self.clips = clips
    self.source = source
    super.init(frame: .zero)
    registerForDraggedTypes([.init(ClipboardReference.type.identifier), .string, .fileURL])
    wantsLayer = true
    layer?.cornerRadius = 8
    layer?.borderWidth = 2
    layer?.borderColor = NSColor.controlAccentColor.cgColor
    layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
  }
  required init?(coder: NSCoder) { nil }

  func moved(to point: NSPoint) {
    guard !accepted else { return }
    if let panel, panel.frame.contains(point) { return }
    if panel != nil { hide() }
    let now = ProcessInfo.processInfo.systemUptime
    let delay = 0.032 - (now - lastCheck)
    if delay > 0 {
      if timer == nil {
        let check = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
          MainActor.assumeIsolated {
            self?.timer = nil
            if NSEvent.pressedMouseButtons & 1 != 0 { self?.moved(to: NSEvent.mouseLocation) }
          }
        }
        timer = check
        RunLoop.main.add(check, forMode: .common)
      }
      return
    }
    lastCheck = now
    guard let target = ChatEditor.at(point),
          PastePermissions.current.method(scopedAccess: PastePermissions.supportsScopedAccess) != nil
    else { return }
    show(target)
  }

  func show(_ target: ChatEditor) {
    editor = target
    let panel = NSPanel(contentRect: target.frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.contentView = self
    self.panel = panel
    panel.orderFrontRegardless()
  }

  func hide() {
    timer?.invalidate()
    timer = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    editor = nil
  }

  func accepts(_ sender: NSView?) -> Bool {
    guard let source, source === sender, !accepted, editor != nil else { return false }
    return true
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard accepts(sender.draggingSource as? NSView) else { return [] }
    return .copy
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard draggingEntered(sender) == .copy, let editor, let store,
          let panel, panel.frame.contains(panel.convertPoint(toScreen: sender.draggingLocation))
    else { return false }
    accepted = true
    let revision = store.clipboardRevision
    let group = clips
    DispatchQueue.main.async { [weak store] in
      guard let store, store.clipboardRevision == revision, !editor.app.isTerminated else { return }
      store.pasteDrop(group, into: editor)
    }
    return true
  }
}
