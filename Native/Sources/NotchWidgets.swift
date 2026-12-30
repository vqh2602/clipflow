import SwiftUI

enum WidgetTab: String, CaseIterable, Codable {
  case clipboard, music, timer, calendar, notes
  var icon: String {
    switch self {
    case .clipboard: return "clipboard"
    case .music: return "music.note"
    case .timer: return "timer"
    case .calendar: return "calendar"
    case .notes: return "note.text"
    }
  }
}
struct NotchConfig: Codable {
  var tabs = Set(WidgetTab.allCases)
  var hover = true, collapse = true, wave = true, island = false
  var work = 25, rest = 5
  var display: String?
  var selectedDisplays: Set<String>?
}
struct NotchEntry: Identifiable, Codable {
  var id = UUID()
  let text: String
  var date = Date()
  var checked = false
  var color = "#3E7EFF"
}
struct Countdown {
  enum Mode: String, CaseIterable { case focus, reminder, rest, custom }
  var mode = Mode.focus
  var total = 1500
  var remaining = 1500
  var deadline: Date?
  var progress: Double { total > 0 ? min(1, max(0, 1 - Double(remaining) / Double(total))) : 0 }
  mutating func configure(_ newMode: Mode, options: NotchConfig, custom: Int? = nil) {
    mode = newMode
    switch mode {
    case .focus: total = 60 * options.work
    case .reminder: total = 600
    case .rest: total = 60 * options.rest
    case .custom: total = 60 * max(1, min(120, custom ?? total / 60))
    }
    remaining = total
    deadline = nil
  }
  mutating func adjust(minutes: Int, now: Date = Date()) {
    let running = deadline != nil
    tick(now: now)
    total = 60 * max(1, min(180, Int((Double(remaining) / 60).rounded()) + minutes))
    remaining = total
    deadline = running ? now.addingTimeInterval(Double(total)) : nil
  }
  mutating func toggle(now: Date = Date()) {
    if deadline == nil {
      if remaining == 0 { remaining = total }
      deadline = now.addingTimeInterval(Double(remaining))
    } else {
      tick(now: now)
      deadline = nil
    }
  }
  mutating func tick(now: Date = Date()) {
    guard let deadline else { return }
    remaining = max(0, Int(ceil(deadline.timeIntervalSince(now))))
    if remaining == 0 { self.deadline = nil }
  }
  var clock: String { String(format: "%02d:%02d", remaining / 60, remaining % 60) }
}
struct NotchWidgets: View {
  @ObservedObject var model: Notch
  let store: Store
  let display: String
  private var screen: NSScreen? { model.screen(for: display) }
  private var expanded: Bool { model.expanded && model.activeDisplay == display }
  private var backgroundScheme: ColorScheme {
    guard let swatch = Swatch.parse(background) else { return .dark }
    return swatch.r * 0.2126 + swatch.g * 0.7152 + swatch.b * 0.0722 > 166 ? .light : .dark
  }
  private var physicalNotchWidth: CGFloat { model.physicalNotchWidth(on: screen) }
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("notchBackground") private var background = "#000000"
  @AppStorage("themeMode") private var theme = "system"
  @AppStorage("accentColor") private var accentKey = "indigo"
  @State var input = ""
  @State var date = Date()
  @State var color = "#3E7EFF"

