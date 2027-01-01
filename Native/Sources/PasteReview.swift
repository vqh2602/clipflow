import SwiftUI
import Combine

struct PasteAttempt {
  let items: [Clip]
  var sentText = false
  var sentFiles = false
  var selection: ClipboardSelection { ClipboardSelection(items) }
  var remaining: [Clip] {
    (sentText ? [] : selection.textClips) + (sentFiles ? [] : selection.attachments)
  }
  static func canContinue(expected: Int, actual: Int, active: Bool) -> Bool {
    active && expected == actual
  }
  static func filesAvailable(_ items: [Clip]) -> Bool {
    items.allSatisfy { item in
      if item.kind == "file" {
        let files = item.pasteboardFileURLs
        return !files.isEmpty && files.allSatisfy { FileManager.default.isReadableFile(atPath: $0.path) }
      }
      return item.kind != "image" || item.image != nil
    }
  }
}

@MainActor final class PasteReview: NSObject, ObservableObject, NSWindowDelegate {
  weak var store: Store?
  let originals: [Clip]
  let sources: [Clip]
  @Published private(set) var target: NSRunningApplication?
  let editor: ChatEditor?
  @Published var included: Set<String>
  @Published var redacted = false
  @Published var result: PastePrivacy.Result?
  @Published var error: String?
  @Published var attempt: PasteAttempt?
  @Published var sending = false
  @Published var extra = [String: [CGRect]]()
  var webFocus: ChatEditor.WebFocus?
  private(set) var deliveredText: String?
  private(set) var retrying = false
  private var scan: Task<Void, Never>?
  private var expiry: Task<Void, Never>?
  private(set) var panel: NSPanel?
  private var observers = Set<AnyCancellable>()

  init(store: Store, items: [Clip], target: NSRunningApplication?,
       mode: ClipboardSelection.Mode? = nil, editor: ChatEditor? = nil, sources: [Clip]? = nil) {
    self.store = store
    self.originals = items
    self.sources = sources ?? items
    self.target = target
    self.editor = editor
    let group = ClipboardSelection(items)
    let route = mode ?? group.mode(paste: true, bundle: target?.bundleIdentifier,
                                    name: target?.localizedName, chat: false)
    let chosen = route == .text ? group.textClips : route == .files ? group.attachments : items
    included = Set(chosen.map(\.id))
  }

  var isCurrent: Bool {
    sources.allSatisfy { source in
      guard let current = store?.historyItem(source.id) else { return false }
      return current.content == source.content && current.kind == source.kind
        && current.image == source.image && current.originalFormats == source.originalFormats
        && current.metadataJSON == source.metadataJSON && current.folders == source.folders
    }
  }
  var scanning: Bool { redacted && result == nil }
  var visible: [Clip] {
    let group = ClipboardSelection(redacted ? result?.clips ?? [] : originals)
    return group.textClips + group.attachments
  }
  var selected: [Clip] { visible.filter { included.contains($0.id) && (!$0.content.isEmpty || $0.image != nil) } }
  var destination: String { target?.localizedName ?? AppLanguage.text("copy") }

  // A drag is bound to the editor under the pointer. For ordinary previews,
  // switching apps keeps the reviewed subset and masks, including on retry.
  func selectTarget(_ app: NSRunningApplication) {
    guard editor == nil, !sending, attempt == nil, isCurrent, !app.isTerminated,
          app.processIdentifier != getpid(), app.activationPolicy == .regular else { return }
    guard app.isActive || app.activate(options: []) else {
      error = "paste_destination_inactive"
      return
    }
    if target?.processIdentifier != app.processIdentifier {
      webFocus = nil
      deliveredText = nil
    }
    target = app
    error = nil
  }

  func setPrivacy(_ value: Bool) {
    redacted = value
    error = nil
    guard value, result == nil, scan == nil else { return }
    scan = Task { [weak self, originals] in
      guard let result = try? await PastePrivacy.scan(originals), !Task.isCancelled else { return }
      self?.result = result
      self?.scan = nil
    }
  }

