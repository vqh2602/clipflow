import CryptoKit
import SwiftUI

struct LANQueue {
  enum Job {
    case clip(String, write: Bool, metadata: Bool, manual: Bool)
    case collection(String, id: String, deleted: Bool)
  }
  var jobs = [Job]()
  var sentAt: Date?
  var message: String?
  var item: String?
  var delivered = Set<String>()
  var checkpoint = SyncCheckpoint()
  var inFlightUpdate: SyncCheckpoint.Update?
  var acknowledgedSinceSave = 0
}
struct SyncCheckpoint: Codable {
  enum Update {
    case clip(id: String, revision: String)
    case collection(id: String, name: String?, sortOrder: Int?, icon: String? = nil)
  }

  var clips: [String: String] = [:]
  var collections: [String: String] = [:]
  var collectionIcons: [String: String]?
  var collectionSortOrders: [String: Int]?

  mutating func record(_ update: Update) {
    switch update {
    case .clip(let id, let revision): clips[id] = revision
    case .collection(let id, let name, let sortOrder, let icon):
      if collectionIcons == nil { collectionIcons = [:] }
      collectionIcons?[id] = icon
      collections[id] = name
      if collectionSortOrders == nil { collectionSortOrders = [:] }
      collectionSortOrders?[id] = sortOrder
    }
  }

  static func revision(of clip: Clip, in library: Library) -> String {
    struct Revision: Encodable {
      let content: String
      let kind: String
      let count: Int
      let date: Date
      let pinned: Bool
      let imageKey: String?
      let collections: [String]
    }
    let revision = Revision(
      content: clip.content, kind: clip.kind, count: clip.count, date: clip.date,
      pinned: clip.pinned,
      imageKey: clip.imageKey ?? clip.image.map(Storage.imageName),
      collections: clip.folders.intersection(library.folders).sorted().map {
        library.folderID($0) + ":" + $0
      })
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = (try? encoder.encode(revision)) ?? Data()
    return Data(SHA256.hash(data: data)).base64EncodedString()
  }
}

enum SharedClip {
  static func folderID(_ name: String) -> String {
    "collection-"
      + SHA256.hash(data: Data(name.utf8))
      .map { String(format: "%02x", $0) }.joined()
  }