  var body: some View {
    let compact = model.collapsedSize(on: screen)
    let full = model.expandedSize(on: screen)
    let reveal = NotchReveal(size: expanded ? full : compact, island: model.config.island)
    GeometryReader { viewport in
      ZStack(alignment: .top) {
        if expanded {
          expandedContent.frame(width: full.width, height: full.height)
            .transition(.opacity)
        } else {
          collapsedContent.frame(width: compact.width, height: compact.height)
            .transition(.opacity)
        }
      }
      .frame(width: full.width, height: full.height, alignment: .top)
      .background(Swatch.parse(background)?.color ?? .black)
      .environment(\.colorScheme, backgroundScheme)
      .mask(reveal)
      .contentShape(reveal)
      .position(x: viewport.size.width / 2, y: full.height / 2)
    }
    .onChange(of: theme) { _, value in model.updateAppearance(value) }
    .onChange(of: model.showsMusicSummary) { _, _ in model.layout() }
    .onChange(of: model.showsTimerSummary) { _, _ in model.layout() }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
    ) { _ in model.layout() }
  }

  private var expandedContent: some View {
    let accent = Palette.accent(accentKey)
    return VStack(spacing: 10) {
      HStack(spacing: 10) {
        HStack(spacing: 3) {
          ForEach(WidgetTab.allCases.filter { model.config.tabs.contains($0) }, id: \.self) { tab in
            let title = LocalizedStringKey("notch_" + tab.rawValue)
            Button {
              withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                model.tab = tab
                input = ""
              }
            } label: {
              Image(systemName: tab.icon)
                .font(.system(size: 13, weight: .semibold)).frame(width: 36, height: 27)
                .foregroundStyle(
                  model.tab == tab ? accent.foreground : ClipboardColors(scheme: backgroundScheme).secondaryText)
                .background(
                  model.tab == tab ? accent.background : .clear,
                  in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .help(Text(title)).accessibilityLabel(Text(title))
            .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
          }
        }.padding(3).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 11))
        Text(LocalizedStringKey("notch_" + model.tab.rawValue)).font(.subheadline.bold())
          .lineLimit(1)
        Spacer(minLength: 0)
        Button {
          model.expand(false)
        } label: {
          Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold))
            .frame(width: 32, height: 32).background(.primary.opacity(0.08), in: Circle())
            .contentShape(Rectangle())
        }.iconHint("notch_collapse_panel")
      }.buttonStyle(.plain)

      Group {
        switch model.tab {
        case .clipboard:
          NotchClipboard(store: store, paste: { item in
            let target = store.pasteTarget
            model.expand(false)
            store.paste(item, to: target)
          })
        case .music: NotchMediaView(model: model)
        case .timer: timer
        case .calendar, .notes: entries
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .id(model.tab)
      .transition(.opacity)
    }
    .padding(.horizontal, 16).padding(.top, model.inset(on: screen) + 9).padding(.bottom, 14)
  }

  private var collapsedContent: some View {
    Button {
      model.expand(true, on: display)
    } label: {
      HStack(spacing: 0) {
        if model.showsMusicSummary || model.showsTimerSummary {
          Group {
            if model.showsMusicSummary {
              if model.config.wave && !reduceMotion {
                Waveform(color: Palette.color(accentKey))
              } else {
                Image(systemName: "music.note").foregroundStyle(Palette.color(accentKey))
              }
            }
          }.frame(maxWidth: .infinity)
          if physicalNotchWidth > 0 {
            Spacer().frame(width: physicalNotchWidth)
          }
          Group {
            if model.showsTimerSummary {
              Text(model.countdown.clock).monospacedDigit()
            } else {
              Image(systemName: "chevron.down")
            }
          }.frame(maxWidth: .infinity)
        } else if physicalNotchWidth == 0 {
          Image(systemName: "chevron.down")
        }
      }
      .font(.system(size: 12, weight: .semibold))
      .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
    }.buttonStyle(.plain)
      .foregroundStyle(backgroundScheme == .dark ? .white : .black)
      .iconHint("notch_expand_panel")
  }
  var timer: some View {
    VStack {
      Picker(
        "Mode",
        selection: Binding(
          get: { model.countdown.mode },
          set: { model.countdown.configure($0, options: model.config) })
      ) {
        ForEach(Countdown.Mode.allCases, id: \.self) {
          Text(LocalizedStringKey("notch_" + $0.rawValue)).tag($0)
        }
      }.pickerStyle(.segmented).labelsHidden()
      ZStack {
        Circle().stroke(.gray.opacity(0.3), lineWidth: 6)
        Circle().trim(from: 0, to: model.countdown.progress).stroke(
          Palette.color(accentKey), style: StrokeStyle(lineWidth: 6, lineCap: .round)
        ).rotationEffect(.degrees(-90))
        Text(model.countdown.clock).font(.title.monospacedDigit())
      }.frame(height: 100)
      HStack {
        Button {
          model.countdown.adjust(minutes: -1)
        } label: {
          Image(systemName: "minus.circle.fill")
        }.iconHint("notch_subtract_minute")
        Button(
          model.countdown.deadline == nil
            ? LocalizedStringKey("start_btn") : LocalizedStringKey("Pause")
        ) { model.countdown.toggle() }
        .buttonStyle(.borderedProminent)
        Button {
          model.countdown.adjust(minutes: 1)
        } label: {
          Image(systemName: "plus.circle.fill")
        }.iconHint("notch_add_minute")
        Button("notch_reset") {
          model.countdown.deadline = nil
          model.countdown.remaining = model.countdown.total
        }
      }
    }
  }
  var entries: some View {
    let calendar = model.tab == .calendar
    let rows =
      calendar
      ? model.events.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }.sorted {
        $0.date < $1.date
      } : model.notes.sorted { $0.checked && !$1.checked }
    return VStack {
      if calendar {
        NotchDays(date: $date, events: model.events)
      }
      HStack {
        TextField(calendar ? "notch_event" : "notch_note", text: $input).onSubmit { add(calendar) }
        if calendar {
          DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
            .labelsHidden().datePickerStyle(.field)
        }
        Picker("Color", selection: $color) {
          ForEach(["#3E7EFF", "#FF675C", "#62D692", "#FEC94A"], id: \.self) { hex in
            Text("●").foregroundStyle(Swatch.parse(hex)!.color).tag(hex)
          }
        }.labelsHidden().frame(width: 55).help("image_editor_choose_color")
        Button("Add") { add(calendar) }
      }
      ScrollView {
        ForEach(rows) { entry in
          HStack {
            let statusAction = LocalizedStringKey(
              calendar
                ? (entry.checked ? "notch_mark_incomplete" : "notch_mark_complete")
                : (entry.checked ? "unpin" : "pin"))
            Button {
              if calendar, let i = model.events.firstIndex(where: { $0.id == entry.id }) {
                model.events[i].checked.toggle()
              }
              if !calendar, let i = model.notes.firstIndex(where: { $0.id == entry.id }) {
                model.notes[i].checked.toggle()
              }
            } label: {
              Image(
                systemName: calendar
                  ? (entry.checked ? "checkmark.circle.fill" : "circle")
                  : (entry.checked ? "pin.fill" : "pin")
              ).foregroundStyle(Swatch.parse(entry.color)?.color ?? Palette.color(accentKey))
            }.iconHint(statusAction)
            if calendar { Text(entry.date, style: .time).font(.caption) }
            Text(entry.text).strikethrough(calendar && entry.checked).lineLimit(2).textSelection(
              .enabled)
            Spacer()
            if !calendar {
              Button {
                let target = store.pasteTarget
                model.expand(false)
                store.paste(Clip(content: entry.text, kind: "text"), to: target)
              } label: {
                Image(systemName: "doc.on.doc")
              }.iconHint("copy_and_paste")
            }
            Button {
              if calendar {
                model.events.removeAll { $0.id == entry.id }
              } else {
                model.notes.removeAll { $0.id == entry.id }
              }
            } label: {
              Image(systemName: "trash")
            }.iconHint(LocalizedStringKey(calendar ? "notch_delete_event" : "notch_delete_note"))
          }.buttonStyle(.plain).padding(5).modifier(ContentEntrance())
        }
      }
    }
  }
  func add(_ calendar: Bool) {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    if calendar {
      model.events.append(NotchEntry(text: text, date: date, color: color))
    } else {
      model.notes.insert(NotchEntry(text: text, color: color), at: 0)
    }
    input = ""
  }
}
struct NotchReveal: Shape {
  var size: CGSize
  let island: Bool

