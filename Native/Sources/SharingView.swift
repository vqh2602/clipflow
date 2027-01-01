import Network
import SwiftUI
import UserNotifications

struct SharingView: View {
  @ObservedObject var sharing: Sharing
  @State private var name = ""
  @State private var address = ""
  @State private var port = ""
  @State private var detail: LANPeer?
  @State private var requestedRemoval: DeviceAction?
  private struct DeviceAction: Identifiable {
    let peer: LANPeer
    let block: Bool
    var id: String { peer.id }
  }
  var body: some View {
    Form {
      if let store = sharing.store { MCPSettings(store: store, service: store.mcp) }
      Section("local_network_sharing") {
        Toggle("local_network_sharing", isOn: $sharing.options.enabled)
        Label(
          SharingDisplay.summary(sharing), systemImage: sharing.active ? "network" : "network.slash"
        )
        .foregroundStyle(.secondary)
        if sharing.options.enabled {
          Toggle("Pause all connections", isOn: $sharing.options.paused)
          if let number = sharing.port {
            Text("Listening on port " + String(number)).foregroundStyle(.secondary)
          }
          HStack {
            TextField("Device name", text: $name)
            Button("Apply") {
              sharing.options.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }.disabled(
              name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.utf8.count > 63)
          }
          Toggle("Discoverable", isOn: $sharing.options.discoverable)
          Toggle("Reconnect trusted devices", isOn: $sharing.options.reconnect)
          Button("refresh") { sharing.refreshDevices() }.disabled(!sharing.active)
        }
        if !sharing.error.isEmpty { Text(sharing.error).foregroundStyle(.red) }
      }
      if sharing.options.enabled {
        ForEach(
          Array(sharing.links.values).filter {
            !$0.ready && !$0.closed && $0.challenge?.code != nil
          }
        ) { link in
          if let challenge = link.challenge, let code = challenge.code {
            Section {
              Text("pairing_code_help").font(.callout)
              Text(verbatim: code).font(.largeTitle.monospacedDigit()).tracking(6).textSelection(
                .enabled)
              TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = SharingDisplay.seconds(
                  until: link.pairingDeadline, now: context.date)
                HStack {
                  Button("codes_match") {
                    link.confirm()
                    sharing.objectWillChange.send()
                  }.buttonStyle(.borderedProminent).disabled(link.localOK || remaining == 0)
                  Button("cancel") {
                    link.send(["type": "pair_cancel"])
                    link.close()
                  }
                  if link.localOK { Text("waiting_other_device") }
                  Spacer()
                  Text(Duration.seconds(remaining).formatted(.time(pattern: .minuteSecond)))
                    .monospacedDigit()
                }
              }
            } header: {
              Text(
                verbatim: AppLanguage.text("pairing_request_title")
                  .replacingOccurrences(of: "@device", with: challenge.peer.name))
            }
          }
        }
        Section("paired_devices") {
          if !sharing.trusted.values.contains(where: { !$0.blocked }) {
            Text("no_paired_devices").foregroundStyle(.secondary)
          }
          ForEach(sharing.trusted.values.filter { !$0.blocked }.sorted { $0.name < $1.name }) {
            peerRow($0)
          }
        }
        if sharing.trusted.values.contains(where: \.blocked) {
          Section("blocked_devices") {
            ForEach(sharing.trusted.values.filter(\.blocked).sorted { $0.name < $1.name }) {
              peerRow($0)
            }
          }
        }
        Section("available_devices") {
          if sharing.nearby.values.allSatisfy({ sharing.trusted[$0.id] != nil }) {
            Text(sharing.active ? "searching_nearby_devices" : "sharing_paused")
              .foregroundStyle(.secondary)
          }
          ForEach(
            sharing.nearby.values.filter { sharing.trusted[$0.id] == nil }.sorted {
              $0.name < $1.name
            }
          ) { node in
            HStack {
              Text(node.name)
              Spacer()
              Button(node.compatible ? "Pair" : "Incompatible") {
                sharing.connect(node.endpoint, id: node.id)
              }.disabled(!node.compatible || sharing.link(node.id) != nil)
            }
          }
          HStack {
            TextField("Host or IP", text: $address)
            TextField("Port", text: $port).frame(width: 110)
            Button("Connect") {
              if let n = UInt16(port), n > 0, let p = NWEndpoint.Port(rawValue: n) {
                sharing.connect(.hostPort(host: NWEndpoint.Host(address), port: p))
              }
            }.disabled(address.isEmpty || (UInt16(port) ?? 0) == 0 || !sharing.active)
          }
        }
      }
      Section("Sync") {
        Toggle("Automatically sync history and new clips", isOn: $sharing.options.automatic)
        Text(
          "Pairing shares up to 5,000 existing items when automatic sync is enabled. Private Vault items stay on this Mac."
        ).font(.caption)
        Toggle("Only pinned items", isOn: $sharing.options.pinnedOnly)
        Toggle("Receive images", isOn: $sharing.options.images)
        Stepper(
          "Image limit: \(sharing.options.imageMB) MB", value: $sharing.options.imageMB, in: 1...100
        )
        Toggle("Notify on connection", isOn: $sharing.options.connectedNotice)
        Toggle("Notify on receipt", isOn: $sharing.options.receivedNotice)
        Button("Allow notifications…") {
          UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
            _, _ in
          }
        }
      }
    }.formStyle(.grouped).onAppear { name = sharing.options.name }
      .sheet(item: $detail) { SharingPeerDetails(sharing: sharing, peer: $0) }
      .confirmationDialog(
        requestedRemoval?.block == true ? "block_device_title" : "forget_device_title",
        isPresented: Binding(
          get: { requestedRemoval != nil }, set: { if !$0 { requestedRemoval = nil } }),
        presenting: requestedRemoval
      ) { request in
        Button(request.block ? "block_device" : "forget_device", role: .destructive) {
          if request.block {
            if sharing.trusted[request.peer.id]?.blocked == false { sharing.block(request.peer.id) }
          } else {
            sharing.forget(request.peer.id)
          }
        }
      } message: { request in
        Text(request.block ? "block_device_message" : "forget_device_message")
      }
  }

  private func peerRow(_ peer: LANPeer) -> some View {
    let link = sharing.link(peer.id)
    return HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: peer.name).bold()
        Text(SharingDisplay.status(peer, sharing: sharing)).font(.caption).foregroundStyle(
          .secondary)
        if !peer.blocked, link?.ready != true, sharing.active, sharing.options.reconnect {
          let attempts = sharing.reconnectAttempts[peer.id, default: 0]
          if attempts >= ReconnectSchedule.maximumAttempts && link == nil {
            Text("reconnect_manual_required").font(.caption).foregroundStyle(.secondary)
          } else if attempts > 0 {
            Text(
              verbatim: AppLanguage.text("reconnect_attempt_value")
                .replacingOccurrences(of: "@count", with: String(attempts))
            )
            .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      Spacer()
      if peer.blocked {
        Button("unblock_device") { sharing.block(peer.id) }
      } else if link != nil {
        Button("disconnect") { sharing.disconnect(peer.id) }
      } else if let node = sharing.nearby[peer.id], node.compatible {
        Button("reconnect_manually") { sharing.connect(node.endpoint, id: peer.id) }
      }
      Menu {
        Button("details") { detail = peer }
        if !peer.blocked {
          Button("block_device", role: .destructive) {
            requestedRemoval = DeviceAction(peer: peer, block: true)
          }
        }
        Button("forget_device", role: .destructive) {
          requestedRemoval = DeviceAction(peer: peer, block: false)
        }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().iconHint("device_actions")
    }
  }
}
struct SendToPeer: View {
  @ObservedObject var sharing: Sharing
  let item: Clip
  var body: some View {
    if !sharing.connected.isEmpty {
      Menu("Send to device") {
        ForEach(sharing.connected) { link in
          Button(link.challenge?.peer.name ?? "ClipFlow") { sharing.broadcast(item, to: link) }
        }
      }
    }
  }
}

