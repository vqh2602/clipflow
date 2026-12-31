import SwiftUI

@MainActor final class NoteDraft: ObservableObject {
  @Published var value: String
  @Published private(set) var failed = false
  private var original: Clip
  private var work: Task<Void, Never>?
  init(_ item: Clip) {
    original = item
    value = item.note
  }

  func binding(store: Store) -> Binding<String> {
    Binding(get: { self.value }, set: { self.change($0, store: store) })
  }

  func acceptSavedNote(_ item: Clip) {
    guard item.id == original.id, item.note != original.note,
      value.trimmingCharacters(in: .whitespacesAndNewlines) == original.note
    else { return }
    original = item
    value = item.note
    failed = false
  }

  func change(_ new: String, store: Store) {
    work?.cancel()
    value = new
    work = Task { [weak self, weak store] in
      do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
      if let store { self?.flush(store) }
    }
  }
  @discardableResult func flush(_ store: Store) -> Bool {
    work?.cancel()
    work = nil
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed != original.note else {
      failed = false
      return true
    }
    guard store.saveEdit(original, note: trimmed) else {
      failed = true
      return false
    }
    original.note = trimmed
    failed = false
    return true
  }

  func reload(_ store: Store) {
    guard let current = store.library.clips.first(where: { $0.id == original.id }) else { return }
    work?.cancel()
    work = nil
    original = current
    value = current.note
    failed = false
  }

}

struct NoteTextArea: View {
  @Environment(\.clipboardGlass) private var glass
  @Binding var text: String
  var autofocus = false
  @Environment(\.colorScheme) private var scheme
  @FocusState private var focused: Bool

  var body: some View {
    let colors = ClipboardColors(scheme: scheme)
    let shape = RoundedRectangle(cornerRadius: 8)
    TextEditor(text: $text)
      .font(.body)
      .foregroundStyle(colors.text)
      .scrollContentBackground(.hidden)
      .disableAutocorrection(true)
      .focused($focused)
      .onAppear { if autofocus { focused = true } }
      .padding(6)
      .background(colors.card.opacity(glass.insetOpacity), in: shape)
      .overlay { shape.strokeBorder(colors.border).allowsHitTesting(false) }
      .overlay(alignment: .topLeading) {
        if text.isEmpty {
          Text("type_note_placeholder").foregroundStyle(colors.secondaryText)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .accessibilityLabel(Text("note"))
  }
}

struct NoteEditor: View {
  let store: Store
  let item: Clip
  let title: LocalizedStringKey
  @StateObject private var note: NoteDraft
  @Environment(\.dismiss) var dismiss
  init(store: Store, item: Clip) {
    self.store = store
    self.item = item
    title = item.note.isEmpty ? "add_note" : "edit_note"
    _note = StateObject(wrappedValue: NoteDraft(item))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label(title, systemImage: "note.text").font(.title2.bold())
      NoteTextArea(text: note.binding(store: store), autofocus: true)
        .frame(minHeight: 240, idealHeight: 260, maxHeight: 340)
      if note.failed { Text("clipboard_update_failed").foregroundStyle(.red) }
      HStack {
        Text("note_autosave").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("delete", role: .destructive) { note.change("", store: store) }.disabled(
          note.value.isEmpty)
        if note.failed {
          Button("refresh") { note.reload(store) }
          Button("cancel") { dismiss() }
        }
        Button("Done") { if note.flush(store) { dismiss() } }
      }
    }.padding(20).frame(width: 560)
      .onChange(of: item.note) { _, _ in note.acceptSavedNote(item) }
      .interactiveDismissDisabled(note.failed)
      .onDisappear { if !note.failed { note.flush(store) } }
  }
}
