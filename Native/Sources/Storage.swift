import CryptoKit
import Foundation

// Public history uses separate content-addressed files. Vault images remain inside the sealed payload.
struct Storage {
  let directory: URL
  var file: URL { directory.appendingPathComponent("history.plist") }
  var images: URL { directory.appendingPathComponent("images") }
  func load() throws -> Library {
    guard FileManager.default.fileExists(atPath: file.path) else { return Library() }
    var data = try PropertyListDecoder().decode(Library.self, from: Data(contentsOf: file))
    for i in data.clips.indices {
      if let name = data.clips[i].imageKey,
        name.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil
      {
        data.clips[i].image = try? Data(
          contentsOf: images.appendingPathComponent(name), options: .mappedIfSafe)
      }
    }
    return data
  }
  static func imageName(for image: Data) -> String {
    SHA256.hash(data: image).map { String(format: "%02x", $0) }.joined()
  }

  func save(_ library: inout Library) throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try fm.createDirectory(
      at: images, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    var stored = library
    for index in stored.clips.indices {
      guard let image = stored.clips[index].image else { continue }
      let key =
        stored.clips[index].imageKey
        ?? Self.imageName(for: image)
      let path = images.appendingPathComponent(key)
      if !fm.fileExists(atPath: path.path) { try image.write(to: path, options: .atomic) }
      stored.clips[index].image = nil
      stored.clips[index].imageKey = key
      library.clips[index].imageKey = key
    }
    try PropertyListEncoder().encode(stored).write(to: file, options: .atomic)
    let keys = Set(stored.clips.compactMap(\.imageKey))
    for name in (try? fm.contentsOfDirectory(atPath: images.path)) ?? []
    where !keys.contains(name)
      && name.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil
    {
      try? fm.removeItem(at: images.appendingPathComponent(name))
    }
  }
}
