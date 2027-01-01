import SwiftUI

struct GrantStatus: View {
  @ObservedObject var service: MCPService
  @State private var reveal = false
  var body: some View {
    if let grant = service.grant, let path = Bundle.main.executablePath {
      HStack {
        Label("tool_access", systemImage: "timer")
        Text(grant.expires, style: .timer).monospacedDigit()
        Spacer()
        Button("tool_revoke", role: .destructive) { service.revoke() }
      }
      DisclosureGroup("tool_config", isExpanded: $reveal) {
        let config = ClipboardMCP.encode([
          "mcpServers": [
            "clipflow": [
              "command": path, "args": ["--mcp"],
              "env": ["CLIPFLOW_ACCESS_TOKEN": grant.token],
            ]
          ]
        ])
        VStack(alignment: .leading, spacing: 8) {
          Text("Claude Code / Cursor").bold()
          Text(verbatim: String(decoding: config, as: UTF8.self))
          Text("Codex · config.toml").bold()
          Text(
            verbatim:
              "[mcp_servers.clipflow]\ncommand = \(String(reflecting: path))\nargs = [\"--mcp\"]\n[mcp_servers.clipflow.env]\nCLIPFLOW_ACCESS_TOKEN = \"\(grant.token)\""
          )
        }.font(.caption.monospaced()).textSelection(.enabled).padding(8)
      }
    }
  }
}

struct ToolMenuActions: View {
  @ObservedObject var store: Store
  let items: [Clip]
  var finish: () -> Void = {}

  var body: some View {
    let available = !items.isEmpty && items.allSatisfy { store.publicItem($0.id) == $0 }
    if items.count == 2 && ClipboardSelection(items).attachments.isEmpty {
      Button("tool_diff", systemImage: "arrow.left.arrow.right") {
        finish()
        store.openTool(.diff, items: items)
      }
    }
    Button("tool_enqueue", systemImage: "text.badge.plus") {
      finish()
      store.enqueue(items)
    }.disabled(!available)
    Button("tool_template", systemImage: "text.badge.star") {
      finish()
      store.openTool(.template, items: items)
    }.disabled(!available)
    Button("tool_access", systemImage: "timer") {
      finish()
      store.openTool(.access, items: items)
    }.disabled(!available || !items.allSatisfy(MCPService.permitted))
  }
}

struct ToolSidebar: View {
  @ObservedObject var store: Store
  @ObservedObject var service: MCPService
  var body: some View {
    Section {
      ForEach(store.tools.searches) { preset in
        Button {
          store.useSearch(preset)
        } label: {
          Label(preset.name, systemImage: store.activeSmart == preset.id ? "checkmark.circle.fill" : "folder.badge.gearshape").lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).help(preset.body)
          .contextMenu {
            Button("edit_clipboard") { store.openTool(.smart, preset: preset) }
            Button("delete", role: .destructive) {
              store.savePreset(preset, smart: true, remove: true)
            }
          }
      }
      Button("tool_save_search", systemImage: "plus") { store.openTool(.smart) }.buttonStyle(.plain)
    } header: {
      Text("tool_smart")
    }
    Section {
      Button("tool_template", systemImage: "text.badge.star") { store.openTool(.template) }
        .buttonStyle(.plain)
      Button {
        store.openTool(.queue)
      } label: {
        HStack {
          Label("tool_queue", systemImage: "list.number")
          if !store.queue.ids.isEmpty { Text(store.queue.progress).monospacedDigit() }
        }
      }.buttonStyle(.plain)
      if service.grant != nil {
        Button("tool_access", systemImage: "timer") { store.openTool(.access) }.buttonStyle(.plain)
      }
    }
  }
}

struct QueueBar: View {
  @ObservedObject var store: Store
  var collapse: () -> Void = {}
  var body: some View {
    let queue = store.queue
    if !queue.ids.isEmpty {
      HStack(spacing: 8) {
        Button {
          if store.toolRequest?.action != .queue { store.openTool(.queue) }
        } label: {
          Label(queue.progress, systemImage: "list.number").monospacedDigit()
        }.help("tool_queue")
        if let id = queue.current, let clip = store.historyItem(id) {
          if let bytes = clip.image, let image = NSImage(data: bytes) {
            Image(nsImage: image).resizable().scaledToFit().frame(width: 27, height: 21)
          }
          Text(verbatim: String(clip.content.prefix(100))).lineLimit(1).truncationMode(.middle)
        } else {
          Text("tool_finished").foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        Button {
          store.queue.back()
        } label: {
          Image(systemName: "backward.end")
        }
        .disabled(queue.index == 0).help("tool_previous")
        Button {
          if let id = queue.current { store.queue.advance(id) }
        } label: {
          Image(systemName: "forward.end")
        }.disabled(queue.current == nil).help("tool_skip")
        Button {
          store.queue.move(queue.index, by: 1)
        } label: {
          Image(systemName: "arrow.up.arrow.down")
        }.disabled(queue.index + 1 >= queue.ids.count).help("tool_swap")
        let target = store.pasteTarget
        if let name = target?.localizedName {
          Text(verbatim: "→ " + name).lineLimit(1).frame(maxWidth: 90)
        }
        Button("tool_next") {
          guard target?.processIdentifier == store.pasteTarget?.processIdentifier else { return }
          collapse()
          store.pasteNext(to: target)
        }
        .buttonStyle(.borderedProminent).disabled(queue.current == nil)
        Button {
          store.queue = ClipQueue()
        } label: {
          Image(systemName: "xmark")
        }.help("clear")
      }.font(.caption).buttonStyle(.plain).padding(.horizontal, 8).padding(.vertical, 4)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
    }
  }
}

struct ToolSheet: View {
  @ObservedObject var store: Store
  let request: ToolRequest
  @Environment(\.dismiss) private var dismiss
  @State private var preset: ClipPreset
  @State private var error = false
  @State private var person = ""
  @State private var address = ""
  @State private var confirmDelete = false
  @State private var selected = Set<String>()
  @State private var picking = false