enum SharingDisplay {
  static func quality(latency: Int?, connected: Bool) -> String {
    guard connected else { return "quality_offline" }
    guard let latency else { return "not_available" }
    if latency < 20 { return "quality_excellent" }
    if latency <= 60 { return "quality_good" }
    if latency <= 150 { return "quality_fair" }
    return "quality_poor"
  }

  static func seconds(until deadline: Date?, now: Date) -> Int {
    max(0, Int(ceil(deadline?.timeIntervalSince(now) ?? 0)))
  }

  @MainActor static func summary(_ sharing: Sharing) -> String {
    if !sharing.options.enabled { return AppLanguage.text("sharing_disabled") }
    if sharing.options.paused { return AppLanguage.text("sharing_paused") }
    let count = sharing.connected.count
    if count == 0 { return AppLanguage.text("no_connected_devices") }
    return AppLanguage.text("devices_connected_count")
      .replacingOccurrences(of: "@count", with: String(count))
  }

  @MainActor static func status(_ peer: LANPeer, sharing: Sharing) -> LocalizedStringKey {
    if peer.blocked { return "peer_status_blocked" }
    guard let link = sharing.link(peer.id) else {
      return sharing.waitingToReconnect(peer.id)
        ? "peer_status_reconnecting" : "peer_status_disconnected"
    }
    if link.ready {
      let queue = sharing.pending[link.id]
      if queue?.message != nil || queue?.jobs.isEmpty == false { return "peer_status_syncing" }
      return "peer_status_connected"
    }
    return link.pairingDeadline == nil ? "peer_status_connecting" : "peer_status_pairing"
  }
}

