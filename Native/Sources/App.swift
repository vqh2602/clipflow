import SwiftUI

struct ClipFlowApp: App {
  @NSApplicationDelegateAdaptor(DesktopLifecycle.self) private var desktop
  @StateObject private var store = Store()
  @StateObject private var updates = UpdateController()
  @AppStorage("automaticUpdates") var auto = true
  @AppStorage("hasCompletedOnboarding") var onboarded = false
  @AppStorage("showInDock") var dock = true
  @AppStorage("runInTray") var tray = true
  @AppStorage("language") var language = "vi"
  @Environment(\.openWindow) var openWindow
  @Environment(\.openSettings) var openSettings
  var body: some Scene {
    Window("ClipFlow", id: "main") {
      MainView(store: store).modifier(GlassTheme()).frame(minWidth: 900, minHeight: 550)
        .sheet(
          isPresented: Binding(
            get: { !onboarded && NSClassFromString("XCTestCase") == nil }, set: { _ in })
        ) { Welcome(store: store).modifier(Appearance()) }
        .modifier(Appearance())
        .onAppear {
          let open = openWindow
          store.openMain = { open(id: "main") }
          let settings = openSettings
          desktop.bind(store: store, updates: updates) { settings() }
        }
        .onChange(of: dock, initial: true) { _, enabled in
          if !enabled { tray = true }
          desktop.update(dock: enabled, tray: tray)
        }
        .onChange(of: tray) { _, enabled in
          desktop.update(dock: dock, tray: enabled)
        }
        .onChange(of: onboarded && auto, initial: true) { _, enabled in
          if NSClassFromString("XCTestCase") == nil { updates.setAutomatic(enabled) }
        }
        .overlay(alignment: .topTrailing) {
          if !store.showVault { UpdateBanner(updates: updates) }
        }
        .sheet(isPresented: $updates.show) {
          VStack {
            UpdateView(updates: updates)
            Button("Close") { updates.show = false }
          }.padding().frame(width: 530, height: 460)
        }
    }.defaultSize(width: 1050, height: 660)
    Settings {
      TabView {
        Preferences().tabItem { Label("General", systemImage: "gear").help("tab_general") }
        AISettings().tabItem { Label("AI", systemImage: "sparkles").help("tab_ai") }
        UpdateView(updates: updates).tabItem {
          Label("About", systemImage: "info.circle").help("tab_about")
        }
        SharingView(sharing: store.sharing).tabItem {
          Label("Sharing", systemImage: "network").help("tab_sharing_devices")
        }
        ShortcutSettings(keys: store.keys).tabItem {
          Label("Shortcuts", systemImage: "keyboard").help("tab_shortcuts")
        }
        NotchPreferences(model: Notch.shared).tabItem {
          Label("Touch Notch", systemImage: "capsule").help("Touch Notch")
        }
        HistoryPreferences(store: store).tabItem {
          Label("Clipboard", systemImage: "clipboard").help("tab_clipboard")
        }
        StoragePreferences(store: store).tabItem {
          Label("tab_storage", systemImage: "internaldrive").help("tab_storage")
        }
        PrivacyPreferences(store: store).tabItem {
          Label("tab_privacy", systemImage: "lock.shield").help("tab_privacy")
        }
      }.frame(width: 680, height: 620).modifier(Appearance())
    }
  }
}
struct Preferences: View {
  var body: some View {
    Form {
      AppearanceSettings()
      SystemPermissionSettings()
      LaunchAtLoginSetting()
    }.formStyle(.grouped).frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
struct MainView: View {
  @Environment(\.clipboardGlass) private var glass
  @ObservedObject var store: Store
  @FocusState var searching: Bool
  @AppStorage("aiEnabled") var aiEnabled = true
  @AppStorage("accentColor") private var accentKey = "indigo"
  @Environment(\.colorScheme) private var colorScheme
  @State var chatting = false
  @State private var selection = HistorySelection()
  @FocusState private var listFocused: Bool
  @State private var historyMatches = QuickSearchResults()
  var body: some View {
    let request = QuickSearchRequest(
      revision: store.historyRevision, filter: store.quickFilter, query: store.query)
    let visible = store.historyResults(for: request, search: historyMatches)
    let colors = ClipboardColors(scheme: colorScheme, onGlass: glass.liquid)
    let accent = Palette.color(accentKey)
    let searchingHistory = !request.query.isEmpty && !historyMatches.contains(request)
    let detail = store.selected.flatMap { store.historyItem($0) }.flatMap { clip in
      request.filter.permits(clip) && HistorySearch(request.query).matches(clip) ? clip : nil
    }
    ZStack {
      history(visible: visible, detail: detail, colors: colors, accent: accent,
              request: request, searchingHistory: searchingHistory)
        .disabled(store.showVault)
        .accessibilityHidden(store.showVault)

      if store.showVault {
        Rectangle().fill(.black.opacity(0.30))
        VaultView(store: store, incoming: nil, close: { store.showVault = false })
          .background(colors.panel, in: RoundedRectangle(cornerRadius: 18))
          .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(colors.border).allowsHitTesting(false) }
          .shadow(color: .black.opacity(0.24), radius: 22, y: 8)
          .modifier(ContentEntrance())
          .accessibilityAddTraits(.isModal)
      }
    }
    .sheet(item: $store.toolRequest) { request in
      ToolSheet(store: store, request: request).modifier(Appearance())
    }
    .sheet(item: $store.lockRequest) { CollectionLockSheet(store: store, request: $0) }
    .onDisappear { if store.unlockedFolder != nil { store.folder = nil } }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { note in
      if note.object as? NSWindow === store.keys.mainWindow, store.unlockedFolder != nil { store.folder = nil }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
      if store.unlockedFolder != nil { store.folder = nil }
    }
    .onChange(of: store.showVault) { _, shown in
      if shown { searching = false }
    }
  }

  private func history(
    visible: [Clip], detail: Clip?, colors: ClipboardColors, accent: Color,
    request: QuickSearchRequest, searchingHistory: Bool
  ) -> some View {
    let group = selection.ids.count > 1 ? visible.filter { selection.ids.contains($0.id) } : []
    return NavigationSplitView {
      HistorySidebar(store: store, adding: $store.creatingCollection, vault: $store.showVault)
    } content: {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(visible) { item in
              let selected = selection.ids.isEmpty ? store.selected == item.id : selection.ids.contains(item.id)
              HistoryListCard(item: item, selected: selected, accent: accent, colors: colors)
                .modifier(ContentEntrance())
                .padding(.horizontal, 12).padding(.vertical, 4)
                .contentShape(Rectangle())
                .onTapGesture {
                  listFocused = true
                  choose(item.id, modifiers: NSEvent.modifierFlags, visible: visible)
                }
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
                .accessibilityAction { choose(item.id, modifiers: [], visible: visible) }
                .contextMenu {
                  if selected && selection.ids.count > 1 {
                    batchButtons(visible)
                  } else {
                    Actions(store: store, item: item)
                  }
                }
                .clipboardDrag(item, group: selected ? group : [], store: store)
                .id(item.id)
            }
          }
        }
        .focusable().focusEffectDisabled().focused($listFocused)
        .onKeyPress { key in
          guard !visible.isEmpty else { return .ignored }
          if key.key == "a" && key.modifiers.contains(.command) {
            selection.ids = Set(visible.map(\.id))
            selection.anchor = visible.first?.id
            store.selected = visible.last?.id
          } else if key.key == .escape {
            selection = HistorySelection()
          } else if key.key == .upArrow || key.key == .downArrow {
            let current = visible.firstIndex { $0.id == store.selected }
            let index = min(visible.count - 1, max(0, (current ?? -1) + (key.key == .upArrow ? -1 : 1)))
            choose(visible[index].id, modifiers: key.modifiers.contains(.shift) ? .shift : [], visible: visible)
            proxy.scrollTo(visible[index].id)
          } else if selection.ids.count > 1 && key.modifiers.contains(.command) && key.key == "c" {
            transfer(visible, paste: false)
          } else if selection.ids.count > 1 && key.key == .return {
            transfer(visible, paste: true)
          } else { return .ignored }
          return .handled
        }
      }.id(request.filter)
        .onChange(of: request.filter) { selection = HistorySelection() }
        .onChange(of: request.query) { selection = HistorySelection() }
        .onChange(of: selection.ids.isEmpty || searchingHistory ? nil : request.revision) {
          guard !selection.ids.isEmpty, !searchingHistory else { return }
          selection.ids.formIntersection(visible.map(\.id))
          if !selection.ids.contains(store.selected ?? "") {
            store.selected = visible.first { selection.ids.contains($0.id) }?.id
          }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
          if selection.ids.count > 1 {
            HStack {
              Text("\(selection.ids.count)").monospacedDigit().bold()
              Spacer(minLength: 2)
              batchButtons(visible)
              Button {
                selection = HistorySelection()
              } label: { Image(systemName: "xmark") }.help("cancel")
            }.padding(9).background(.regularMaterial).tint(accent)
          }
        }
        .scrollContentBackground(.hidden)
        .navigationSplitViewColumnWidth(min: 270, ideal: 360)
        .overlay {
          if searchingHistory {
            ProgressView().controlSize(.small)
          } else if visible.isEmpty {
            ContentUnavailableView {
              Label(
                store.query.isEmpty
                  ? LocalizedStringKey("clipboard_empty_title")
                  : LocalizedStringKey("no_results_found"), systemImage: "tray")
            } description: {
              Text(
                store.query.isEmpty
                  ? LocalizedStringKey("clipboard_empty_subtitle")
                  : LocalizedStringKey("try_different_search"))
            }
          }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
          VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
              SyntaxField(
                query: $store.query, focused: $searching,
                sources: store.historySources,
                folders: store.library.orderedFolders)
                .padding(.top, 3)
              FilterMenu(types: $store.typeFilters, compact: true,
                         otherFilterActive: request.filter != QuickFilter()
                           || HistorySearch(request.query).hasFilters)
            }.padding(.horizontal, 12).padding(.vertical, 9)
            Divider().overlay(colors.border)
          }.background(colors.panel.opacity(glass.searchOpacity))
        }
        .onChange(of: store.focusSearch) { _, _ in
          if !store.showVault { searching = true }
        }
    } detail: {
      ZStack {
        GlassPane(reading: true).ignoresSafeArea()
        detailPane(detail)
      }
    }
    .task(id: request) {
      guard !request.query.isEmpty, !historyMatches.contains(request) else { return }
      let items = await request.results(in: store.filteredHistory(request.filter))
      guard !Task.isCancelled else { return }
      historyMatches.remember(items, for: request)
    }
    .toolbarBackground(glass.enabled || glass.scene != .none ? .hidden : .automatic, for: .windowToolbar)
    .background { WindowScenery().ignoresSafeArea() }
    .background(MainWindowReader(store: store, translucent: glass.enabled))
    .sheet(item: $store.itemRequest) { request in
      ItemSheet(store: store, request: request).modifier(Appearance())
    }
    .overlay(alignment: .bottom) {
      TransferBanner(center: store.transfers, store: store)
      if !store.recognizing.isEmpty { OCRProgress() }
      if let message = store.notice {
        Text(message).padding(10).background(.ultraThickMaterial, in: Capsule()).padding()
          .allowsHitTesting(false)
      }
    }
    .alert(
      "delete_item_title",
      isPresented: Binding(
        get: { store.deletion != nil }, set: { if !$0 { store.deletion = nil } }),
      presenting: store.deletion
    ) { item in
      Button("delete", role: .destructive) { store.deleteConfirmed(item) }
      Button("cancel", role: .cancel) {}
    } message: { _ in
      Text("delete_item_confirm")
    }
    .navigationTitle(
      store.folder.map(Library.display) ?? AppLanguage.text(Clip.title(store.filter))
    )
    .sheet(isPresented: $chatting) { Assistant(store: store, clip: nil, text: "") }
    .toolbar {
      if aiEnabled {
        Button("AI Chat", systemImage: "sparkles") { chatting = true }.help("AI Chat")
      }
      Toggle(isOn: $store.monitoring) {
        Label("Monitor", systemImage: store.monitoring ? "record.circle.fill" : "record.circle")
      }.help(
        LocalizedStringKey(store.monitoring ? "disable_clipboard_monitoring" : "enable_clipboard_monitoring"))
      SharingStatusButton(sharing: store.sharing)
      Button("Quick Paste", systemImage: "rectangle.stack") { store.quick() }.help("open_quick_panel")
    }
    .sheet(isPresented: $store.creatingCollection) {
      CollectionEditor(store: store)
    }
    .alert(
      "ClipFlow",
      isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })
    ) {
      if store.pastePermissionNeeded {
        Button("paste_permissions_open_settings") {
          store.message = nil
          AccessibilityAccess.request()
        }
      }
      Button("OK") { store.message = nil }
    } message: {
      Text(store.message ?? "")
    }
  }
  private func choose(_ id: String, modifiers: NSEvent.ModifierFlags, visible: [Clip]) {
    selection.choose(id, modifiers: modifiers, visible: visible, current: store.selected)
    store.selected = selection.ids.contains(id) ? id : visible.first { selection.ids.contains($0.id) }?.id
  }

  @ViewBuilder private func batchButtons(_ visible: [Clip]) -> some View {
    Button("copy", systemImage: "doc.on.doc") { transfer(visible, paste: false) }
    Button("paste_all", systemImage: "doc.on.clipboard") { transfer(visible, paste: true) }
      .buttonStyle(.borderedProminent)
    MixedPasteMenu(store: store, items: visible.filter { selection.ids.contains($0.id) })
  }

  private func transfer(_ visible: [Clip], paste: Bool) {
    let items = visible.filter { selection.ids.contains($0.id) }
    guard items.count == selection.ids.count else { return }
    if paste { store.reviewPaste(items) } else { store.transferSelection(items, paste: false) }
  }

  @ViewBuilder private func detailPane(_ detail: Clip?) -> some View {
    if let item = detail {
      Detail(store: store, item: item).id(item.id)
    } else {
      ContentUnavailableView {
        Label(
          store.monitoring
            ? LocalizedStringKey("select_item_to_view")
            : LocalizedStringKey("Clipboard monitoring is off"),
          systemImage: "clipboard")
      } description: {
        Text(store.keys.binding(.panel).title + " · " + AppLanguage.text("open_quick_panel"))
      } actions: {
        if !store.monitoring { Button("Enable Monitoring") { store.monitoring = true } }
      }
    }
  }
}
struct Detail: View {
  @Environment(\.clipboardGlass) private var glass
  @ObservedObject var store: Store
  let item: Clip
  @State var moving = false
  @AppStorage("aiEnabled") var aiEnabled = true
  @State var assistant = false
  @State var translating = false
  @StateObject private var note: NoteDraft
  @Environment(\.colorScheme) private var colorScheme