  static func folder(_ name: String, id: String? = nil, sortOrder: Int = 0, icon: String = "folder") -> Packet {
    let stamp = LANWire.now
    return [
      "id": id ?? folderID(name), "name": name, "icon": icon, "createdAt": stamp,
      "updatedAt": stamp, "sortOrder": sortOrder,
    ]
  }
  static func parse(
    _ packet: Packet, options: SharingOptions, policy: HistoryPolicy, source: String
  ) throws -> Clip {
    let value = packet["text"] as? String ?? ""
    guard value.utf16.count <= policy.maximum else { throw LANError.oversize }
    var item: Clip
    if let encoded = packet["image"] as? String {
      let limit = options.imageMB * 1_048_576
      guard options.images, encoded.utf8.count <= limit * 4 / 3 + 4,
        let image = Data(base64Encoded: encoded), image.count <= limit, NSImage(data: image) != nil
      else { throw LANError.oversize }
      item = Clip(content: "Image", kind: "image", image: image)
    } else {
      guard !value.isEmpty else { throw LANError.malformed }
      item = Clip(content: value, kind: Clip.classify(value))
      // A peer cannot make a local path behave like a file dragged from Finder.
      if item.kind == "file" { item.kind = "text" }
    }
    guard policy.accepts(item) else { throw LANError.untrusted }
    item.source = source
    item.pinned = packet["isPinned"] as? Bool ?? false
    for field in packet["collections"] as? [Packet] ?? [] {
      guard let name = field["name"] as? String, !name.isEmpty, name.utf16.count <= 200 else {
        throw LANError.malformed
      }
      item.folders.insert(name)
    }
    return item
  }
}
extension Library {
  mutating func receiveSharedCollection(_ name: String, key: String, order: Int?, icon: String? = nil) {
    if sharedNames == nil { sharedNames = [:] }
    let previous = sharedNames?.updateValue(name, forKey: key)
    let alreadyExists = folders.contains(name)
    if let previous, previous != name, !hasOtherFolderClaims(previous) {
      changeFolder(previous, to: name, preserveID: false)
    }
    folders.insert(name)
    if let icon, folderIDs?[name] == nil, !alreadyExists || previous == name {
      setFolderIcon(icon, for: name)
    }
    guard let order, folderIDs?[name] == nil,
      !alreadyExists || previous == name || folderSortOrders?[name] == nil
    else { return }
    setFolderSortOrder(order, for: name)
  }
}
extension Sharing {
  func sync(_ link: LANLink) {
    guard let store, let peer = link.peerID, options.automatic, active else { return }
    var queue = pending[link.id] ?? queueForPeer(peer)
    let recent = Array(store.publicLibrary.clips.prefix(5000))
    let valid = Set(recent.map(\.id))
    queue.checkpoint.clips = queue.checkpoint.clips.filter { valid.contains($0.key) }
    let oldIDs = defaults.stringArray(forKey: "delivered." + peer) ?? []
    queue.delivered.formUnion(queue.checkpoint.clips.keys)
    queue.delivered.formUnion(oldIDs)
    queue.delivered.formIntersection(valid)

    let currentIDs = Set(store.library.folders.map(store.library.folderID))
    for (id, name) in queue.checkpoint.collections where !currentIDs.contains(id) {
      queue.jobs.append(.collection(name, id: id, deleted: true))
    }
    for name in store.library.orderedFolders {
      let id = store.library.folderID(name)
      if queue.checkpoint.collections[id] != name
        || (queue.checkpoint.collectionIcons?[id] ?? "folder") != store.library.folderIcon(name)
        || queue.checkpoint.collectionSortOrders?[id] != store.library.folderSortOrder(name)
      {
        queue.jobs.append(.collection(name, id: id, deleted: false))
      }
    }
    for clip in recent.reversed() {
      let previous = queue.checkpoint.clips[clip.id]
      if !options.pinnedOnly || clip.pinned || queue.delivered.contains(clip.id),
        previous != SyncCheckpoint.revision(of: clip, in: store.library)
      {
        queue.jobs.append(
          .clip(
            clip.id, write: false, metadata: queue.delivered.contains(clip.id), manual: false))
      }
    }
    pending[link.id] = queue
    drain(link)
  }
  private func queueForPeer(_ peer: String) -> LANQueue {
    var queue = LANQueue()
    queue.checkpoint = loadCheckpoint(for: peer)
    queue.delivered = Set(queue.checkpoint.clips.keys)
    return queue
  }

  func loadCheckpoint(for peer: String) -> SyncCheckpoint {
    guard let bytes = defaults.data(forKey: "sync.checkpoint." + peer),
      let checkpoint = try? JSONDecoder().decode(SyncCheckpoint.self, from: bytes)
    else { return SyncCheckpoint() }
    return checkpoint
  }

  func saveCheckpoint(_ checkpoint: SyncCheckpoint, for peer: String) {
    guard let bytes = try? JSONEncoder().encode(checkpoint) else { return }
    defaults.set(bytes, forKey: "sync.checkpoint." + peer)
  }

