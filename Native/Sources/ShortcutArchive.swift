import Carbon
import SwiftUI

extension ShortcutAction {
  var archiveKey: String {
    switch self {
    case .panel: return "openPanelShortcut"
    case .search: return "focusSearchShortcut"
    case .pin: return "togglePinShortcut"
    case .delete: return "deleteItemShortcut"
    case .notch: return "touchNotchShortcut"
    }
  }
}

enum ShortcutArchive {
  // Carbon virtual key code, USB HID usage, logical key ID and physical label.
  private struct Key {
    let code: Int
    let usage: Int
    let logical: Int?
    let label: String
    init(_ code: Int, _ usage: Int, _ logical: Int?, _ label: String) {
      self.code = code
      self.usage = usage
      self.logical = logical
      self.label = label
    }
  }
  private static let keys: [Key] = [
    Key(0, 0x0007_0004, 0x000_0000_0061, "A"),
    Key(1, 0x0007_0016, 0x000_0000_0073, "S"),
    Key(2, 0x0007_0007, 0x000_0000_0064, "D"),
    Key(3, 0x0007_0009, 0x000_0000_0066, "F"),
    Key(4, 0x0007_000b, 0x000_0000_0068, "H"),
    Key(5, 0x0007_000a, 0x000_0000_0067, "G"),
    Key(6, 0x0007_001d, 0x000_0000_007a, "Z"),
    Key(7, 0x0007_001b, 0x000_0000_0078, "X"),
    Key(8, 0x0007_0006, 0x000_0000_0063, "C"),
    Key(9, 0x0007_0019, 0x000_0000_0076, "V"),
    Key(10, 0x0007_0064, 0x002_0000_0020, "IntlBackslash"),
    Key(11, 0x0007_0005, 0x000_0000_0062, "B"),
    Key(12, 0x0007_0014, 0x000_0000_0071, "Q"),
    Key(13, 0x0007_001a, 0x000_0000_0077, "W"),
    Key(14, 0x0007_0008, 0x000_0000_0065, "E"),
    Key(15, 0x0007_0015, 0x000_0000_0072, "R"),
    Key(16, 0x0007_001c, 0x000_0000_0079, "Y"),
    Key(17, 0x0007_0017, 0x000_0000_0074, "T"),
    Key(18, 0x0007_001e, 0x000_0000_0031, "1"),
    Key(19, 0x0007_001f, 0x000_0000_0032, "2"),
    Key(20, 0x0007_0020, 0x000_0000_0033, "3"),
    Key(21, 0x0007_0021, 0x000_0000_0034, "4"),
    Key(22, 0x0007_0023, 0x000_0000_0036, "6"),
    Key(23, 0x0007_0022, 0x000_0000_0035, "5"),
    Key(24, 0x0007_002e, 0x000_0000_003d, "="),
    Key(25, 0x0007_0026, 0x000_0000_0039, "9"),
    Key(26, 0x0007_0024, 0x000_0000_0037, "7"),
    Key(27, 0x0007_002d, 0x000_0000_002d, "-"),
    Key(28, 0x0007_0025, 0x000_0000_0038, "8"),
    Key(29, 0x0007_0027, 0x000_0000_0030, "0"),
    Key(30, 0x0007_0030, 0x000_0000_005d, "]"),
    Key(31, 0x0007_0012, 0x000_0000_006f, "O"),
    Key(32, 0x0007_0018, 0x000_0000_0075, "U"),
    Key(33, 0x0007_002f, 0x000_0000_005b, "["),
    Key(34, 0x0007_000c, 0x000_0000_0069, "I"),
    Key(35, 0x0007_0013, 0x000_0000_0070, "P"),
    Key(36, 0x0007_0028, 0x001_0000_000d, "↩"),
    Key(37, 0x0007_000f, 0x000_0000_006c, "L"),
    Key(38, 0x0007_000d, 0x000_0000_006a, "J"),
    Key(39, 0x0007_0034, 0x000_0000_0022, "'"),
    Key(40, 0x0007_000e, 0x000_0000_006b, "K"),
    Key(41, 0x0007_0033, 0x000_0000_003b, ";"),
    Key(42, 0x0007_0031, 0x000_0000_005c, "\\"),
    Key(43, 0x0007_0036, 0x000_0000_002c, ","),
    Key(44, 0x0007_0038, 0x000_0000_002f, "/"),
    Key(45, 0x0007_0011, 0x000_0000_006e, "N"),
    Key(46, 0x0007_0010, 0x000_0000_006d, "M"),
    Key(47, 0x0007_0037, 0x000_0000_002e, "."),
    Key(48, 0x0007_002b, 0x001_0000_0009, "⇥"),
    Key(49, 0x0007_002c, 0x000_0000_0020, "Space"),
    Key(50, 0x0007_0035, 0x000_0000_0060, "‘"),
    Key(51, 0x0007_002a, 0x001_0000_0008, "⌫"),
    Key(64, 0x0007_006c, 0x001_0000_0811, "F17"),
    Key(65, 0x0007_0063, 0x002_0000_022e, "NumpadDecimal"),
    Key(67, 0x0007_0055, 0x002_0000_022a, "NumpadMultiply"),
    Key(69, 0x0007_0057, 0x002_0000_022b, "NumpadAdd"),
    Key(71, 0x0007_0053, 0x001_0000_010a, "NumLock"),
    Key(72, 0x0007_0080, 0x001_0000_0a10, "AudioVolumeUp"),
    Key(73, 0x0007_0081, 0x001_0000_0a0f, "AudioVolumeDown"),
    Key(74, 0x0007_007f, 0x001_0000_0a11, "AudioVolumeMute"),
    Key(75, 0x0007_0054, 0x002_0000_022f, "NumpadDivide"),
    Key(76, 0x0007_0058, 0x002_0000_020d, "NumpadEnter"),
    Key(78, 0x0007_0056, 0x002_0000_022d, "NumpadSubtract"),
    Key(79, 0x0007_006d, 0x001_0000_0812, "F18"),
    Key(80, 0x0007_006e, 0x001_0000_0813, "F19"),
    Key(81, 0x0007_0067, 0x002_0000_023d, "NumpadEqual"),
    Key(82, 0x0007_0062, 0x002_0000_0230, "Numpad0"),
    Key(83, 0x0007_0059, 0x002_0000_0231, "Numpad1"),
    Key(84, 0x0007_005a, 0x002_0000_0232, "Numpad2"),
    Key(85, 0x0007_005b, 0x002_0000_0233, "Numpad3"),
    Key(86, 0x0007_005c, 0x002_0000_0234, "Numpad4"),
    Key(87, 0x0007_005d, 0x002_0000_0235, "Numpad5"),
    Key(88, 0x0007_005e, 0x002_0000_0236, "Numpad6"),
    Key(89, 0x0007_005f, 0x002_0000_0237, "Numpad7"),
    Key(90, 0x0007_006f, 0x001_0000_0814, "F20"),
    Key(91, 0x0007_0060, 0x002_0000_0238, "Numpad8"),
    Key(92, 0x0007_0061, 0x002_0000_0239, "Numpad9"),
    Key(93, 0x0007_0089, 0x002_0000_0022, "IntlYen"),
    Key(94, 0x0007_0087, 0x002_0000_0021, "IntlRo"),
    Key(95, 0x0007_0085, 0x002_0000_022c, "NumpadComma"),
    Key(96, 0x0007_003e, 0x001_0000_0805, "F5"),
    Key(97, 0x0007_003f, 0x001_0000_0806, "F6"),
    Key(98, 0x0007_0040, 0x001_0000_0807, "F7"),
    Key(99, 0x0007_003c, 0x001_0000_0803, "F3"),
    Key(100, 0x0007_0041, 0x001_0000_0808, "F8"),
    Key(101, 0x0007_0042, 0x001_0000_0809, "F9"),
    Key(102, 0x0007_0091, 0x002_0000_0011, "Lang2"),
    Key(103, 0x0007_0044, 0x001_0000_080b, "F11"),
    Key(104, 0x0007_0090, 0x002_0000_0010, "Lang1"),
    Key(105, 0x0007_0068, 0x001_0000_080d, "F13"),
    Key(106, 0x0007_006b, 0x001_0000_0810, "F16"),
    Key(107, 0x0007_0069, 0x001_0000_080e, "F14"),
    Key(109, 0x0007_0043, 0x001_0000_080a, "F10"),
    Key(110, 0x0007_0065, 0x001_0000_0505, "ContextMenu"),
    Key(111, 0x0007_0045, 0x001_0000_080c, "F12"),
    Key(113, 0x0007_006a, 0x001_0000_080f, "F15"),
    Key(114, 0x0007_0049, 0x001_0000_0407, "Insert"),
    Key(115, 0x0007_004a, 0x001_0000_0306, "Home"),
    Key(116, 0x0007_004b, 0x001_0000_0308, "PageUp"),
    Key(117, 0x0007_004c, 0x001_0000_007f, "⌦"),
    Key(118, 0x0007_003d, 0x001_0000_0804, "F4"),
    Key(119, 0x0007_004d, 0x001_0000_0305, "End"),
    Key(120, 0x0007_003b, 0x001_0000_0802, "F2"),
    Key(121, 0x0007_004e, 0x001_0000_0307, "PageDown"),
    Key(122, 0x0007_003a, 0x001_0000_0801, "F1"),
    Key(123, 0x0007_0050, 0x001_0000_0302, "←"),
    Key(124, 0x0007_004f, 0x001_0000_0303, "→"),
    Key(125, 0x0007_0051, 0x001_0000_0301, "↓"),
    Key(126, 0x0007_0052, 0x001_0000_0304, "↑"),
  ]
  private static let modifiers: [(String, String, NSEvent.ModifierFlags, Int)] = [
    ("control", "⌃", .control, controlKey), ("alt", "⌥", .option, optionKey),
    ("shift", "⇧", .shift, shiftKey), ("meta", "⌘", .command, cmdKey),
  ]
  private struct Record: Codable {
    struct KeyRef: Codable {
      let usageCode: Int?
      let keyId: Int?
    }
    let key: KeyRef
    let modifiers: [String]?
    let scope: String?
    let identifier: String?
  }
  static func recordedShortcut(_ event: NSEvent) -> Shortcut? {
    guard let key = keys.first(where: { $0.code == event.keyCode }) else { return nil }
    return Shortcut(key: key.code, modifiers: event.modifierFlags, label: key.label)
  }