  init(store: Store, item: Clip) {
    self.store = store
    self.item = item
    _note = StateObject(wrappedValue: NoteDraft(item))
  }

  private var scrollsDetail: Bool {
    item.image != nil || item.linkURL != nil || item.kind == "file" || item.kind == "color"
  }

  var body: some View {
    VStack(spacing: 0) {
      // Keep actions outside the scroll view so all clip types have the same top edge.
      detailHeader.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 14)
      if scrollsDetail {
        ScrollView { clipDetail.padding(.horizontal, 20).padding(.bottom, 20) }
          .scrollContentBackground(.hidden)
      } else {
        clipDetail.padding(.horizontal, 20).padding(.bottom, 20)
      }
      Divider()
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Label("note", systemImage: "note.text").font(.headline)
          Spacer()
          Text("note_autosave").font(.caption).foregroundStyle(.secondary)
        }
        NoteTextArea(text: note.binding(store: store)).frame(height: 132)
        if note.failed {
          HStack {
            Text("clipboard_update_failed").foregroundStyle(.red)
            Button("refresh") { note.reload(store) }
          }
        }
      }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .onChange(of: item.note) { _, _ in note.acceptSavedNote(item) }
    .onDisappear { if !note.failed { note.flush(store) } }
    .sheet(isPresented: $translating) {
      TranslationView(source: item.content, store: store)
    }
  }

  @ViewBuilder private var detailTools: some View {
    DetailQuickActions(store: store, item: item) { translating = true }
      .labelStyle(.iconOnly)
    Button("Move to Vault", systemImage: "lock") {
      if note.flush(store) { moving = true }
    }.labelStyle(.iconOnly).help("Move to Vault").sheet(
      isPresented: $moving
    ) { VaultView(store: store, incoming: store.library.clips.first { $0.id == item.id }) }
    if aiEnabled {
      Button("Ask AI", systemImage: "sparkles") { assistant = true }.labelStyle(.iconOnly)
        .help("ask_ai")
        .sheet(isPresented: $assistant) {
          Assistant(
            store: store, clip: item, text: item.image == nil ? item.content : item.imageContext)
        }
    }
  }

  private var detailHeader: some View {
    HStack(spacing: 6) {
      ViewThatFits(in: .horizontal) {
        Label(item.typeLabel, systemImage: Clip.symbol(item.kind)).fixedSize()
        Image(systemName: Clip.symbol(item.kind)).help(item.typeLabel)
      }.font(.headline)
      Spacer(minLength: 0)
      Button { store.copy(item) } label: {
        ViewThatFits(in: .horizontal) {
          Text("Copy").fixedSize()
          Image(systemName: "doc.on.doc")
        }
      }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        .help("Copy").accessibilityLabel(Text("Copy"))
      HStack(spacing: 2) {
        detailTools.buttonStyle(ClipboardToolStyle())
        Menu {
          Actions(store: store, item: item)
        } label: {
          Label("clipboard_actions", systemImage: "ellipsis.circle")
        }
        .labelStyle(.iconOnly).fixedSize().help("clipboard_actions")
          .menuStyle(.borderlessButton).menuIndicator(.hidden)
          .frame(width: 27, height: 28)
      }.padding(.horizontal, 5).padding(.vertical, 2)
        .background { GlassControl() }
        .fixedSize()
    }
  }

  private var clipDetail: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let data = item.image, let image = NSImage(data: data) {
        Button {
          PictureWindow.show(item: item, store: store)
        } label: {
          Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 340)
        }.buttonStyle(.plain).help("preview")
        PreviewAddress(item: item).textSelection(.enabled)
        HStack {
          Button("preview", systemImage: "magnifyingglass") { PictureWindow.show(item: item, store: store) }
            .labelStyle(.iconOnly).help("preview")
          ClipShareButton(item: item).labelStyle(.iconOnly)
          if store.recognizing.contains(item.id) {
            ProgressView().controlSize(.small)
          } else {
            Button("extract_ocr", systemImage: "text.viewfinder") { store.recognize(item) }
              .labelStyle(.iconOnly).help("extract_ocr")
          }
          UploadButton(store: store, item: item)
        }
        if let text = item.ocrText {
          ScrollView {
            Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxHeight: 80).padding(6).background(
            .background.opacity(glass.insetOpacity), in: RoundedRectangle(cornerRadius: 8))
        }
      } else {
        if let link = item.linkURL {
          WebCard(store: store, item: item, url: link, expanded: true).id(item.content)
        }
        if item.kind == "file" {
          FileCard(item: item)
        }
        if let swatch = Swatch.parse(item.content) {
          HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8).fill(swatch.color).frame(width: 44, height: 34)
            Text(verbatim: swatch.name).font(.subheadline)
          }
        }
        ClipboardTextPreview(
          text: item.content, foreground: ClipboardColors(scheme: colorScheme).text)
          .frame(minHeight: scrollsDetail ? 156 : 60,
                 maxHeight: scrollsDetail ? 240 : .infinity)
          .padding(8)
          .background(.background.opacity(glass.insetOpacity), in: RoundedRectangle(cornerRadius: 10))
          .overlay {
            RoundedRectangle(cornerRadius: 10)
              .strokeBorder(ClipboardColors(scheme: colorScheme).border)
              .allowsHitTesting(false)
          }
        HStack(spacing: 10) {
          if item.kind != "file", item.kind != "color", item.plainCopy != nil {
            TextFormatMenu(store: store, item: item).fixedSize()
          }
          ClipShareButton(item: item).labelStyle(.iconOnly)
          FileUploadButton(store: store, item: item).labelStyle(.iconOnly)
          if let result = Calculator.evaluate(item.content) {
            CalculationResultLabel(result: result).textSelection(.enabled)
            Button("Copy result") { store.copy(Clip(content: result, kind: "text")) }
          }
        }
      }
      if item.image == nil && item.kind != "file" {
        ItemStats(value: item.content)
      }
      DetailMetadata(item: item)

    }
  }
}
private struct ClipboardTextPreview: NSViewRepresentable {
  let text: String
  let foreground: Color

  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSTextView.scrollableTextView()
    scroll.drawsBackground = false
    if let view = scroll.documentView as? NSTextView {
      view.isEditable = false
      view.isSelectable = true
      view.isRichText = false
      view.drawsBackground = false
      view.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    }
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let view = scroll.documentView as? NSTextView else { return }
    if view.string != text {
      view.string = text
      view.setSelectedRange(NSRange(location: 0, length: 0))
      scroll.contentView.scroll(to: .zero)
    }
    view.textColor = NSColor(foreground)
  }
}

class HorizontalScrollPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  weak var cardList: QuickScrollTarget.Anchor?
  weak var categoryList: QuickScrollTarget.Anchor?
  weak var calendarDays: QuickScrollTarget.Anchor?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .scrollWheel, scrollHorizontalList(with: event) {
      return
    }
    super.sendEvent(event)
  }

  private func scrollHorizontalList(with event: NSEvent) -> Bool {
    let horizontal = event.scrollingDeltaX
    let vertical = event.scrollingDeltaY
    let distance: CGFloat
    if event.hasPreciseScrollingDeltas {
      // Let AppKit handle horizontal trackpad gestures and their momentum.
      guard horizontal == 0 else { return false }
      distance = -vertical
    } else {
      let dominantDelta = abs(horizontal) >= abs(vertical) ? horizontal : vertical
      distance = -dominantDelta * 24
    }
    guard distance != 0 else { return false }
    let location = event.locationInWindow
    if event.window === self { return scrollList(by: distance, at: location) }
    let screenLocation = event.window?.convertPoint(toScreen: location) ?? location
    return scrollList(by: distance, at: convertPoint(fromScreen: screenLocation))
  }

  func scrollList(by distance: CGFloat, at location: NSPoint) -> Bool {
    let scrollView = [cardList, categoryList, calendarDays].compactMap { anchor -> NSScrollView? in
      guard let anchor, anchor.window === self, anchor.wheelEnabled else { return nil }
      return anchor.enclosingScrollView
    }.first { scrollView in
      let viewport = scrollView.contentView
      return viewport.bounds.contains(viewport.convert(location, from: nil))
    }
    guard let scrollView else { return false }
    let viewport = scrollView.contentView
    var proposed = viewport.bounds
    proposed.origin.x += distance
    let origin = viewport.constrainBoundsRect(proposed).origin
    guard origin.x != viewport.bounds.minX else { return false }
    viewport.scroll(to: NSPoint(x: origin.x, y: viewport.bounds.minY))
    scrollView.reflectScrolledClipView(viewport)
    return true
  }
}

