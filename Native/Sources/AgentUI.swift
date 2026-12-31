import SwiftUI

extension Conversation {
  func display(_ session: AgentSession, question: String) {
    failure = ""
    activeIDs = session.active
    turns.append(ModelTurn(role: "command", text: question))
    if let page = session.page {
      let text = AppLanguage.text(page.total == 0 ? "ai_result_empty" : page.title)
        .replacingOccurrences(of: "@count", with: String(page.total))
      let result = ModelTurn(role: "results", text: text)
      pages[result.id] = page
      turns.append(result)
    }
    if let receipt = session.receipt { turns.append(ModelTurn(role: "receipt", text: receipt)) }
    if let reason = session.failure { failure = AppLanguage.text(reason) }
    pending = session.plan
  }
  func decide(_ approved: Bool, store: Store) {
    guard let plan = pending else { return }
    pending = nil
    guard approved else { return }
    guard plan.commit(store) else {
      failure = AppLanguage.text("ai_error_generic")
      return
    }
    if plan.delete {
      let ids = Set(plan.items.map(\.id))
      activeIDs.removeAll { ids.contains($0) }
      for (id, page) in pages where !ids.isDisjoint(with: page.ids) {
        pages[id] = AgentPage(
          ids: page.ids.filter { !ids.contains($0) }, title: page.title, grid: page.grid,
          total: page.total, extracted: page.extracted)
      }
    }
    turns.append(ModelTurn(role: "receipt", text: plan.message(receipt: true)))
  }
}

struct AgentPreview: View {
  let plan: AgentPlan
  let decide: (Bool) -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("ai_confirm_action_title", systemImage: plan.delete ? "trash" : "checklist").font(
        .title2.bold())
      Text(plan.message(receipt: false))
      List(plan.items) { item in HistoryCard(item: item) }
      HStack {
        Spacer()
        Button("cancel") { decide(false) }.keyboardShortcut(.cancelAction)
        Button(
          plan.delete ? LocalizedStringKey("delete") : LocalizedStringKey("confirm"),
          role: plan.delete ? .destructive : nil
        ) { decide(true) }
        .buttonStyle(.borderedProminent).tint(plan.delete ? Color.red : Color.accentColor)
      }
    }.padding(20).frame(width: 540, height: 410)
  }
}
struct AgentResults: View {
  let page: AgentPage
  @ObservedObject var store: Store
  @ObservedObject var chat: Conversation
  @State private var notice = ""
  @State private var clear: Task<Void, Never>?
  var body: some View {
    let items = page.ids.compactMap { id in
      store.publicLibrary.clips.first { $0.id == id && $0.agentEligible }
    }
    ScrollView {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible()), count: page.grid ? 3 : 1), spacing: 8
      ) {
        ForEach(items) { item in
          VStack(spacing: 4) {
            if page.extracted == true {
              ForEach(AgentEvidence.links(item), id: \.self) { link in
                HStack {
                  Text(verbatim: link).textSelection(.enabled).frame(
                    maxWidth: .infinity, alignment: .leading)
                  action("doc.on.doc", "copy") { copy(Clip(content: link, kind: "url")) }
                }
              }
            }
            Button {
              copy(item)
            } label: {
              if page.grid, let bytes = item.image, let image = NSImage(data: bytes) {
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity).frame(
                  height: 104)
              } else {
                HistoryCard(item: item)
              }
            }.buttonStyle(.plain).help("copy")
            HStack(spacing: 6) {
              action("doc.on.doc", "copy") { copy(item) }
              action("arrow.right.square", "copy_and_paste") {
                store.paste(item, to: store.pasteTarget)
                if let failure = store.message { show(failure) }
              }
              action(item.pinned ? "pin.fill" : "pin", item.pinned ? "unpin" : "pin") {
                apply(item, pin: !item.pinned)
              }
              Menu {
                ForEach(store.publicLibrary.folders.sorted(), id: \.self) { folder in
                  Button(Library.display(folder)) { apply(item, folder: folder) }.disabled(
                    item.folders.contains(folder))
                }
              } label: {
                Image(systemName: "folder.badge.plus").frame(width: 22, height: 24)
              }
              .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
              .iconHint("add_to_collection")
              .disabled(store.publicLibrary.folders.isEmpty)
              action("trash", "delete") {
                chat.pending = AgentPlan(items: [item], pin: nil, delete: true, folder: nil)
              }
            }.disabled(chat.busy)
          }.padding(6).background(.background, in: RoundedRectangle(cornerRadius: 8))
        }
      }
    }.frame(
      height: items.isEmpty
        ? 0 : page.grid ? items.count > 3 ? 308 : 152 : CGFloat(min(3, items.count)) * 126)
    if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.secondary) }
    if page.total > page.ids.count {
      Text("ai_result_show_more").font(.caption).foregroundStyle(.secondary)
    }
  }
  func action(_ icon: String, _ key: String, _ run: @escaping () -> Void) -> some View {
    Button(action: run) {
      Image(systemName: icon).frame(width: 22, height: 24).contentShape(Rectangle())
    }
    .buttonStyle(.plain).help(LocalizedStringKey(key)).accessibilityLabel(LocalizedStringKey(key))
  }
  func show(_ value: String) {
    clear?.cancel()
    notice = value
    clear = Task {
      try? await Task.sleep(for: .seconds(2))
      if !Task.isCancelled { notice = "" }
    }
  }
  func copy(_ item: Clip) {
    guard item.kind != "image" || item.image != nil else {
      show(AppLanguage.text("ai_error_generic"))
      return
    }
    store.copy(item)
    show(AppLanguage.text("copied"))
  }
  func apply(_ item: Clip, pin: Bool? = nil, folder: String? = nil) {
    let plan = AgentPlan(items: [item], pin: pin, delete: false, folder: folder)
    show(plan.commit(store) ? plan.message(receipt: true) : AppLanguage.text("ai_error_generic"))
  }
}
