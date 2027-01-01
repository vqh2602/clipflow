import SwiftUI

struct SavedChat: Codable, Identifiable {
  var id = UUID()
  var name = ""
  var pinned = false
  var turns = [ModelTurn]()
  var pages = [UUID: AgentPage]()
  var contextID: String?
  var activeIDs: [String]?
  var title: String {
    if !name.isEmpty { return name }
    let text =
      turns.first(where: { $0.role == "command" || $0.role == "user" })?.text
      ?? AppLanguage.text("ai_recent_conversation")
    return String(text.prefix(48)) + (text.count > 48 ? "…" : "")
  }
  mutating func trim(now: Date) {
    let cutoff = now.addingTimeInterval(-7 * 86400)
    turns = Array(turns.filter { $0.timestamp > cutoff && !$0.text.isEmpty }.suffix(24))
    let ids = Set(turns.map(\.id))
    pages = pages.filter { ids.contains($0.key) }
    if let activeIDs {
      let retained = Set(pages.values.flatMap(\.ids))
      if !retained.isSuperset(of: activeIDs) { self.activeIDs = [] }
    }
  }
}
struct ChatBook: Codable {
  var current = SavedChat()
  var saved = [SavedChat]()
  mutating func switchTo(_ next: SavedChat = SavedChat()) {
    saved.removeAll { $0.id == next.id || $0.id == current.id }
    if !current.turns.isEmpty { saved.insert(current, at: 0) }
    saved.sort { $0.pinned && !$1.pinned }
    saved = Array(saved.prefix(20))
    current = next
  }
  static func read(_ url: URL, now: Date = Date()) throws -> ChatBook {
    guard FileManager.default.fileExists(atPath: url.path) else { return ChatBook() }
    var value = try PropertyListDecoder().decode(ChatBook.self, from: Data(contentsOf: url))
    value.current.trim(now: now)
    return value
  }
  func write(_ url: URL, now: Date = Date()) throws {
    var value = self
    value.current.trim(now: now)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try PropertyListEncoder().encode(value).write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
}
extension Conversation {
  func loadBook(_ store: Store, selected: Clip?) {
    guard !loaded else { return }
    loaded = true
    if let selected, !selected.agentEligible { return }
    do {
      book = try ChatBook.read(store.chatFile)
      bookURL = store.chatFile
      if let selected, book.current.contextID != selected.id {
        book.switchTo(SavedChat(contextID: selected.id))
      }
      restoreCurrent(store)
      persist()
    } catch { failure = error.localizedDescription }
  }
  func persist() {
    guard let bookURL, !busy else { return }
    book.current.turns = turns
    book.current.pages = pages
    book.current.activeIDs = activeIDs
    do { try book.write(bookURL) } catch { failure = error.localizedDescription }
  }
  func restoreCurrent(_ store: Store) {
    failure = ""
    pending = nil
    pages = book.current.pages
    turns = book.current.turns
    activeIDs = book.current.activeIDs ?? turns.reversed().compactMap { pages[$0.id]?.ids }.first ?? []
    if let id = book.current.contextID,
      !store.publicLibrary.clips.contains(where: { $0.id == id && $0.agentEligible })
    {
      book.current.contextID = nil
    }
  }
  func switchChat(_ store: Store, to next: SavedChat = SavedChat(), discard: Bool = false) {
    guard !busy, pending == nil else { return }
    persist()
    if discard { book.current = SavedChat() }
    book.switchTo(next)
    restoreCurrent(store)
    persist()
  }
}

struct ChatHistory: View {
  @ObservedObject var chat: Conversation
  @ObservedObject var store: Store
  @Environment(\.dismiss) var dismiss
  @State private var editing: UUID?
  @State private var title = ""
  @State private var deleting: UUID?
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("ai_conversation_history").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }
      }
      Text("ai_history_subtitle").foregroundStyle(.secondary)
      List(chat.book.saved) { session in
        HStack {
          if session.pinned { Image(systemName: "pin.fill").foregroundStyle(.orange) }
          Button {
            chat.switchChat(store, to: session)
            dismiss()
          } label: {
            VStack(alignment: .leading) {
              Text(session.title).lineLimit(1)
              if let date = session.turns.last?.timestamp {
                Text(date.formatted()).font(.caption).foregroundStyle(.secondary)
              }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Menu {
            Button(session.pinned ? LocalizedStringKey("unpin") : LocalizedStringKey("pin")) {
              if let i = chat.book.saved.firstIndex(where: { $0.id == session.id }) {
                chat.book.saved[i].pinned.toggle()
                chat.book.saved.sort { $0.pinned && !$1.pinned }
                chat.persist()
              }
            }
            Button("rename") {
              title = session.title
              editing = session.id
            }
            Button("delete", role: .destructive) { deleting = session.id }
          } label: {
            Image(systemName: "ellipsis.circle")
          }.fixedSize().iconHint("ai_conversation_options")
        }.padding(.vertical, 5)
      }.overlay {
        if chat.book.saved.isEmpty { Text("no_results_found").foregroundStyle(.secondary) }
      }
      Button("ai_new_conversation") {
        chat.switchChat(store)
        dismiss()
      }
    }.padding().frame(width: 480, height: 400)
      .alert(
        "ai_rename_dialog_title",
        isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
        presenting: editing
      ) { id in
        TextField("rename", text: $title)
        Button("save") {
          if let i = chat.book.saved.firstIndex(where: { $0.id == id }) {
            chat.book.saved[i].name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            chat.persist()
          }
        }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button("cancel", role: .cancel) {}
      }
      .confirmationDialog(
        "delete_cannot_undo",
        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
        titleVisibility: .visible, presenting: deleting
      ) { id in
        Button("delete", role: .destructive) {
          chat.book.saved.removeAll { $0.id == id }
          chat.persist()
        }
      }
  }
}

struct ContextChooser: View {
  @ObservedObject var store: Store
  let choose: (Clip) -> Void
  @Environment(\.dismiss) var dismiss
  @State private var query = ""
  @State private var types = Set<String>()
  var body: some View {
    let parsed = HistorySearch(query)
    let items = store.publicLibrary.clips.filter {
      (types.isEmpty || types.contains($0.kind)) && parsed.matches($0) && $0.agentEligible
    }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("ai_choose_context_title").font(.headline)
        Spacer()
        Button("cancel") { dismiss() }
      }
      HStack {
        TextField("search_history_placeholder", text: $query)
        FilterMenu(types: $types)
      }
      List(items) { item in
        Button {
          choose(item)
        } label: {
          HistoryCard(item: item)
        }.buttonStyle(.plain)
      }.overlay { if items.isEmpty { Text("ai_no_context_items").foregroundStyle(.secondary) } }
    }.padding().frame(width: 530, height: 440)
  }
}