final class PastePanel: HorizontalScrollPanel {
  var handle: ((NSEvent) -> Bool)?
  var onHide: (() -> Void)?
  var searchText = ""
  var presentedAt = Date.distantPast

  override func orderOut(_ sender: Any?) {
    super.orderOut(sender)
    handle = nil
    onHide?()
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true,
      handle?(event) == true
    {
      return
    }
    super.sendEvent(event)
  }

  override func resignKey() {
    super.resignKey()
    let grace = max(0, 0.45 - Date().timeIntervalSince(presentedAt))
    let presentation = presentedAt
    DispatchQueue.main.asyncAfter(deadline: .now() + grace) { [weak self] in
      self?.dismissAfterFocusLoss(presentedAt: presentation)
    }
  }
  private func dismissAfterFocusLoss(presentedAt presentation: Date) {
    guard presentedAt == presentation, isVisible, !isKeyWindow else { return }
    if NSEvent.pressedMouseButtons & 1 != 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
        self?.dismissAfterFocusLoss(presentedAt: presentation)
      }
    } else {
      orderOut(nil)
    }
  }

}

struct QuickView: View {
  @Environment(\.clipboardGlass) private var glass
  @ObservedObject var store: Store
  let register: (@escaping (NSEvent) -> Bool) -> Void
  let searchChanged: (String) -> Void
  let finish: (Clip?) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @AppStorage("accentColor") private var accentKey = "indigo"
  @FocusState private var searching: Bool
  @State private var removing: Clip?
  @State private var filter: QuickFilter
  @State private var search: String
  @State private var matches = QuickSearchResults()
  @State private var index = 0
  @State private var multiple = false
  @State private var batch = HistorySelection()
  @State private var keyboardScrollID: String?
  @State private var presented = false
  init(
    store: Store, register: @escaping (@escaping (NSEvent) -> Bool) -> Void,
    searchChanged: @escaping (String) -> Void = { _ in },
    finish: @escaping (Clip?) -> Void
  ) {
    self.store = store
    self.register = register
    self.searchChanged = searchChanged
    self.finish = finish
    _filter = State(initialValue: store.quickFilter)
    _search = State(initialValue: store.query)
  }