  var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { AnimatablePair(size.width, size.height) }
    set { size = CGSize(width: newValue.first, height: newValue.second) }
  }

  func path(in rect: CGRect) -> Path {
    let top: CGFloat = island ? 22 : 0
    let bottom: CGFloat = island ? 22 : 16
    return UnevenRoundedRectangle(
      topLeadingRadius: top, bottomLeadingRadius: bottom,
      bottomTrailingRadius: bottom, topTrailingRadius: top
    ).path(in: CGRect(x: rect.midX - size.width / 2, y: rect.minY,
                      width: size.width, height: size.height))
  }
}

struct Waveform: View {
  let color: Color
  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 24)) { context in
      HStack(spacing: 2) {
        ForEach(0..<3, id: \.self) { i in
          Capsule().fill(color).frame(
            width: 2, height: 7 + 4 * sin(context.date.timeIntervalSince1970 * 6 + Double(i)))
        }
      }
    }
  }
}
struct NotchPreferences: View {
  @ObservedObject var model: Notch
  @AppStorage("notch") var enabled = true
  @State private var displays = NSScreen.screens
  var body: some View {
    Form {
      Toggle("Touch Notch", isOn: $enabled).onChange(of: enabled) { _, on in
        model.show(on)
        model.store?.keys.setNotch(on)
      }
      Picker("notch_display", selection: $model.config.display) {
        Text("notch_display_auto").tag(nil as String?)
        Text("notch_display_all").tag(Optional("all"))
        Text("notch_display_selected").tag(Optional("selected"))
      }
      if model.config.display == "selected" {
        ForEach(displays, id: \.notchDisplayID) { screen in
          let id = screen.notchDisplayID
          Toggle(isOn: Binding(
            get: { model.config.selectedDisplays?.contains(id) ?? false },
            set: { enabled in
              var ids = model.config.selectedDisplays ?? []
              if enabled { ids.insert(id) } else { ids.remove(id) }
              model.config.selectedDisplays = ids
            }
          )) { Text(verbatim: screen.localizedName) }
        }
        if !displays.contains(where: { model.config.selectedDisplays?.contains($0.notchDisplayID) == true }) {
          Text("notch_display_disconnected").font(.caption).foregroundStyle(.secondary)
        }
      }
      Toggle("Dynamic Island", isOn: $model.config.island)
      Toggle("Expand on hover", isOn: $model.config.hover)
      Toggle("Auto collapse", isOn: $model.config.collapse)
      Toggle("Music waveform", isOn: $model.config.wave)
      Section("Widgets") {
        ForEach(WidgetTab.allCases, id: \.self) { tab in
          Toggle(
            LocalizedStringKey("notch_" + tab.rawValue),
            isOn: Binding(
              get: { model.config.tabs.contains(tab) },
              set: { on in
                if on {
                  model.config.tabs.insert(tab)
                } else if model.config.tabs.count > 1 {
                  model.config.tabs.remove(tab)
                }
              }))
        }
      }
      Stepper("Focus: \(model.config.work) minutes", value: $model.config.work, in: 1...120)
      Stepper("Break: \(model.config.rest) minutes", value: $model.config.rest, in: 1...120)
    }.formStyle(.grouped)
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
        displays = NSScreen.screens
      }
  }
}

