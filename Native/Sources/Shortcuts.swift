import Carbon
import SwiftUI

enum ShortcutAction: String, CaseIterable, Codable {
  case panel = "Quick Paste"
  case notch = "Touch Notch"
  case search = "Search"
  case pin = "Pin or unpin"
  case delete = "Delete item"
  var initial: Shortcut {
    switch self {
    case .panel: return Shortcut(key: kVK_ANSI_V, modifiers: .control, label: "V")
    case .notch: return Shortcut(key: kVK_Space, modifiers: .option, label: "Space")
    case .search: return Shortcut(key: kVK_ANSI_F, modifiers: .command, label: "F")
    case .pin: return Shortcut(key: kVK_ANSI_P, modifiers: .command, label: "P")
    case .delete: return Shortcut(key: kVK_ForwardDelete, modifiers: [], label: "⌦")
    }
  }
  var global: Bool { self == .panel || self == .notch }
}
struct Shortcut: Codable {
  let code: UInt32
  let flags: UInt32
  let title: String
  static func carbon(_ m: NSEvent.ModifierFlags) -> UInt32 {
    var mask = 0
    if m.contains(.command) { mask |= cmdKey }
    if m.contains(.option) { mask |= optionKey }
    if m.contains(.control) { mask |= controlKey }
    if m.contains(.shift) { mask |= shiftKey }
    return UInt32(mask)
  }
  init(key: Int, modifiers: NSEvent.ModifierFlags, label: String) {
    code = UInt32(key)
    flags = Self.carbon(modifiers)
    var prefix = ""
    if modifiers.contains(.control) { prefix += "⌃" }
    if modifiers.contains(.option) { prefix += "⌥" }
    if modifiers.contains(.shift) { prefix += "⇧" }
    if modifiers.contains(.command) { prefix += "⌘" }
    title = prefix + label
  }
  func matches(_ event: NSEvent) -> Bool {
    event.keyCode == code && Self.carbon(event.modifierFlags) == flags
  }
}
@MainActor final class Shortcuts: ObservableObject {
  @Published private(set) var recording: ShortcutAction?
  @Published var error = ""
  @Published private var saved: [ShortcutAction: Shortcut] =
    UserDefaults.standard.data(forKey: "bindings").flatMap {
      try? JSONDecoder().decode([ShortcutAction: Shortcut].self, from: $0)
    } ?? [:]
  weak var store: Store?
  private var hotKeys = [ShortcutAction: EventHotKeyRef]()
  private var monitor: Any?
  private var handler: EventHandlerRef?
  weak var mainWindow: NSWindow?
  private(set) weak var recordingWindow: NSWindow?
  var notchEnabled = false
  private var activeGlobals: [ShortcutAction] { notchEnabled ? [.panel, .notch] : [.panel] }

