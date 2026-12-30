import CryptoKit
import Foundation
import zlib

enum BackupError: LocalizedError {
  case invalid, password, size
  var errorDescription: String? {
    switch self {
    case .invalid: return "This ClipFlow archive is incomplete or invalid."
    case .password: return "Wrong password or damaged backup."
    case .size: return "The archive exceeds the ZIP size limit."
    }
  }
}
extension Data {
  fileprivate mutating func little<T: FixedWidthInteger>(_ value: T) {
    append(Swift.withUnsafeBytes(of: value.littleEndian) { Data($0) })
  }
  fileprivate func hex() -> String { map { String(format: "%02x", $0) }.joined() }
  fileprivate func crc() -> UInt32 {
    withUnsafeBytes { UInt32(crc32_z(0, $0.bindMemory(to: Bytef.self).baseAddress, count)) }
  }
}
enum StoredZIP {
  // Flutter emits uncompressed ZIP entries. Read only the known records in memory.
  static func write(_ entries: [(String, Data)]) throws -> Data {
    var body = Data()
    var directory = Data()
    for (name, bytes) in entries {
      guard let offset = UInt32(exactly: body.count), let size = UInt32(exactly: bytes.count),
        let length = UInt16(exactly: name.utf8.count)
      else { throw BackupError.size }
      var common = Data()
      for x: UInt16 in [20, 0, 0, 0, 33] { common.little(x) }
      common.little(bytes.crc())
      common.little(size)
      common.little(size)
      common.little(length)
      common.little(UInt16(0))
      body.little(UInt32(0x0403_4b50))
      body += common
      body += Data(name.utf8)
      body += bytes
      directory.little(UInt32(0x0201_4b50))
      directory.little(UInt16(20))
      directory += common
      directory += Data(repeating: 0, count: 10)
      directory.little(offset)
      directory += Data(name.utf8)
    }
    guard let start = UInt32(exactly: body.count), let count = UInt16(exactly: entries.count),
      let span = UInt32(exactly: directory.count)
    else { throw BackupError.size }
    body += directory
    body.little(UInt32(0x0605_4b50))
    body.little(UInt32(0))
    body.little(count)
    body.little(count)
    body.little(span)
    body.little(start)
    body.little(UInt16(0))
    return body
  }
  static func read(_ data: Data) throws -> [String: Data] {
    var offset = 0
    var output = [String: Data]()
    func field(_ i: Int, _ n: Int) -> Int {
      data[(offset + i)..<(offset + i + n)].reversed().reduce(0) { $0 * 256 + Int($1) }
    }
    while offset + 30 <= data.count && field(0, 4) == 0x0403_4b50 {
      let size = field(18, 4)
      let length = field(26, 2)
      let extra = field(28, 2)
      let start = offset + 30 + length + extra
      guard field(6, 2) == 0, field(8, 2) == 0, field(22, 4) == size, start + size <= data.count
      else { throw BackupError.invalid }
      let name = String(decoding: data[(offset + 30)..<(offset + 30 + length)], as: UTF8.self)
      guard ["manifest.json", "settings.enc", "history.enc"].contains(name), output[name] == nil,
        name == "history.enc" || size < 4 * 1024 * 1024
      else { throw BackupError.invalid }
      let bytes = data.subdata(in: start..<(start + size))
      guard bytes.crc() == field(14, 4) else { throw BackupError.invalid }
      output[name] = bytes
      offset = start + size
    }
    return output
  }
}
struct ClipArchive {
  let settings: Packet
  let library: Library?
  private static func stream(_ data: Data, key: SymmetricKey, iv: Data) -> Data {
    let base = key.withUnsafeBytes { Data($0) } + iv
    var output = Data(capacity: data.count)
    for i in stride(from: 0, to: data.count, by: 32) {
      let counter = withUnsafeBytes(of: UInt32(i / 32).bigEndian) { Data($0) }
      let block = SHA256.hash(data: base + counter)
      output.append(contentsOf: zip(data[i...], block).map { $0 ^ $1 })
    }
    return output
  }
  private static func authKey(_ key: SymmetricKey) -> SymmetricKey {
    SymmetricKey(data: SHA256.hash(data: key.withUnsafeBytes { Data($0) } + Data("HMAC".utf8)))
  }
  func encode(password: String) throws -> Data {
    guard !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw BackupError.password
    }
    let salt = try LANWire.bytes(16)
    let iv = try LANWire.bytes(16)
    let key = try VaultCipher.derive(password, salt: salt, rounds: 10000)
    let encrypted = Self.stream(
      try JSONSerialization.data(withJSONObject: settings), key: key, iv: iv)
    let mac = HMAC<SHA256>.authenticationCode(for: salt + iv + encrypted, using: Self.authKey(key))
    var manifest: Packet = [
      "format": library == nil ? "clipflow_config_v1" : "clipflow_archive_v2",
      "archive_schema": library == nil ? 1 : 2, "app": "ClipFlow", "version": Release.current,
      "created_at": Date().ISO8601Format(), "salt": salt.hex(), "iv": iv.hex(),
      "hmac": Data(mac).hex(),
    ]
    var entries = [("settings.enc", encrypted)]
    if let library {
      let salt = try LANWire.bytes(16)
      let key = try VaultCipher.derive(password, salt: salt, rounds: 210000)
      let box = try AES.GCM.seal(Self.history(library), using: key)
      manifest["history_format"] = "clipflow_history_v1"
      manifest["history_encryption"] = "aes-256-gcm"
      manifest["history_kdf"] = "pbkdf2-hmac-sha256"
      manifest["history_kdf_iterations"] = 210000
      manifest["history_salt"] = salt.hex()
      manifest["history_nonce"] = Data(box.nonce).hex()
      manifest["history_mac"] = box.tag.hex()
      entries.append(("history.enc", box.ciphertext))
    }
    entries.insert(("manifest.json", try JSONSerialization.data(withJSONObject: manifest)), at: 0)
    return try StoredZIP.write(entries)
  }
  static func decode(_ input: Data, password: String) throws -> Self {
    let entries = try StoredZIP.read(input)
    guard let raw = entries["manifest.json"], let encrypted = entries["settings.enc"],
      let manifest = try JSONSerialization.jsonObject(with: raw) as? Packet,
      let format = manifest["format"] as? String,
      ["clipflow_config_v1", "clipflow_archive_v2"].contains(format)
    else { throw BackupError.invalid }
    func bytes(_ name: String, _ count: Int) throws -> Data {
      guard let string = manifest[name] as? String, string.utf8.count == count * 2 else {
        throw BackupError.invalid
      }
      let chars = Array(string.utf8)
      var result = Data()
      for i in stride(from: 0, to: chars.count, by: 2) {
        guard let value = UInt8(String(decoding: chars[i...i + 1], as: UTF8.self), radix: 16) else {
          throw BackupError.invalid
        }
        result.append(value)
      }
      return result
    }
    let salt = try bytes("salt", 16)
    let iv = try bytes("iv", 16)
    let key = try VaultCipher.derive(password, salt: salt, rounds: 10000)
    guard
      try HMAC<SHA256>.isValidAuthenticationCode(
        bytes("hmac", 32), authenticating: salt + iv + encrypted, using: authKey(key))
    else { throw BackupError.password }
    guard
      let settings = try JSONSerialization.jsonObject(with: stream(encrypted, key: key, iv: iv))
        as? Packet
    else { throw BackupError.invalid }
    if format == "clipflow_config_v1" { return Self(settings: settings, library: nil) }
    guard let body = entries["history.enc"],
      manifest["history_format"] as? String == "clipflow_history_v1",
      manifest["history_kdf_iterations"] as? Int == 210000
    else { throw BackupError.invalid }
    let historyKey = try VaultCipher.derive(
      password, salt: bytes("history_salt", 16), rounds: 210000)
    let box = try AES.GCM.SealedBox(
      nonce: AES.GCM.Nonce(data: bytes("history_nonce", 12)), ciphertext: body,
      tag: bytes("history_mac", 16))
    let data = try AES.GCM.open(box, using: historyKey)
    return try Self(settings: settings, library: parse(data))
  }
  static func history(_ library: Library) throws -> Data {
    let stamp = LANWire.now
    let folders: [Packet] = library.orderedFolders.map { name in
      [
        "id": library.folderID(name), "name": name, "icon": library.folderIcon(name),
        "created_at": stamp, "updated_at": stamp, "sort_order": library.folderSortOrder(name),
      ]
    }
    let ids = Dictionary(
      uniqueKeysWithValues: folders.compactMap { row -> (String, String)? in
        guard let name = row["name"] as? String, let id = row["id"] as? String else { return nil }
        return (name, id)
      })
    var items = [Packet]()
    var links = [Packet]()
    for clip in library.clips.reversed() {
      let date = Int64(clip.date.timeIntervalSince1970 * 1000)
      var row: Packet = [
        "id": clip.id, "content": clip.content, "normalized_content": clip.normalized,
        "content_type": clip.kind, "created_at": date, "updated_at": date, "last_copied_at": date,
        "source_app_name": clip.source, "note": clip.note, "copy_count": clip.count,
        "is_pinned": clip.pinned ? 1 : 0, "is_vault": 0, "is_sensitive": 0,
      ]
      if let json = clip.metadataJSON { row["metadata_json"] = json }
      if let image = clip.image {
        row["image_data"] = image.base64EncodedString()
        row["image_extension"] = image.starts(with: [0x89, 0x50, 0x4e, 0x47]) ? "png" : "jpg"
      }
      items.append(row)
      for name in clip.folders {
        if let id = ids[name] {
          links.append(["clipboard_item_id": clip.id, "collection_id": id, "created_at": date])
        }
      }
    }
    let json: Packet = [
      "format": "clipflow_history_v1", "schema_version": 1, "exported_at": Date().ISO8601Format(),
      "items": items, "collections": folders, "memberships": links,
    ]
    return try JSONSerialization.data(withJSONObject: json)
  }
  static func parse(_ data: Data) throws -> Library {
    guard let json = try JSONSerialization.jsonObject(with: data) as? Packet,
      json["format"] as? String == "clipflow_history_v1", let rows = json["items"] as? [Packet]
    else { throw BackupError.invalid }
    var library = Library()
    var folders = [String: String]()
    var links = [String: Set<String>]()
    var seen = Set<String>()
    for row in json["collections"] as? [Packet] ?? [] {
      if let name = row["name"] as? String, !name.isEmpty, let id = row["id"] as? String,
        !id.isEmpty, id != "vault", folders[id] == nil
      {
        folders[id] = name
        library.includeImportedCollection(
          name, id: id, sortOrder: (row["sort_order"] ?? row["sortOrder"]) as? Int ?? 0,
          icon: row["icon"] as? String ?? "folder")
      }
    }
    for row in json["memberships"] as? [Packet] ?? [] {
      if let clip = row["clipboard_item_id"] as? String, let id = row["collection_id"] as? String,
        let name = folders[id]
      {
        links[clip, default: []].insert(name)
      }
    }
    for row in rows {
      guard let id = row["id"] as? String, !id.isEmpty, (row["is_vault"] as? Int ?? 0) == 0,
        seen.insert(id).inserted
      else { continue }
      let text = row["content"] as? String ?? ""
      let image = (row["image_data"] as? String).flatMap { Data(base64Encoded: $0) }
      guard !text.hasPrefix("clipflow-vault:v1:"), !text.isEmpty || image != nil else { continue }
      let date = Date(timeIntervalSince1970: (row["last_copied_at"] as? Double ?? 0) / 1000)
      let item = Clip(
        id: id, content: text,
        kind: image == nil ? (row["content_type"] as? String ?? Clip.classify(text)) : "image",
        source: row["source_app_name"] as? String ?? "", date: date,
        pinned: row["is_pinned"] as? Int == 1, note: row["note"] as? String ?? "",
        folders: links[id] ?? [], image: image, count: row["copy_count"] as? Int ?? 1,
        metadataJSON: row["metadata_json"] as? String)
      library.clips.append(item)
    }
    library.clips.sort { $0.date > $1.date }
    return library
  }
}