  func present() {
    let window = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel],
                         backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.hidesOnDeactivate = false
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.title = AppLanguage.text("review_paste")
    window.delegate = self
    panel = window
    for event in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
      NSWorkspace.shared.notificationCenter.publisher(for: event).receive(on: DispatchQueue.main)
        .sink { [weak self] _ in self?.close() }.store(in: &observers)
    }
    DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsLocked"))
      .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.close() }.store(in: &observers)
    showReview()
  }

  private func showReview() {
    guard let panel else { return }
    panel.title = AppLanguage.text("review_paste")
    let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panel.screen ?? NSScreen.main
    let height = min(570, (screen?.visibleFrame.height ?? 720) - 60)
    panel.contentView = NSHostingView(rootView: PasteReviewView(review: self)
      .frame(width: 540, height: height).background(Color(nsColor: .windowBackgroundColor)).modifier(Appearance()))
    panel.setContentSize(.init(width: 540, height: height))
    if let frame = screen?.visibleFrame {
      panel.setFrameOrigin(.init(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2))
    } else { panel.center() }
    panel.makeKeyAndOrderFront(nil)
  }

  func submit(copyOnly: Bool) {
    guard !sending, !scanning, isCurrent, !selected.isEmpty else { return }
    error = nil
    var items = selected
    guard PasteAttempt.filesAvailable(items) else { error = "preview_file_missing"; return }
    if redacted {
      for i in items.indices {
        guard let boxes = extra[items[i].id], !boxes.isEmpty, let data = items[i].image else { continue }
        var renderer = PastePrivacy()
        guard let masked = try? renderer.image(data, recognize: { _ in [] }, extra: boxes)
        else { error = "copy_failed"; return }
        items[i].image = masked
      }
    }
    store?.submitReview(self, items: items, copyOnly: copyOnly)
  }

  func begin(_ items: [Clip]) {
    attempt = PasteAttempt(items: items)
    sending = true
    panel?.orderOut(nil)
  }

  func finish() {
    if let attempt, attempt.sentText { deliveredText = attempt.selection.text }
    sending = false
    guard let panel, store?.pasteReview === self else { return }
    panel.title = AppLanguage.text("review_recovery") + " · " + destination
    panel.contentView = NSHostingView(rootView: PasteReceipt(review: self)
      .frame(width: 420, height: 124).background(Color(nsColor: .windowBackgroundColor)).modifier(Appearance()))
    panel.setContentSize(.init(width: 420, height: 124))
    if let frame = (panel.screen ?? NSScreen.main)?.visibleFrame {
      panel.setFrameOrigin(.init(x: frame.maxX - panel.frame.width - 16, y: frame.minY + 16))
    }
    panel.orderFrontRegardless()
    expiry = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(90)) } catch { return }
      self?.close()
    }
  }

  func retry(_ items: [Clip]) {
    guard let attempt, !sending, isCurrent, !items.isEmpty,
          items.allSatisfy({ attempt.items.contains($0) }) else { return }
    expiry?.cancel()
    retrying = true
    included = Set(items.map(\.id))
    self.attempt = nil
    showReview()
  }

  func windowWillClose(_ notification: Notification) { close() }
  func close() {
    scan?.cancel()
    expiry?.cancel()
    observers.removeAll()
    panel?.delegate = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    store?.dismissReview(self)
  }
}