  func binding(_ action: ShortcutAction) -> Shortcut { saved[action] ?? action.initial }
  func install(_ store: Store) {
    self.store = store
    var event = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let context, let event else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x434C_4950
        else { return OSStatus(eventNotHandledErr) }
        let action: ShortcutAction = id.id == 1 ? .panel : .notch
        let manager = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { manager.perform(action) }
        return noErr
      }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    _ = register(.panel, binding(.panel))
    setNotch(Notch.isEnabled())
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self else { return event }
      if let action = self.recording {
        guard NSApp.keyWindow === self.recordingWindow else { return event }
        guard !event.isARepeat else { return nil }
        if event.keyCode == kVK_Escape {
          self.cancelRecording()
          return nil
        }
        guard let value = ShortcutArchive.recordedShortcut(event) else {
          self.error = "Unsupported shortcut."
          return nil
        }
        if action.global && value.flags == 0 {
          self.error = "Global shortcuts need a modifier."
          return nil
        }
        self.assign(action, value)
        return nil
      }
      guard let window = self.mainWindow, window.isKeyWindow, window.attachedSheet == nil else {
        return event
      }
      for action in ShortcutAction.allCases
      where !action.global && self.binding(action).matches(event) {
        if window.firstResponder is NSTextView
          && (action != .search
            || event.modifierFlags.intersection([.control, .option, .command]).isEmpty)
        {
          return event
        }
        if !event.isARepeat { self.perform(action) }
        return nil
      }
      return event
    }
  }
  func beginRecording(_ action: ShortcutAction) {
    guard let window = NSApp.keyWindow else { return }
    recordingWindow = window
    recording = action
    error = ""
    // Carbon consumes registered combinations before the local key monitor sees them.
    for shortcut in activeGlobals { unregister(shortcut) }
  }

  func cancelRecording() {
    guard recording != nil else { return }
    recording = nil
    recordingWindow = nil
    for action in activeGlobals where hotKeys[action] == nil {
      _ = register(action, binding(action))
    }
  }

  func setNotch(_ on: Bool) {
    notchEnabled = on
    if !on {
      unregister(.notch)
    } else if recording == nil && hotKeys[.notch] == nil {
      _ = register(.notch, binding(.notch))
    }
  }

  private func unregister(_ action: ShortcutAction) {
    if let ref = hotKeys.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
  }

  private func register(_ action: ShortcutAction, _ value: Shortcut) -> Bool {
    unregister(action)
    var reference: EventHotKeyRef?
    let status = RegisterEventHotKey(
      value.code, value.flags, EventHotKeyID(signature: 0x434C_4950, id: action == .panel ? 1 : 2),
      GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
    guard status == noErr, let reference else {
      error = value.title + " is already in use."
      return false
    }
    hotKeys[action] = reference
    return true
  }
  func assign(_ action: ShortcutAction, _ value: Shortcut) {
    error = ""
    if ShortcutAction.allCases.contains(where: {
      $0 != action && binding($0).code == value.code && binding($0).flags == value.flags
    }) {
      error = "Shortcut already assigned."
      return
    }
    if action == .panel || (action == .notch && notchEnabled) {
      let wasRegistered = hotKeys[action] != nil
      guard register(action, value) else {
        if wasRegistered { _ = register(action, binding(action)) }
        return
      }
    }
    saved[action] = value
    UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "bindings")
    cancelRecording()
  }
  @discardableResult func restore(_ packet: Packet) -> Bool {
    cancelRecording()
    error = ""
    guard let values = ShortcutArchive.merged(packet, current: binding) else {
      error = AppLanguage.text("shortcut_restore_failed")
      return false
    }
    let active = activeGlobals
    if handler != nil
      && active.contains(where: {
        binding($0).code != values[$0]?.code || binding($0).flags != values[$0]?.flags
      })
    {
      for action in active { unregister(action) }
      for action in active {
        guard let value = values[action], register(action, value) else {
          for action in active { unregister(action) }
          for old in active { _ = register(old, binding(old)) }
          return false
        }
      }
    }
    saved = values
    UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "bindings")
    return true
  }
  func perform(_ action: ShortcutAction) {
    guard recording == nil, let store else { return }
    switch action {
    case .panel: store.quick()
    case .notch: Notch.shared.expand(!Notch.shared.expanded)
    case .search: store.focusSearch.toggle()
    case .pin, .delete:
      guard let item = store.visible.first(where: { $0.id == store.selected }) else { return }
      if action == .pin {
        store.modify(item) { $0.pinned.toggle() }
      } else {
        store.deletion = item
      }
    }
  }
}
struct ShortcutSettings: View {
  @ObservedObject var keys: Shortcuts
  var body: some View {
    Form {
      ForEach(ShortcutAction.allCases, id: \.self) { action in
        HStack {
          Text(LocalizedStringKey(action.rawValue))
          Spacer()
          Button {
            keys.beginRecording(action)
          } label: {
            if keys.recording == action {
              Text("record_shortcut_prompt")
            } else {
              Text(verbatim: keys.binding(action).title)
            }
          }
          Button("Reset") {
            keys.cancelRecording()
            keys.assign(action, action.initial)
          }
        }
      }
      Button("restore_defaults") { keys.restore(ShortcutArchive.capture { $0.initial }) }
      if !keys.error.isEmpty { Text(keys.error).foregroundStyle(.red) }
      Text("Press Escape to cancel recording.").font(.caption)
    }.formStyle(.grouped)
      .onDisappear { keys.cancelRecording() }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
        if $0.object as? NSWindow === keys.recordingWindow { keys.cancelRecording() }
      }
  }
}
struct MainWindowReader: NSViewRepresentable {
  let store: Store
  var translucent = false

  func makeCoordinator() -> MainWindowCloseBehavior { MainWindowCloseBehavior() }

  func makeNSView(context: Context) -> NSView { NSView() }

  func updateNSView(_ view: NSView, context: Context) {
    let behavior = context.coordinator
    DispatchQueue.main.async { [weak view] in
      guard let window = view?.window else { return }
      let color: NSColor = translucent ? .clear : .windowBackgroundColor
      if window.backgroundColor != color { window.backgroundColor = color }
      if window.isOpaque == translucent { window.isOpaque = !translucent }
      store.keys.mainWindow = window
      behavior.install(on: window)
    }
  }

  static func dismantleNSView(_ view: NSView, coordinator: MainWindowCloseBehavior) {
    coordinator.uninstall()
  }
}