struct SharingPeerDetails: View {
  @ObservedObject var sharing: Sharing
  let peer: LANPeer
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let link = sharing.link(peer.id)
    let endpoint = link?.connection.currentPath?.remoteEndpoint ?? link?.connection.endpoint
    let latency = link?.ready == true ? sharing.latency[peer.id] : nil
    let pending = link.flatMap { sharing.pending[$0.id] }
    VStack(alignment: .leading, spacing: 14) {
      Text(verbatim: peer.name).font(.title2.bold())
      LabeledContent("platform", value: peer.platform)
      if case .hostPort(let host, let port) = endpoint {
        LabeledContent("local_ip", value: String(describing: host))
        LabeledContent("service_port", value: String(port.rawValue))
      }
      if let version = peer.appVersion, !version.isEmpty {
        LabeledContent("clipflow_version", value: version)
      }
      LabeledContent("protocol_version", value: "2")
      LabeledContent("connection_quality") {
        Text(
          LocalizedStringKey(
            SharingDisplay.quality(latency: latency, connected: link?.ready == true)))
      }
      LabeledContent("latency") {
        if let latency { Text("\(latency) ms") } else { Text("not_available") }
      }
      if let last = sharing.lastSync[peer.id] {
        Text(
          AppLanguage.text("last_sync_value").replacingOccurrences(
            of: "@time", with: last.formatted(date: .abbreviated, time: .shortened)))
      }
      if let pending {
        Text(
          AppLanguage.text("pending_items_value").replacingOccurrences(
            of: "@count", with: String(pending.jobs.count + (pending.message == nil ? 0 : 1))))
      }
      HStack {
        Spacer()
        Button("close") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 414)
  }
}

struct SharingStatusButton: View {
  @ObservedObject var sharing: Sharing
  @State private var showing = false
  @State private var managing = false

  var body: some View {
    Button {
      showing.toggle()
    } label: {
      Label(
        "tab_sharing_devices",
        systemImage: sharing.connected.isEmpty ? "network" : "network.badge.shield.half.filled")
    }.help(Text(verbatim: AppLanguage.text("tab_sharing_devices") + " · " + SharingDisplay.summary(sharing)))
      .popover(isPresented: $showing) {
        VStack(alignment: .leading, spacing: 10) {
          Text(SharingDisplay.summary(sharing)).font(.headline)
          ForEach(sharing.trusted.values.filter { !$0.blocked }.sorted { $0.name < $1.name }) {
            peer in
            HStack {
              Text(verbatim: peer.name).lineLimit(1)
              Spacer()
              Text(SharingDisplay.status(peer, sharing: sharing)).foregroundStyle(.secondary)
            }
          }
          Button("manage_devices") {
            showing = false
            managing = true
          }
        }.padding(14).frame(width: 280)
      }
      .sheet(isPresented: $managing) {
        VStack(spacing: 10) {
          SharingView(sharing: sharing)
          Button("close") { managing = false }.keyboardShortcut(.cancelAction)
        }.padding().frame(width: 660, height: 585)
      }
  }
}
