import CryptoKit
import Network
import SwiftUI
import UserNotifications

struct SharingOptions: Codable, Equatable {
  var enabled = false, discoverable = true, reconnect = true, automatic = true, pinnedOnly = false,
    images = true, paused = false
  var connectedNotice = true, receivedNotice = false
  var name = Host.current().localizedName ?? "Mac"
  var imageMB = 20
  var frameLimit: Int { min(140 * 1_048_576, (imageMB * 1_048_576 * 4 + 2) / 3 + 1_048_576) }
}
struct NearbyDevice: Identifiable {
  let id: String
  let name: String
  let endpoint: NWEndpoint
  let compatible: Bool
}
enum ReconnectSchedule {
  static let maximumAttempts = 5

  static func delay(attempt: Int, preferred: Bool, immediate: Bool) -> Duration? {
    guard (1...maximumAttempts).contains(attempt) else { return nil }
    let backoff = immediate ? 0 : (1 << (attempt - 1)) * 1000
    return .milliseconds(backoff + (preferred ? 0 : 600))
  }
}

@MainActor final class Sharing: ObservableObject {
  weak var store: Store?
  let defaults: UserDefaults
  let saveTrust: (String) throws -> Void
  init(
    defaults: UserDefaults = .standard,
    saveTrust: @escaping (String) throws -> Void = {
      try Keyring.set($0, account: "lan.trusted.v2")
    }
  ) {
    self.defaults = defaults
    self.saveTrust = saveTrust
    options =
      defaults.data(forKey: "sharing.v2").flatMap {
        try? JSONDecoder().decode(SharingOptions.self, from: $0)
      } ?? SharingOptions()
  }
  @Published var options: SharingOptions
  {
    didSet {
      defaults.set(try? JSONEncoder().encode(options), forKey: "sharing.v2")
      if oldValue.enabled != options.enabled || oldValue.paused != options.paused
        || oldValue.discoverable != options.discoverable || oldValue.name != options.name
        || oldValue.imageMB != options.imageMB
      {
        restart()
      }
      if oldValue.reconnect != options.reconnect {
        if options.reconnect { reconnect() } else { resetReconnects() }
      }
      if !oldValue.automatic && options.automatic {
        for link in links.values where link.ready { sync(link) }
      }
    }
  }
  @Published var nearby = [String: NearbyDevice]()
  @Published var trusted = [String: LANPeer]()
  @Published var links = [UUID: LANLink]()
  @Published var port: UInt16?
  @Published var error = ""
  @Published var latency = [String: Int]()
  @Published var lastSync = [String: Date]()
  @Published var pending = [UUID: LANQueue]()
  private var browser: NWBrowser?
  private var listener: NWListener?
  private var identity: LANIdentity?
  private var ticker: Timer?
  private var disconnected = Set<String>()
  @Published private(set) var reconnectAttempts: [String: Int] = [:]
  private var reconnectTasks: [String: Task<Void, Never>] = [:]
  var seen = [String: Date]()
  var active: Bool { options.enabled && !options.paused }
  var connected: [LANLink] { links.values.filter { $0.ready } }
  func restart() {
    stop()
    guard active else { return }
    error = ""
    do {
      let device = try LANIdentity.load()
      identity = device
      let raw = try Keyring.get("lan.trusted.v2")
      trusted =
        raw.isEmpty ? [:] : try JSONDecoder().decode([String: LANPeer].self, from: Data(raw.utf8))
      let server = try NWListener(using: LANLink.server(device))
      listener = server
      let type = "_clipflow._tcp"
      if options.discoverable {
        let txt = NWTXTRecord([
          "id": device.id, "platform": "macos", "version": Release.current, "proto": "2",
        ])
        server.service = NWListener.Service(name: options.name, type: type, txtRecord: txt)
      }
      server.newConnectionHandler = { [weak self, weak server] connection in
        DispatchQueue.main.async {
          guard let self, let server, self.listener === server, self.active, self.links.count < 20
          else {
            connection.cancel()
            return
          }
          do {
            try self.attach(
              LANLink(identity: device, name: self.options.name, incoming: connection))
          } catch {
            connection.cancel()
            self.error = error.localizedDescription
          }
        }
      }
      server.stateUpdateHandler = { [weak self, weak server] state in
        DispatchQueue.main.async {
          guard let self, let server, self.listener === server else { return }
          switch state {
          case .ready: self.port = server.port?.rawValue
          case .failed(let error):
            self.error = error.localizedDescription
            self.stop()
          default: break
          }
        }
      }
      server.start(queue: .main)
      refreshDevices()
      ticker = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
        Task { @MainActor in self?.heartbeat() }
      }
    } catch {
      self.error = error.localizedDescription
      stop()
    }
  }
  func refreshDevices() {
    guard active, let device = identity, listener != nil else { return }
    browser?.cancel()
    nearby.removeAll()
    let type = "_clipflow._tcp"
    let scan = NWBrowser(for: .bonjourWithTXTRecord(type: type, domain: nil), using: .tcp)
    browser = scan
    scan.browseResultsChangedHandler = { [weak self, weak scan] results, _ in
      DispatchQueue.main.async {
        guard let self, let scan, self.browser === scan else { return }
        var devices = [String: NearbyDevice]()
        for result in results {
          guard case .bonjour(let record) = result.metadata, let id = record.dictionary["id"],
            id != device.id, case .service(let name, _, _, _) = result.endpoint
          else { continue }
          devices[id] = NearbyDevice(
            id: id, name: name, endpoint: result.endpoint,
            compatible: record.dictionary["proto"] == "2")
        }
        self.nearby = devices
        self.reconnect()
      }
    }
    scan.stateUpdateHandler = { [weak self, weak scan] state in
      DispatchQueue.main.async {
        guard let self, let scan, self.browser === scan else { return }
        if case .failed(let error) = state { self.error = error.localizedDescription }
      }
    }
    scan.start(queue: .main)
  }

  func stop() {
    ticker?.invalidate()
    ticker = nil
    listener?.cancel()
    listener = nil
    browser?.cancel()
    browser = nil
    for link in Array(links.values) { link.close() }
    nearby.removeAll()
    resetReconnects()
    pending.removeAll()
    port = nil
  }
  func heartbeat() {
    for link in connected {
      link.send(["type": "ping", "timestamp": LANWire.now, "id": UUID().uuidString])
      if let since = pending[link.id]?.sentAt, Date().timeIntervalSince(since) > 20 {
        link.close(LANError.closed)
      }
    }
    reconnect()
  }
  func reconnect() {
    for id in nearby.keys {
      scheduleReconnect(id, onDiscovery: true)
    }
  }

  private func canReconnect(_ id: String) -> Bool {
    active && listener != nil && options.reconnect && trusted[id]?.blocked == false
      && nearby[id]?.compatible == true && !disconnected.contains(id) && link(id) == nil
  }

  private func scheduleReconnect(_ id: String, onDiscovery: Bool) {
    guard let identity, canReconnect(id), reconnectTasks[id] == nil else { return }
    let completed = reconnectAttempts[id, default: 0]
    guard
      let delay = ReconnectSchedule.delay(
        attempt: completed + 1, preferred: identity.id < id,
        immediate: onDiscovery && completed == 0)
    else { return }
    reconnectTasks[id] = Task { [weak self] in
      do { try await Task.sleep(for: delay) } catch { return }
      guard let self, !Task.isCancelled else { return }
      reconnectTasks[id] = nil
      guard canReconnect(id), let node = nearby[id] else { return }
      reconnectAttempts[id] = completed + 1
      connect(node.endpoint, id: id, automatic: true)
    }
  }

  func waitingToReconnect(_ id: String) -> Bool { reconnectTasks[id] != nil }

  private func cancelReconnect(_ id: String) {
    reconnectTasks.removeValue(forKey: id)?.cancel()
    reconnectAttempts.removeValue(forKey: id)
  }

  private func resetReconnects() {
    for task in reconnectTasks.values { task.cancel() }
    reconnectTasks.removeAll()
    reconnectAttempts.removeAll()
  }

  func link(_ id: String) -> LANLink? { links.values.first { $0.peerID == id } }

  func connect(_ endpoint: NWEndpoint, id: String? = nil, automatic: Bool = false) {
    guard active, let identity else { return }
    if let id {
      guard link(id) == nil, trusted[id]?.blocked != true else { return }
      if !automatic {
        disconnected.remove(id)
        cancelReconnect(id)
      }
    }
    do {
      let pin = id.flatMap { trusted[$0]?.fingerprint }
      try attach(
        LANLink(identity: identity, name: options.name, endpoint: endpoint, expected: id, pin: pin))
    } catch {
      self.error = error.localizedDescription
      if automatic, let id { scheduleReconnect(id, onDiscovery: false) }
    }
  }
  func attach(_ link: LANLink) throws {
    guard links.count < 20 else { throw LANError.closed }
    links[link.id] = link
    link.maxBytes = options.frameLimit
    link.trust = { [weak self] in self?.trusted ?? [:] }
    link.request = { [weak self, weak link] challenge in
      guard let self, let link,
        !self.links.values.contains(where: { $0 !== link && $0.peerID == challenge.peer.id })
      else { return false }
      if challenge.code != nil {
        self.store?.message =
          "Pairing request from " + challenge.peer.name
          + ". Compare both codes in Settings → Sharing."
      }
      self.objectWillChange.send()
      return true
    }
    link.authorize = { [weak self] peer in
      guard let self, self.active, self.trusted[peer.id]?.blocked != true else {
        throw LANError.untrusted
      }
      if let record = self.trusted[peer.id], record.key != peer.key { throw LANError.untrusted }
      try self.persist(peer, id: peer.id)
    }
    link.onReady = { [weak self, weak link] in
      guard let self, let link else { return }
      if let peer = link.peerID { self.cancelReconnect(peer) }
      self.objectWillChange.send()
      if self.options.connectedNotice {
        self.notify("Connected to " + (link.challenge?.peer.name ?? "ClipFlow"))
      }
      self.sync(link)
    }
    link.onClose = { [weak self, weak link] reason in
      guard let self, let link else { return }
      self.links.removeValue(forKey: link.id)
      if let queue = self.pending.removeValue(forKey: link.id), let peer = link.peerID,
        queue.acknowledgedSinceSave > 0
      {
        self.saveCheckpoint(queue.checkpoint, for: peer)
      }
      if let reason { self.error = "Connection ended: " + String(describing: reason) }
      if let peer = link.peerID { self.scheduleReconnect(peer, onDiscovery: false) }
    }
    link.onPacket = { [weak self, weak link] packet in
      guard let self, let link else { return }
      try self.receive(packet, from: link)
    }
    link.start()
  }
  func persist(_ peer: LANPeer?, id: String) throws {
    var next = trusted
    next[id] = peer
    try saveTrust(String(decoding: try JSONEncoder().encode(next), as: UTF8.self))
    trusted = next
  }
  func disconnect(_ id: String) {
    disconnected.insert(id)
    cancelReconnect(id)
    link(id)?.send(["type": "disconnect"])
    link(id)?.close()
  }
  func forget(_ id: String) {
    disconnect(id)
    do {
      try persist(nil, id: id)
      defaults.removeObject(forKey: "delivered." + id)
      defaults.removeObject(forKey: "sync.checkpoint." + id)
    } catch { self.error = error.localizedDescription }
  }
  func block(_ id: String) {
    guard var peer = trusted[id] else { return }
    disconnect(id)
    peer.blocked.toggle()
    do {
      try persist(peer, id: id)
      if !peer.blocked { disconnected.remove(id) }
    } catch { self.error = error.localizedDescription }
  }
  func notify(_ title: String) {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      guard settings.authorizationStatus == .authorized else { return }
      let content = UNMutableNotificationContent()
      content.title = "ClipFlow"
      content.body = title
      UNUserNotificationCenter.current().add(
        UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
  }
}
