import SwiftUI

struct FileHostSettings: View {
  @AppStorage("fileHost") var host = FileHost.tmp
  @AppStorage("tmp0.cc.ttl") var tmpTTL = "1d"
  @AppStorage("qurl.sh.ttl") var qurlTTL = "1d"
  @State private var key = ""
  @State private var message = ""
  var body: some View {
    Section("notch_share") {
      Picker("Provider", selection: $host) {
        ForEach(FileHost.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag($0) }
      }.onChange(of: host) {
        key = ""
        message = ""
      }
      if host == .easy {
        Text("share_easy").font(.caption)
        SecureField("API key", text: $key)
        HStack {
          Button("Save in Keychain") { save(key) }.disabled(
            key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          Button("Remove key") { save("") }
          Text(LocalizedStringKey(message)).font(.caption)
        }
      } else {
        Picker("share_ttl", selection: host == .tmp ? $tmpTTL : $qurlTTL) {
          ForEach(host.durations, id: \.self) { value in
            Text(verbatim: value).tag(value)
          }
        }
        Text(verbatim: host == .tmp ? "2 GB" : "500 MB · 10×").font(.caption)
      }
      Text("share_public").font(.caption).foregroundStyle(.secondary)
    }
  }
  func save(_ value: String) {
    do {
      try Keyring.set(
        value.trimmingCharacters(in: .whitespacesAndNewlines), account: FileHost.easy.rawValue)
      key = ""
      message = value.isEmpty ? "Removed" : "Saved"
    } catch { message = "share_key_error" }
  }
}

struct Transfer: Identifiable {
  let id = UUID()
  let name: String
  let host: FileHost
  var link: TemporaryLink?
  var error: UploadIssue?
  var percent = 0
  var copied = false
  var busy: Bool { link == nil && error == nil }
}

@MainActor final class TransferCenter: ObservableObject {
  @Published var rows: [Transfer] = []
  @Published var banner = false
  @Published private var job: Task<Void, Never>?
  var busy: Bool { job != nil }

  func start(_ sources: [ShareSource], store: Store, uploader: FileUpload? = nil) {
    guard job == nil, !sources.isEmpty else { return }
    let host = FileHost.selected
    let client = uploader ?? FileUpload(host: host, ttl: host.ttl)
    let revision = store.clipboardRevision
    let batch = sources.map { Transfer(name: $0.name, host: client.host) }
    rows = batch + rows.prefix(20)
    banner = true
    job = Task { [self, weak store] in
      defer {
        client.session.finishTasksAndInvalidate()
        job = nil
      }
      var links = [String]()
      for (index, source) in sources.enumerated() {
        if Task.isCancelled { return }
        do {
          let key = client.host == .easy ? try Keyring.get(FileHost.easy.rawValue) : ""
          var upload = client
          let id = batch[index].id
          upload.progress = { [weak self] fraction in
            Task { @MainActor [weak self] in
              guard let self, rows.indices.contains(index), rows[index].id == id,
                rows[index].busy
              else { return }
              let percent = Int(fraction * 100)
              if rows[index].percent < percent { rows[index].percent = percent }
            }
          }
          let link = try await upload.upload(source, key: key)
          try Task.checkCancellation()
          rows[index].link = link
          links.append(link.url.absoluteString)
        } catch {
          if Task.isCancelled { return }
          rows[index].error = error as? UploadIssue ?? (error is URLError ? .network : .file)
        }
      }
      if let store, !links.isEmpty, store.clipboardRevision == revision,
        store.writeClipboard(
          Clip(content: links.joined(separator: "\n"), kind: links.count == 1 ? "url" : "text"))
      {
        for i in batch.indices where rows[i].link != nil { rows[i].copied = true }
      }
    }
  }