  init(store: Store, request: ToolRequest) {
    self.store = store
    self.request = request
    let smart = request.action == .smart
    _preset = State(
      initialValue: request.preset
        ?? (smart
          ? ClipPreset(body: store.query)
          : store.tools.templates.first
            ?? ClipPreset(body: "{name} · {date}\n{address}\n{clipboard}")))
    _selected = State(initialValue: Set(request.ids))
  }

  var body: some View {
    let group = request.ids.compactMap(store.historyItem)
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(LocalizedStringKey(title)).font(.title2.bold())
        Spacer()
        Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Divider()
      if group.count != request.ids.count && request.action != .queue {
        Text("tool_missing").foregroundStyle(.orange)
      } else {
        switch request.action {
        case .queue: queue
        case .smart: smart
        case .diff: ComparisonView(items: group, store: store)
        case .access: AccessView(store: store, service: store.mcp, items: group)
        case .template: template
        }
      }
      if error { Text("tool_save_error").foregroundStyle(.red) }
    }.padding(20).frame(width: 580)
  }

  private var title: String {
    switch request.action {
    case .queue: return "tool_queue"
    case .smart: return "tool_smart"
    case .template: return "tool_template"
    case .diff: return "tool_diff"
    case .access: return "tool_access"
    }
  }

  private var queue: some View {
    VStack {
      if store.queue.ids.isEmpty {
        Text("tool_empty_queue").foregroundStyle(.secondary)
      } else {
        QueueBar(store: store) { dismiss() }
        List(Array(store.queue.ids.enumerated()), id: \.element) { i, id in
          if let clip = store.historyItem(id) {
            HStack {
              Image(
                systemName: i < store.queue.index
                  ? "checkmark"
                  : (i == store.queue.index ? "arrow.right.circle.fill" : Clip.symbol(clip.kind)))
              Text(verbatim: String(clip.content.prefix(140))).lineLimit(1)
              Spacer()
              Button {
                store.queue.move(i, by: -1)
              } label: {
                Image(systemName: "arrow.up")
              }
              .disabled(i <= store.queue.index)
              Button {
                store.queue.move(i, by: 1)
              } label: {
                Image(systemName: "arrow.down")
              }
              .disabled(i < store.queue.index || i + 1 >= store.queue.ids.count)
              Button {
                store.queue.remove(id)
              } label: {
                Image(systemName: "minus.circle")
              }
            }.buttonStyle(.borderless)
          }
        }.frame(height: min(260, CGFloat(store.queue.ids.count * 33 + 24)))
      }
    }
  }