  static func encode(_ value: Shortcut, for action: ShortcutAction) -> String? {
    guard let key = keys.first(where: { $0.code == value.code }) else { return nil }
    let names = modifiers.filter { Int(value.flags) & $0.3 != 0 }.map { $0.0 }
    let record = Record(
      key: .init(usageCode: key.usage, keyId: nil), modifiers: names,
      scope: action.global ? "system" : "inapp", identifier: UUID().uuidString)
    guard let data = try? JSONEncoder().encode(record) else { return nil }
    return String(decoding: data, as: UTF8.self)
  }
  static func decode(_ raw: String, for action: ShortcutAction) -> Shortcut? {
    guard !raw.isEmpty, raw.utf8.count <= 2048 else { return nil }
    var flags = NSEvent.ModifierFlags()
    let key: Key?
    if let record = try? JSONDecoder().decode(Record.self, from: Data(raw.utf8)) {
      for name in record.modifiers ?? [] {
        guard let entry = modifiers.first(where: { $0.0 == name }) else { return nil }
        flags.insert(entry.2)
      }
      if let usage = record.key.usageCode {
        key = keys.first { $0.usage == usage }
      } else if let id = record.key.keyId {
        key = keys.first { $0.logical == id }
      } else {
        return nil
      }
    } else {
      var label = raw[...]
      while let entry = modifiers.first(where: { label.hasPrefix($0.1) }) {
        flags.insert(entry.2)
        label = label.dropFirst()
      }
      key = keys.first { $0.label.lowercased() == label.lowercased() }
    }
    guard let key, !action.global || !flags.isEmpty else { return nil }
    return Shortcut(key: key.code, modifiers: flags, label: key.label)
  }
  static func capture(_ binding: (ShortcutAction) -> Shortcut) -> Packet {
    var result: Packet = ["shortcut": binding(.panel).title]
    for action in ShortcutAction.allCases {
      let value = binding(action)
      if action == .notch {
        result[action.archiveKey] = value.title
        result["nativeNotchHotkey"] = encode(value, for: action)
      } else {
        result[action.archiveKey] = encode(value, for: action)
      }
    }
    return result
  }
  static func merged(_ packet: Packet, current: (ShortcutAction) -> Shortcut) -> [ShortcutAction:
    Shortcut]?
  {
    var result = [ShortcutAction: Shortcut]()
    for action in ShortcutAction.allCases {
      var raw = packet[action.archiveKey] as? String
      if action == .panel && raw == nil { raw = packet["shortcut"] as? String }
      if action == .notch, let native = packet["nativeNotchHotkey"] as? String { raw = native }
      let value: Shortcut
      if let raw, !raw.isEmpty {
        guard let parsed = decode(raw, for: action) else { return nil }
        value = parsed
      } else {
        value = current(action)
      }
      guard !result.values.contains(where: { $0.flags == value.flags && $0.code == value.code })
      else { return nil }
      result[action] = value
    }
    return result
  }
}