  func broadcast(_ item: Clip, metadata: Bool = false, to target: LANLink? = nil) {
    guard active,
      target != nil || (options.automatic && (!options.pinnedOnly || item.pinned || metadata))
    else { return }
    for link in connected where target == nil || target === link {
      enqueue(
        .clip(item.id, write: !metadata, metadata: metadata, manual: target != nil), link: link)
    }
  }
  func foldersChanged(old: Library, new: Library) {
    guard active, options.automatic else { return }
    let nextIDs = Set(new.folders.map(new.folderID))
    for link in connected {
      for name in old.folders.subtracting(new.folders) {
        let id = old.folderID(name)
        if !nextIDs.contains(id) { enqueue(.collection(name, id: id, deleted: true), link: link) }
      }
      for name in new.orderedFolders
      where
        !old.folders.contains(name) || old.folderIcon(name) != new.folderIcon(name)
          || old.folderSortOrder(name) != new.folderSortOrder(name)
      {
        enqueue(.collection(name, id: new.folderID(name), deleted: false), link: link)
      }
    }
  }
  func enqueue(_ job: LANQueue.Job, link: LANLink) {
    guard let peer = link.peerID else { return }
    pending[link.id, default: queueForPeer(peer)].jobs.insert(job, at: 0)
    drain(link)
  }
  func drain(_ link: LANLink) {
    guard let store, active, link.ready, var queue = pending[link.id], queue.message == nil else {
      return
    }
    while !queue.jobs.isEmpty {
      let job = queue.jobs.removeFirst()
      let mid = UUID().uuidString
      var packet: Packet = ["messageId": mid, "timestamp": LANWire.now]
      switch job {
      case .collection(let name, let id, let deleted):
        guard options.automatic else { continue }
        if deleted {
          guard !store.library.folders.contains(where: { store.library.folderID($0) == id })
          else { continue }
        } else {
          guard store.library.folders.contains(name), store.library.folderID(name) == id
          else { continue }
        }
        let order = store.library.folderSortOrder(name)
        let icon = store.library.folderIcon(name)
        packet.merge(SharedClip.folder(name, id: id, sortOrder: order, icon: icon)) { a, _ in a }
        packet["collectionId"] = packet.removeValue(forKey: "id")
        packet["type"] = "collection"
        packet["deleted"] = deleted
        queue.inFlightUpdate = .collection(
          id: id, name: deleted ? nil : name, sortOrder: deleted ? nil : order, icon: deleted ? nil : icon)
      case .clip(let id, let write, let metadata, let manual):
        guard let clip = store.publicLibrary.clips.first(where: { $0.id == id }),
          manual
            || (options.automatic
              && (!options.pinnedOnly || clip.pinned || (metadata && queue.delivered.contains(id))))
        else { continue }
        packet["type"] = "clipboard"
        packet["isPinned"] = clip.pinned
        packet["writeToSystemClipboard"] = write
        packet["metadataAuthoritative"] = metadata
        packet["collections"] = store.library.orderedFolders.filter { clip.folders.contains($0) }
          .map {
            SharedClip.folder(
              $0, id: store.library.folderID($0), sortOrder: store.library.folderSortOrder($0),
              icon: store.library.folderIcon($0))
          }
        if clip.kind == "image" {
          guard let image = clip.image,
            let png = NSBitmapImageRep(data: image)?.representation(using: .png, properties: [:]),
            png.count <= options.imageMB * 1_048_576
          else {
            error = "Image is missing or exceeds the sharing limit."
            continue
          }
          packet["image"] = png.base64EncodedString()
        } else {
          packet["text"] = clip.content
        }
        queue.item = id
        queue.inFlightUpdate = .clip(
          id: id, revision: SyncCheckpoint.revision(of: clip, in: store.library))
      }
      queue.message = mid
      queue.sentAt = Date()
      pending[link.id] = queue
      link.send(packet)
      return
    }
    pending[link.id] = queue
  }
  func receive(_ packet: Packet, from link: LANLink) throws {
    guard let store, let peer = link.peerID, link.ready, active, let record = trusted[peer],
      !record.blocked
    else { throw LANError.untrusted }
    let stamp = packet["timestamp"] as? Int64 ?? 0
    let mid = packet["messageId"] as? String ?? ""
    switch packet["type"] as? String {
    case "disconnect": disconnect(peer)
    case "ping": link.send(["type": "pong", "id": packet["id"] ?? "", "timestamp": stamp])
    case "pong": if stamp > 0 && stamp <= LANWire.now { latency[peer] = Int(LANWire.now - stamp) }
    case "ack":
      guard var queue = pending[link.id], queue.message == mid else { return }
      if packet["ok"] as? Bool == true {
        lastSync[peer] = Date()
        if let id = queue.item { queue.delivered.insert(id) }
        if let update = queue.inFlightUpdate {
          queue.checkpoint.record(update)
          queue.acknowledgedSinceSave += 1
          if queue.jobs.isEmpty || queue.acknowledgedSinceSave >= 50 {
            saveCheckpoint(queue.checkpoint, for: peer)
            queue.acknowledgedSinceSave = 0
          }
        }
      } else {
        error = record.name + " declined an item."
      }
      queue.message = nil
      queue.item = nil
      queue.inFlightUpdate = nil
      queue.sentAt = nil
      pending[link.id] = queue
      drain(link)
    case "clipboard", "collection":
      guard !mid.isEmpty, mid.utf8.count <= 512, abs(Double(LANWire.now) - Double(stamp)) <= 300000
      else { throw LANError.malformed }
      seen = seen.filter { Date().timeIntervalSince($0.value) < 360 }
      let receipt = peer + ":" + mid
      var accepted = seen[receipt] != nil
      if !accepted {
        if packet["type"] as? String == "collection" {
          if let name = packet["name"] as? String, !name.isEmpty, name.utf16.count <= 200,
            let id = packet["collectionId"] as? String, !id.isEmpty, id.utf16.count <= 200
          {
            accepted = store.update(remote: true) { library in
              let mapped = peer + ":" + id
              if packet["deleted"] as? Bool == true {
                if let local = library.sharedNames?.removeValue(forKey: mapped),
                  !library.hasOtherFolderClaims(local)
                {
                  library.changeFolder(local, to: nil)
                }
              } else {
                library.receiveSharedCollection(
                  name, key: mapped, order: packet["sortOrder"] as? Int, icon: packet["icon"] as? String)
              }
            }
          }
        } else if let incoming = try? SharedClip.parse(
          packet, options: options, policy: store.policy, source: record.name)
        {
          let write = packet["writeToSystemClipboard"] as? Bool ?? true
          let authoritative = packet["metadataAuthoritative"] as? Bool ?? false
          var localID = incoming.id
          accepted = store.update(remote: true) { library in
            for field in packet["collections"] as? [Packet] ?? [] {
              if let name = field["name"] as? String, incoming.folders.contains(name),
                library.folders.insert(name).inserted
              {
                if let icon = field["icon"] as? String { library.setFolderIcon(icon, for: name) }
                if let order = field["sortOrder"] as? Int { library.setFolderSortOrder(order, for: name) }
              }
            }
            if let i = library.clips.firstIndex(where: {
              incoming.image != nil
                ? $0.image == incoming.image
                : ($0.image == nil && $0.normalized == incoming.normalized)
            }) {
              var existing = library.clips.remove(at: i)
              localID = existing.id
              existing.pinned = authoritative ? incoming.pinned : existing.pinned || incoming.pinned
              // Remote metadata cannot remove a local access restriction.
              let protected = existing.folders.filter { library.protection($0) != nil }
              existing.folders = authoritative ? incoming.folders.union(protected) : existing.folders.union(incoming.folders)
              if write {
                existing.date = Date()
                existing.count += 1
              }
              library.clips.insert(existing, at: write ? 0 : i)
            } else {
              library.clips.insert(incoming, at: 0)
            }
            store.policy.prune(&library)
          }
          if accepted {
            if let clip = store.library.clips.first(where: { $0.id == localID }) {
              var queue = pending[link.id] ?? queueForPeer(peer)
              queue.delivered.insert(localID)
              queue.checkpoint.record(
                .clip(id: localID, revision: SyncCheckpoint.revision(of: clip, in: store.library)))
              queue.acknowledgedSinceSave += 1
              if queue.jobs.isEmpty || queue.acknowledgedSinceSave >= 50 {
                saveCheckpoint(queue.checkpoint, for: peer)
                queue.acknowledgedSinceSave = 0
              }
              pending[link.id] = queue
            }
            if write { store.writeClipboard(incoming) }
            if options.receivedNotice { notify("Received a clip from " + record.name) }
          }
        }
        if accepted {
          seen[receipt] = Date()
          lastSync[peer] = Date()
        }
      }
      link.send(["type": "ack", "messageId": mid, "ok": accepted])
    default: break
    }
  }
}