private struct PasteReceipt: View {
  @ObservedObject var review: PasteReview
  var body: some View {
    if let attempt = review.attempt {
      VStack(alignment: .leading, spacing: 10) {
        Label(attempt.remaining.isEmpty ? "review_requested" : "review_interrupted",
              systemImage: attempt.remaining.isEmpty ? "paperplane" : "exclamationmark.triangle")
          .font(.headline)
        HStack {
          if !attempt.selection.textClips.isEmpty {
            Label("text", systemImage: attempt.sentText ? "paperplane.fill" : "pause.circle")
          }
          if !attempt.selection.attachments.isEmpty {
            Label("review_media", systemImage: attempt.sentFiles ? "paperplane.fill" : "pause.circle")
          }
          Spacer()
          Text("review_timeout").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
        }
        HStack {
          if !attempt.selection.textClips.isEmpty {
            Button("review_retry_text") { review.retry(attempt.selection.textClips) }
          }
          if !attempt.selection.attachments.isEmpty {
            Button("review_retry_files") { review.retry(attempt.selection.attachments) }
          }
          Spacer()
          Button("Done") { review.close() }
        }
      }.padding(16).buttonStyle(.bordered)
    }
  }
}

private struct PasteReviewView: View {
  @ObservedObject var review: PasteReview
  @State private var editing: String?
  var body: some View {
    let selected = review.selected
    let group = ClipboardSelection(selected)
    let omitted = review.originals.count - selected.count
    let imageCount = group.attachments.filter { $0.kind == "image" || $0.image != nil }.count
    let fileCount = group.attachments.filter { $0.kind == "file" }.reduce(0) { $0 + $1.pasteboardFileURLs.count }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        if let url = review.target?.bundleURL {
          Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 32, height: 32)
        }
        VStack(alignment: .leading) {
          if review.editor == nil {
            Menu {
              ForEach(NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isTerminated
              }, id: \.processIdentifier) { app in
                Button { review.selectTarget(app) } label: {
                  Text(verbatim: app.localizedName ?? app.bundleIdentifier ?? String(app.processIdentifier))
                }
              }
            } label: {
              Text(verbatim: review.destination).lineLimit(1)
            }.fixedSize().disabled(review.sending)
          } else {
            Text(verbatim: review.destination).font(.title3.bold()).lineLimit(1)
          }
          HStack(spacing: 10) {
            if !group.textClips.isEmpty {
              Label(String(group.textClips.count), systemImage: "text.alignleft").help("text")
            }
            if group.mixed { Image(systemName: "arrow.right") }
            if imageCount > 0 { Label(String(imageCount), systemImage: "photo").help("images") }
            if fileCount > 0 { Label(String(fileCount), systemImage: "doc").help("files") }
          }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        Spacer()
        if omitted > 0 && !review.scanning {
          Label("\(omitted) " + AppLanguage.text("review_omitted"), systemImage: "minus.circle")
            .foregroundStyle(.orange)
        }
      }
      if review.retrying {
        Label("review_refocus", systemImage: "cursorarrow.click").font(.caption).foregroundStyle(.secondary)
      }
      if group.mixed {
        Label("paste_chat", systemImage: "message").font(.caption).foregroundStyle(.secondary)
      }
      Divider()
      Toggle(isOn: Binding(get: { review.redacted }, set: { review.setPrivacy($0) })) {
        Label("review_privacy", systemImage: "eye.slash.fill").font(.headline)
      }.toggleStyle(.switch)
      if review.redacted {
        Text("review_warning").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let result = review.result {
          HStack {
            Label("\(result.count) " + AppLanguage.text("review_matches"), systemImage: "shield")
            if !result.excluded.isEmpty {
              Label("\(result.excluded.count) " + AppLanguage.text("review_unscanned"),
                    systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
          }.font(.caption.bold())
        }
      }
      if review.scanning {
        ProgressView("review_scan").frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(review.visible) { clip in
              HStack(alignment: .top, spacing: 10) {
                Toggle("review_include", isOn: Binding(get: { review.included.contains(clip.id) },
                  set: { if $0 { review.included.insert(clip.id) } else { review.included.remove(clip.id) } }))
                  .labelsHidden().toggleStyle(.checkbox)
                content(clip).frame(maxWidth: .infinity, alignment: .leading)
                  .opacity(review.included.contains(clip.id) ? 1 : 0.5)
              }.padding(10).background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
            }
          }
        }.frame(maxHeight: .infinity)
      }
      if let error = review.error {
        Text(LocalizedStringKey(error)).foregroundStyle(.red).font(.caption)
        if error == "paste_permissions_missing" {
          Button("paste_permissions_open_settings") { AccessibilityAccess.request() }
        }
      } else if review.target == nil {
        Text("paste_destination_missing").font(.caption).foregroundStyle(.secondary)
      }
      Divider()
      HStack {
        Button("Cancel") { review.close() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("copy") { review.submit(copyOnly: true) }.disabled(selected.isEmpty)
        Button("review_confirm") { review.submit(copyOnly: false) }
          .disabled(selected.isEmpty || review.target == nil).buttonStyle(.borderedProminent)
      }
    }.padding(18).buttonStyle(.bordered)
  }

  @ViewBuilder private func content(_ clip: Clip) -> some View {
    if let bytes = clip.image, let image = NSImage(data: bytes) {
      if review.redacted {
        ManualMask(image: image, boxes: Binding(get: { review.extra[clip.id] ?? [] },
          set: { review.extra[clip.id] = $0 }))
      } else {
        Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 260)
      }
    } else if clip.kind == "file" || clip.kind == "image" {
      VStack(alignment: .leading) {
        Label(clip.content, systemImage: "paperclip")
        if !PasteAttempt.filesAvailable([clip]) { Text("preview_file_missing").foregroundStyle(.red) }
      }
    } else {
      HStack(alignment: .top) {
        if review.redacted, editing == clip.id {
          TextEditor(text: Binding(get: { clip.content }, set: { value in
            guard let i = review.result?.clips.firstIndex(where: { $0.id == clip.id }) else { return }
            review.result?.clips[i].content = value
          })).font(.body).frame(height: 110)
        } else {
          Text(verbatim: clip.content).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        if review.redacted {
          Button { editing = editing == clip.id ? nil : clip.id } label: {
            Image(systemName: editing == clip.id ? "checkmark" : "pencil")
          }.help(editing == clip.id ? "Done" : "edit_clipboard")
        }
      }
    }
  }
}