  func cancel() {
    job?.cancel()
    rows.removeAll(where: \.busy)
    banner = !rows.isEmpty
  }
}

struct FileUploadButton: View {
  let store: Store
  let item: Clip
  @AppStorage("fileHost") private var host = FileHost.tmp
  var body: some View {
    if item.kind != "image" && item.image == nil && !item.content.isEmpty {
      let file = item.kind == "file"
      let title = AppLanguage.text("upload_cloud") + " · " + host.rawValue + (file ? "" : " (.txt)")
      Button {
        if store.transfers.busy {
          store.transfers.banner = true
          return
        }
        let sources: [ShareSource] =
          file ? item.fileURLs.map(ShareSource.file) : [.text(item.content)]
        if sources.isEmpty {
          store.showNotice(AppLanguage.text("share_file_error"))
          return
        }
        store.transfers.start(sources, store: store)
      } label: {
        Label(title, systemImage: "icloud.and.arrow.up")
      }.help(title)
    }
  }
}

struct TransferBanner: View {
  @ObservedObject var center: TransferCenter
  let store: Store
  var body: some View {
    if center.banner && !center.rows.isEmpty {
      HStack {
        ScrollView {
          TransferList(center: center, store: store)
        }.frame(height: center.rows.count == 1 ? 52 : 105)
        Button {
          center.banner = false
        } label: {
          Image(systemName: "xmark.circle.fill")
        }.buttonStyle(.plain).help("close")
      }.padding(9).frame(maxWidth: 460).background(
        .regularMaterial, in: RoundedRectangle(cornerRadius: 17)
      )
      .shadow(color: .black.opacity(0.15), radius: 10, y: 3).padding(10)
    }
  }
}

struct TransferList: View {
  @ObservedObject var center: TransferCenter
  let store: Store
  var body: some View {
    TimelineView(.periodic(from: .now, by: 15)) { clock in
      VStack(spacing: 4) {
        ForEach(center.rows) { row in
          HStack(spacing: 9) {
            Image(
              systemName: row.busy
                ? "arrow.up.circle" : row.link == nil ? "exclamationmark.triangle" : "link"
            )
            .symbolEffect(.pulse, isActive: row.busy).foregroundStyle(
              row.error == nil ? Color.primary : Color.orange)
            VStack(alignment: .leading, spacing: 4) {
              HStack(spacing: 4) {
                Text(verbatim: row.name).fontWeight(.semibold).truncationMode(.middle)
                Text(verbatim: row.host.rawValue).font(.caption).foregroundStyle(.secondary)
              }
              if let error = row.error {
                Text(LocalizedStringKey(error.rawValue)).foregroundStyle(.orange)
              } else if let link = row.link {
                if link.expires <= clock.date {
                  Text("share_expired").foregroundStyle(.orange)
                } else {
                  Text(
                    verbatim: AppLanguage.text("share_ttl") + (link.estimated ? " ≈ " : " ")
                      + link.expires.formatted(date: .abbreviated, time: .shortened)
                      + (link.downloads.map { " · \($0)×" } ?? "")
                  ).foregroundStyle(.secondary)
                }
              } else {
                ProgressView(value: Double(row.percent), total: 100).progressViewStyle(.linear)
              }
            }.lineLimit(1).font(.caption)
            Spacer(minLength: 0)
            if let link = row.link {
              Button {
                if link.expires > Date(),
                  store.writeClipboard(Clip(content: link.url.absoluteString, kind: "url"))
                {
                  if let i = center.rows.firstIndex(where: { $0.id == row.id }) {
                    center.rows[i].copied = true
                  }
                  store.showNotice(AppLanguage.text("share_copied"))
                }
              } label: {
                Image(systemName: row.copied ? "checkmark.circle.fill" : "doc.on.doc")
                  .contentTransition(.symbolEffect(.replace)).frame(width: 29, height: 29)
                  .background(.primary.opacity(0.09), in: Circle())
              }.disabled(link.expires <= clock.date).help(row.copied ? "share_copied" : "copy")
              ShareLink(item: link.url) { Image(systemName: "square.and.arrow.up") }
                .disabled(link.expires <= clock.date)
            } else if row.busy {
              Button {
                center.cancel()
              } label: {
                Image(systemName: "stop.circle")
              }.help("cancel")
            }
          }.buttonStyle(NotchPress()).padding(.horizontal, 10).frame(height: 48)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            .transition(.opacity.combined(with: .offset(y: 6)))
        }
      }
    }
  }
}

private struct LiquidLevel: Shape {
  var level: Double
  let phase: Double
  var animatableData: Double {
    get { level }
    set { level = newValue }
  }
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: 0, y: rect.height))
    for x in stride(from: 0.0, through: Double(rect.width), by: 1) {
      let wave = 3 * sin(x * 0.11 + phase) + 1.4 * cos(x * 0.19 - phase)
      path.addLine(to: CGPoint(x: x, y: rect.height * (1 - level) + wave))
    }
    path.addLine(to: CGPoint(x: rect.width, y: rect.height))
    path.closeSubpath()
    return path
  }
}