  private func boundedIndex(_ value: Int, count: Int) -> Int {
    max(0, min(count - 1, value))
  }

  private var request: QuickSearchRequest {
    QuickSearchRequest(revision: store.historyRevision, filter: filter, query: search)
  }
  private var results: [Clip] { store.historyResults(for: request, search: matches) }
  private func chooseQuick(_ item: Clip, in items: [Clip]) {
    let flags = NSEvent.modifierFlags
    guard multiple || flags.contains(.command) || flags.contains(.shift) else { finish(item); return }
    multiple = true
    batch.choose(item.id, modifiers: flags.contains(.shift) ? .shift : .command, visible: items, current: nil)
  }

  private func sendBatch(_ items: [Clip], paste: Bool) {
    let chosen = items.filter { batch.ids.contains($0.id) }
    if paste ? store.reviewPaste(chosen) : store.transferSelection(chosen, paste: false) { finish(nil) }
  }

  private func key(_ event: NSEvent) -> Bool {
    if removing != nil {
      if event.keyCode == 53 { removing = nil }
      return true
    }
    let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
    if flags == .command, event.keyCode == 0, !searching || (multiple && search.isEmpty) {
      multiple = true
      batch.ids = Set(results.map(\.id))
      batch.anchor = results.first?.id
      return true
    }
    if multiple && flags == .command && event.keyCode == 8 && !batch.ids.isEmpty {
      sendBatch(results, paste: false)
      return true
    }
    if flags == .command, let n = Int(event.charactersIgnoringModifiers ?? ""), (1...9).contains(n)
    {
      let items = results
      if items.count >= n { if multiple { chooseQuick(items[n - 1], in: items) } else { finish(items[n - 1]) } }
      return true
    }
    guard flags.isEmpty else { return false }
    switch event.keyCode {
    case 53:
      if multiple { multiple = false; batch = HistorySelection() } else { finish(nil) }
    case 49 where multiple && !searching:
      let items = results
      if items.indices.contains(index) { chooseQuick(items[index], in: items) }
    case 123, 124:
      if searching && !search.isEmpty { return false }
      searching = false
      let items = results
      let next = boundedIndex(index + (event.keyCode == 123 ? -1 : 1), count: items.count)
      if next != index, items.indices.contains(next) {
        index = next
        keyboardScrollID = items[next].id
      }
    case 36, 76:
      let items = results
      if multiple { sendBatch(items, paste: true); return true }
      if !items.isEmpty { finish(items[boundedIndex(index, count: items.count)]) }
    default: return false
    }
    return true
  }
  var body: some View {
    let input = request
    let items = results
    let selectedID = items.indices.contains(index) ? items[index].id : nil
    let group = items.filter { batch.ids.contains($0.id) }
    let shortcutItems = items.prefix(9)
    let searchingHistory = !input.query.isEmpty && !matches.contains(input)
    let colors = ClipboardColors(scheme: colorScheme, onGlass: glass.liquid)
    let accent = Palette.accent(accentKey)
    let shape = RoundedRectangle(cornerRadius: glass.enabled ? 26 : 20, style: .continuous)
    VStack(spacing: 0) {
      HStack(alignment: .top, spacing: 6) {
        QuickSections(store: store, filter: $filter, accent: accent)
          .padding(.top, 3)
        SyntaxField(
          query: $search, focused: $searching, sources: store.historySources,
          folders: store.library.orderedFolders, compact: true)
          .frame(minWidth: 140, idealWidth: 208, maxWidth: 220)
          .layoutPriority(1)
        FilterMenu(types: $filter.types, compact: true,
                   otherFilterActive: filter != QuickFilter() || HistorySearch(input.query).hasFilters)
        toolbarButton("multi_select", multiple ? "checkmark.circle.fill" : "checkmark.circle") {
          multiple.toggle()
          batch = HistorySelection()
          searching = false
        }
        if multiple {
          Text(String(group.count)).monospacedDigit().frame(height: 36)
          toolbarButton("copy_all", "doc.on.doc") { sendBatch(items, paste: false) }.disabled(group.isEmpty)
          toolbarButton("paste_all", "doc.on.clipboard") { sendBatch(items, paste: true) }.disabled(group.isEmpty)
          MixedPasteMenu(store: store, items: group) { finish(nil) }
        }
        toolbarButton("main_window", "macwindow") { store.showMain() }
        toolbarButton("close", "xmark") { finish(nil) }
      }.padding(.horizontal, 12).padding(.vertical, 10)
      Divider().overlay(colors.border).opacity(glass.enabled ? 0.32 : 1)
      let terms = HistorySearch(search).terms
      GeometryReader { row in
        ScrollViewReader { proxy in
          ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
              ForEach(items) { item in
                QuickCard(
                  store: store, item: item,
                  shortcut: shortcutItems.firstIndex { $0.id == item.id }.map { $0 + 1 },
                  selected: multiple ? batch.ids.contains(item.id) : selectedID == item.id,
                  group: batch.ids.contains(item.id) ? group : [], choose: { chooseQuick(item, in: items) },
                  accent: accent.background, terms: terms,
                  finish: finish, confirmRemoval: { removing = $0 }
                )
                .frame(height: max(0, row.size.height - 26))
                .id(item.id)
              }
            }.padding(.horizontal, 14).padding(.vertical, 13)
              .background { QuickScrollTarget(area: .cards) }
          }.id(input.filter)
            .scrollIndicators(.hidden)
            .overlay {
              if searchingHistory {
                ProgressView().controlSize(.small)
              } else if items.isEmpty {
                let filtered = !search.isEmpty || filter != QuickFilter()
                VStack(spacing: 6) {
                  Image(systemName: filtered ? "magnifyingglass" : "doc.on.clipboard")
                    .font(.largeTitle)
                  Text(filtered ? "no_matching_clips" : "clipboard_empty").font(.headline)
                  Text(filtered ? "try_different_search" : "copy_text_hint").font(.callout)
                }.foregroundStyle(colors.secondaryText)
              }
            }
            .onChange(of: keyboardScrollID) { _, id in
              if let id {
                withAnimation(reduceMotion ? nil : glass.animation) {
                  proxy.scrollTo(id)
                }
              }
            }
            .onChange(of: items.count) { _, count in
              index = boundedIndex(index, count: count)
            }
        }
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        WindowScenery(radius: glass.enabled ? 26 : 20)
        if !glass.enabled && glass.scene == .none { colors.panel }
      }
      .clipShape(shape)
      .overlay {
        shape.strokeBorder(glass.enabled ? AnyShapeStyle(glass.edge) : AnyShapeStyle(colors.border),
                           lineWidth: 1).allowsHitTesting(false)
      }
      .tint(accent.background)
      .disabled(removing != nil)
      .overlay {
        if let item = removing {
          VStack(spacing: 12) {
            Text("delete_item_title").font(.headline)
            Text("delete_item_confirm")
            HStack {
              Button("cancel") { removing = nil }
              Button("delete", role: .destructive) {
                store.deleteConfirmed(item)
                removing = nil
              }
            }
          }.padding(22).background(.thickMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
      }
      .overlay(alignment: .bottom) {
        TransferBanner(center: store.transfers, store: store)
        if !store.recognizing.isEmpty { OCRProgress() }
        if let notice = store.notice {
          Text(notice).padding(8).background(.thickMaterial, in: Capsule()).allowsHitTesting(false)
        }
      }
      .offset(y: presented || glass.motion == .off ? 0 : 8)
      .waterBounce(presented, enabled: glass.motion == .spring, amount: 0.024, anchor: .bottom)
      .padding(2)
      .onChange(of: input.filter) { batch = HistorySelection() }
      .onChange(of: search) { batch = HistorySelection() }
      .onChange(of: filter) { _, value in
        index = 0
        keyboardScrollID = nil
        store.applyQuickFilter(value)
      }
      .onChange(of: search) { _, value in searchChanged(value) }
      .onChange(of: store.query) { _, value in search = value }
      .task(id: input) {
        guard !input.query.isEmpty, !matches.contains(input) else { return }
        let items = await input.results(in: store.filteredHistory(input.filter))
        guard !Task.isCancelled else { return }
        matches.remember(items, for: input)
      }
      .onAppear {
        register(key)
        searching = true
        if reduceMotion { presented = true }
      }
      .task {
        await Task.yield()
        withAnimation(reduceMotion ? nil : glass.animation) { presented = true }
      }
  }

  private func toolbarButton(
    _ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.secondary)
        .frame(width: 36, height: 36)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).background { GlassControl() }.help(Text(title)).accessibilityLabel(Text(title))
  }
}

private struct OCRProgress: View {
  var body: some View {
    HStack(spacing: 8) {
      ProgressView().controlSize(.small)
      Text("ocr_running").font(.callout.weight(.medium))
    }.padding(.horizontal, 14).padding(.vertical, 9)
      .background(.regularMaterial, in: Capsule()).padding(12)
      .allowsHitTesting(false)
  }
}