struct NotchDays: View {
  @Binding var date: Date
  let events: [NotchEntry]
  @Environment(\.colorScheme) private var scheme
  @AppStorage("accentColor") private var accentKey = "indigo"

  static func days(around today: Date, calendar: Calendar = .current) -> [Date] {
    (-15...15).compactMap {
      calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: today))
    }
  }

  var body: some View {
    let accent = Palette.accent(accentKey)
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: .now)
    let selectedDay = calendar.startOfDay(for: date)
    let days = Self.days(around: today)
    ScrollViewReader { proxy in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          ForEach(days, id: \.self) { day in
            let selected = day == selectedDay
            let event = events.first { calendar.isDate($0.date, inSameDayAs: day) && !$0.checked }
            Button {
              let time = calendar.dateComponents([.hour, .minute], from: date)
              date = calendar.date(
                bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day) ?? day
            } label: {
              VStack(spacing: 1) {
                Text(day, format: .dateTime.weekday(.abbreviated)).font(.caption2)
                Text(day, format: .dateTime.day()).font(.callout.bold())
                Circle().fill(event.flatMap { Swatch.parse($0.color)?.color } ?? .clear)
                  .frame(width: 4, height: 4)
              }
              .foregroundStyle(selected ? accent.foreground : ClipboardColors(scheme: scheme).text)
              .frame(width: 57).padding(.vertical, 4)
              .background(
                selected ? accent.background : Color.primary.opacity(0.09),
                in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(Text(day, format: .dateTime.weekday(.wide).day().month(.wide)))
          }
        }
        .background(QuickScrollTarget(area: .calendarDays))
      }
      .onAppear { proxy.scrollTo(days.contains(selectedDay) ? selectedDay : today, anchor: .center) }
    }
  }
}