private struct ManualMask: View {
  let image: NSImage
  @Binding var boxes: [CGRect]
  @GestureState private var current: CGRect?
  var body: some View {
    VStack(alignment: .leading) {
      Image(nsImage: image).resizable().scaledToFit().overlay {
        GeometryReader { geo in
          let size = geo.size
          ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
            ForEach(boxes.indices, id: \.self) { i in
              let b = boxes[i]
              Color.black.frame(width: b.width * size.width, height: b.height * size.height)
                .offset(x: b.minX * size.width, y: (1 - b.maxY) * size.height)
            }
            if let current {
              Color.black.opacity(0.8).frame(width: current.width, height: current.height)
                .offset(x: current.minX, y: current.minY)
            }
          }.gesture(DragGesture(minimumDistance: 2).updating($current) { value, state, _ in
            state = rectangle(value, size)
          }.onEnded { value in
            let r = rectangle(value, size)
            guard !r.isEmpty else { return }
            boxes.append(CGRect(x: r.minX / size.width, y: 1 - r.maxY / size.height,
              width: r.width / size.width, height: r.height / size.height))
          })
        }
      }
      HStack {
        Text("review_draw").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button { if !boxes.isEmpty { boxes.removeLast() } } label: { Image(systemName: "arrow.uturn.backward") }
          .disabled(boxes.isEmpty).help("review_undo")
      }
    }
  }

  private func rectangle(_ value: DragGesture.Value, _ size: CGSize) -> CGRect {
    CGRect(origin: value.startLocation, size: value.translation).standardized
      .intersection(CGRect(origin: .zero, size: size))
  }
}