  private var smart: some View {
    VStack(alignment: .leading, spacing: 12) {
      TextField("tool_name", text: $preset.name)
      TextField("search_in_clipboard", text: $preset.body)
      Text(verbatim: "type:url host:github.com   ·   app:Safari   ·   is:pinned   ·   has:ocr")
        .font(.caption.monospaced()).foregroundStyle(.secondary)
      let search = HistorySearch(preset.body)
      let matches = store.publicLibrary.clips.lazy.filter(search.matches)
      List(Array(matches.prefix(8))) { item in
        Text(verbatim: String(item.content.prefix(120))).lineLimit(1)
      }.frame(height: 180)
      HStack {
        Spacer()
        Button("save") {
          guard store.savePreset(preset, smart: true) else {
            error = true
            return
          }
          store.useSearch(preset)
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(preset.cleaned == nil)
      }
    }
  }

  private var template: some View {
    let items = store.publicLibrary.clips.filter { selected.contains($0.id) && $0.kind != "file" }
    let output = DynamicReply.render(preset.body, name: person, address: address, items: items)
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Menu("tool_template") {
          Button("tool_new") {
            preset = ClipPreset()
            error = false
          }
          ForEach(store.tools.templates) { saved in
            Button(saved.name) {
              preset = saved
              error = false
            }
          }
        }.fixedSize()
        TextField("tool_name", text: $preset.name)
        Button("save") { error = !store.savePreset(preset, smart: false) }.disabled(
          preset.cleaned == nil)
        Button("delete", role: .destructive) { confirmDelete = true }
          .disabled(!store.tools.templates.contains { $0.id == preset.id })
          .confirmationDialog("delete", isPresented: $confirmDelete) {
            Button("delete", role: .destructive) {
              error = !store.savePreset(preset, smart: false, remove: true)
              preset = ClipPreset()
            }
          }
      }
      TextEditor(text: $preset.body).font(.body.monospaced()).frame(height: 88)
        .border(.secondary.opacity(0.35))
      HStack {
        ForEach(DynamicReply.tokens, id: \.self) { token in
          Button {
            preset.body += token
          } label: {
            Text(verbatim: token)
          }
        }
      }.controlSize(.small)
      HStack {
        if preset.body.contains("{name}") { TextField("tool_person", text: $person) }
        if preset.body.contains("{address}") { TextField("tool_address", text: $address) }
      }
      HStack {
        Button {
          picking.toggle()
        } label: {
          Label("tool_inputs", systemImage: "paperclip")
        }.popover(isPresented: $picking) {
          List(store.publicLibrary.clips.filter { $0.kind != "file" }) { clip in
            Toggle(
              isOn: Binding(
                get: { selected.contains(clip.id) },
                set: {
                  if $0 { selected.insert(clip.id) } else { selected.remove(clip.id) }
                })
            ) {
              HStack {
                if let data = clip.image, let image = NSImage(data: data) {
                  Image(nsImage: image).resizable().scaledToFit().frame(width: 52, height: 34)
                }
                Text(verbatim: String(clip.content.prefix(100))).lineLimit(1)
              }
            }
          }.frame(width: 390, height: 260)
        }
        Text(String(items.count))
        Spacer()
        Button("review_paste") {
          guard let output else { return }
          let target = store.pasteTarget
          dismiss()
          store.pasteReview?.close()
          let review = PasteReview(store: store, items: output, target: target, sources: items)
          store.pasteReview = review
          review.present()
        }.buttonStyle(.borderedProminent).disabled(output == nil)
      }
      if let output {
        ScrollView {
          VStack(alignment: .leading) {
            ForEach(output) { item in
              if let data = item.image, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit().frame(height: 64)
              } else {
                Text(verbatim: item.content).textSelection(.enabled)
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: 100)
      } else {
        Text("tool_fill").font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

struct ComparisonView: View {
  let items: [Clip]
  let store: Store
  @State private var reversed = false
  @State private var normalize = true
  @State private var diff: ClipComparison?
  @State private var loading = true
  var body: some View {
    VStack(alignment: .leading) {
      HStack {
        Toggle("tool_json", isOn: $normalize)
        Button {
          reversed.toggle()
        } label: {
          Image(systemName: "arrow.left.arrow.right")
        }.help("tool_swap")
        Spacer()
        if let diff, !loading, !diff.changes.isEmpty {
          Button("tool_changes") { store.copy(Clip(content: diff.changes, kind: "text")) }
        }
      }
      if items.count == 2 {
        let a = items[reversed ? 0 : 1]
        let b = items[reversed ? 1 : 0]
        HStack {
          Text(verbatim: "− " + a.source + " " + a.date.formatted()).foregroundStyle(.red)
          Text(verbatim: "+ " + b.source + " " + b.date.formatted()).foregroundStyle(.green)
        }.font(.caption)
        if loading {
          ProgressView()
        } else if let diff {
          if diff.changes.isEmpty { Text("tool_same").foregroundStyle(.secondary) }
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
              ForEach(diff.lines.indices, id: \.self) { index in
                let line = diff.lines[index]
                Text(verbatim: line.mark + " " + line.value).font(.body.monospaced())
                  .fixedSize(horizontal: false, vertical: true)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.vertical, 2)
                  .background(
                    line.mark == "-"
                      ? Color.red.opacity(0.09)
                      : line.mark == "+" ? Color.green.opacity(0.09) : Color.clear
                  )
                  .foregroundStyle(
                    line.mark == "-" ? Color.red : line.mark == "+" ? .green : .primary
                  )
                  .textSelection(.enabled)
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 300)
        } else {
          Text("tool_diff_limit")
        }
      }
    }.task(id: items.map(\.content) + [String(reversed), String(normalize)]) {
      guard items.count == 2 else { return }
      loading = true
      let left = items[reversed ? 0 : 1].content
      let right = items[reversed ? 1 : 0].content
      let json = normalize
      let comparison = await Task.detached { ClipComparison(left, right, normalize: json) }.value
      guard !Task.isCancelled else { return }
      diff = comparison
      loading = false
    }
  }
}

struct AccessView: View {
  let store: Store
  @ObservedObject var service: MCPService
  let items: [Clip]
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("tool_access_hint").font(.callout)
      let current = service.grant?.items ?? items
      ScrollView {
        VStack(alignment: .leading, spacing: 6) {
          ForEach(current) { item in
            Text(verbatim: item.content).frame(maxWidth: .infinity, alignment: .leading)
            Divider()
          }
        }
      }.frame(height: 150)
      if service.grant != nil {
        GrantStatus(service: service)
      } else if !items.isEmpty {
        Button("tool_allow") { service.grantTemporary(items, store: store) }
          .buttonStyle(.borderedProminent)
      }
      if service.failed { Text("mcp_failed").foregroundStyle(.red) }
    }
  }
}