struct NotchTransfers: View {
  @ObservedObject var center: TransferCenter
  let store: Store
  @AppStorage("fileHost") private var host = FileHost.tmp
  @AppStorage("accentColor") private var accent = "indigo"
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var over = false
  @State private var appeared = false
  private func chooseFiles() {
    guard !center.busy else { return }
    let picker = NSOpenPanel()
    picker.canChooseDirectories = false
    picker.canChooseFiles = true
    picker.allowsMultipleSelection = true
    picker.level = .popUpMenu
    picker.message = AppLanguage.text("share_drop") + " · " + host.rawValue
    NSApp.activate(ignoringOtherApps: true)
    picker.begin { [center, store] response in
      guard response == .OK, !center.busy else { return }
      center.start(picker.urls.map(ShareSource.file), store: store)
    }
  }

  var body: some View {
    let tint = Palette.color(accent)
    let active = center.busy || over
    let percent = center.rows.first(where: \.busy)?.percent ?? 0
    HStack(spacing: 14) {
      VStack(spacing: 6) {
        ZStack {
          ForEach(0..<3) { index in
            Circle().stroke(tint.opacity(0.46), lineWidth: 1.4)
              .scaleEffect(appeared && active ? 1.65 : 0.84)
              .opacity(appeared && active ? 0 : 0.55)
              .animation(
                reduce
                  ? nil
                  : active
                    ? .easeOut(duration: 1.65).repeatForever(autoreverses: false).delay(
                      Double(index) * 0.48) : .default, value: appeared && active)
          }
          Circle().fill(
            LinearGradient(
              colors: [tint.opacity(0.95), tint.opacity(0.22)], startPoint: .topLeading,
              endPoint: .bottomTrailing)
          )
          .overlay {
            if active && !reduce {
              TimelineView(.animation(minimumInterval: 1 / 30)) { tick in
                let phase = tick.date.timeIntervalSinceReferenceDate * 4
                LiquidLevel(
                  level: over && !center.busy ? 0.45 : Double(percent) / 100, phase: phase
                )
                .fill(.white.opacity(0.23))
                .animation(.easeOut(duration: 0.18), value: percent)
              }.clipShape(Circle())
            }
          }
          .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 1))
          .shadow(color: tint.opacity(0.5), radius: over ? 20 : 10, y: 5)
          Image(
            systemName: active
              ? "icloud.and.arrow.up.fill"
              : center.rows.first?.link != nil ? "checkmark.icloud.fill" : "icloud.and.arrow.up"
          )
          .font(.system(size: 27, weight: .medium)).contentTransition(.symbolEffect(.replace))
          .symbolEffect(.bounce, value: center.rows.first?.link?.url)
        }.frame(width: 58, height: 58).padding(.bottom, 8)
          .scaleEffect(reduce ? 1 : appeared ? over ? 1.14 : 1 : 0.6)
        HStack {
          Text(center.busy ? "share_sending" : "share_drop")
          if center.busy {
            Text(verbatim: "\(percent)%").monospacedDigit().contentTransition(.numericText())
          }
        }.font(.headline)
        Text(verbatim: host.rawValue + (host == .easy ? "" : " · " + host.ttl)).font(.caption)
          .foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          LinearGradient(
            colors: [tint.opacity(over ? 0.4 : 0.16), .primary.opacity(0.04)],
            startPoint: .topLeading, endPoint: .bottomTrailing),
          in: RoundedRectangle(cornerRadius: 19)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 19).strokeBorder(
            tint.opacity(over ? 1 : 0.55),
            style: StrokeStyle(lineWidth: 1.4, dash: over ? [] : [6, 5]))
        )
        .contentShape(Rectangle())
        .onTapGesture { chooseFiles() }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { chooseFiles() }
        .dropDestination(for: URL.self) { urls, _ in
          guard !center.busy, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
          center.start(urls.map(ShareSource.file), store: store)
          return true
        } isTargeted: {
          over = $0
        }
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Label("share_links", systemImage: "link").font(.subheadline.bold())
          Spacer()
          if !center.rows.isEmpty && !center.busy {
            Button {
              center.rows = []
              center.banner = false
            } label: {
              Image(systemName: "trash")
            }
            .buttonStyle(NotchPress()).help("share_clear")
          }
        }
        if center.rows.isEmpty {
          Text("share_public").font(.callout).foregroundStyle(.secondary).fixedSize(
            horizontal: false, vertical: true
          )
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
          ScrollView { TransferList(center: center, store: store) }
        }
      }.frame(width: 350).padding(.vertical, 5)
    }
    .animation(reduce ? nil : .spring(duration: 0.42, bounce: 0.24), value: over)
    .animation(reduce ? nil : .spring(duration: 0.45, bounce: 0.16), value: center.rows.count)
    .onAppear {
      withAnimation(reduce ? nil : .spring(duration: 0.5, bounce: 0.28)) { appeared = true }
    }
  }
}
