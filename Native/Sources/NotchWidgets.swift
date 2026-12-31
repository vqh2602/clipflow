import SwiftUI

enum WidgetTab: String, CaseIterable, Codable {
  case clipboard, music, timer, calendar, notes, ai, share, translate
  var icon: String {
    switch self {
    case .clipboard: return "clipboard"
    case .music: return "music.note"
    case .timer: return "timer"
    case .calendar: return "calendar"
    case .notes: return "note.text"
    case .ai: return "sparkles"
    case .translate: return "character.bubble"
    case .share: return "icloud.and.arrow.up"
    }
  }
}
struct NotchConfig: Codable {
  var tabs = Set(WidgetTab.allCases)
  var widgetVersion: Int? = 4

  mutating func migrateWidgets() {
    if widgetVersion == nil {
      tabs.insert(.ai)
    }
    if (widgetVersion ?? 0) < 3 {
      tabs.insert(.share)
    }
    if (widgetVersion ?? 0) < 4 {
      tabs.insert(.translate)
      widgetVersion = 4
    }
  }

  func visibleTabs(aiEnabled: Bool) -> [WidgetTab] {
    let available = WidgetTab.allCases.filter { tabs.contains($0) && ($0 != .ai || aiEnabled) }
    return available.isEmpty ? [.clipboard] : available
  }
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
  @discardableResult mutating func tick(now: Date = Date()) -> Bool {
    guard let deadline else { return false }
    remaining = max(0, Int(ceil(deadline.timeIntervalSince(now))))
    if remaining == 0 { self.deadline = nil }
    return remaining == 0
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
  @Environment(\.clipboardGlass) private var appearance
  @AppStorage("notchGlass") private var glass = false
  @AppStorage("notchTransparency") private var transparency = 72.0
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.colorSchemeContrast) private var contrast
  @AppStorage("notchBackground") private var background = "#000000"
  @AppStorage("themeMode") private var theme = "system"
  @AppStorage("accentColor") private var accentKey = "indigo"
  @AppStorage("aiEnabled") private var aiEnabled = true
  @State private var previousTab: WidgetTab?
  @State private var noteDraft = ""
  @State private var eventDraft = ""
  @State private var addedEntry: UUID?
  @State var date = Date()
  @State var color = "#3E7EFF"

  var body: some View {
    let compact = model.collapsedSize(on: screen)
    let full = model.expandedSize(on: screen)
    let reveal = NotchReveal(size: expanded ? full : compact, island: model.config.island, compactHeight: compact.height)
    GeometryReader { viewport in
      ZStack(alignment: .top) {
        if expanded {
          expandedContent.frame(width: full.width, height: full.height)
            .disabled(model.timerFinished).accessibilityHidden(model.timerFinished)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -10)))
        } else {
          collapsedContent.frame(width: compact.width, height: compact.height)
            .onDrop(of: model.config.tabs.contains(.share) ? ["public.file-url"] : [],
                    isTargeted: Binding(get: { false }, set: { inside in
                      if inside && model.config.tabs.contains(.share) {
                        model.tab = .share
                        model.expand(true, on: display)
                      }
                    })) { _ in false }
            .transition(.opacity)
        }
      }
      .frame(width: full.width, height: full.height, alignment: .top)
      .background {
        let base = Swatch.parse(background)?.color ?? .black
        let amount = NotchGlassTint.strength(expanded: expanded, enabled: glass,
          transparency: transparency, reduceTransparency: opaque, contrast: contrast)
        if amount > 0 {
          ZStack {
            if #available(macOS 26.0, *) {
              Color.clear.glassEffect(.regular.tint(base.opacity(0.18)), in: reveal)
            } else {
              reveal.fill(.ultraThinMaterial)
            }
            reveal.fill(Palette.color(accentKey).opacity(0.10 * amount))
            reveal.stroke(GlassStyle().edge, lineWidth: 2)
            NotchGlassTint(base: base, amount: amount)
          }.allowsHitTesting(false).transition(.identity)
        } else { base.transition(.identity) }
        if expanded && appearance.scene != .none {
          AmbientBackdrop(notch: true)
            .mask(LinearGradient(colors: [.clear, .white.opacity(0.6), .white],
                                 startPoint: .top, endPoint: .bottom))
        }
      }
      .overlay {
        if !reduceMotion {
          reveal.stroke(
            LinearGradient(colors: [.clear, Palette.color(accentKey).opacity(0.38), .white.opacity(0.28)],
                           startPoint: .top, endPoint: .bottom), lineWidth: 1.6)
            .opacity(expanded ? 1 : 0)
            .allowsHitTesting(false)
        }
      }
      .overlay {
        if expanded && model.timerFinished {
          NotchAlarm(mode: model.countdown.mode, total: model.countdown.total,
                     accent: Palette.color(accentKey), dismiss: { model.dismissAlarm() },
                     restart: { model.dismissAlarm(restart: true) })
            .padding(.top, model.inset(on: screen))
            .transition(reduceMotion ? .opacity : .scale(scale: 0.88, anchor: .top).combined(with: .opacity))
        }
      }
      .animation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.18), value: model.timerFinished)
      .environment(\.colorScheme, backgroundScheme)
      .mask(reveal)
      .waterBounce(expanded, enabled: appearance.motion == .spring, amount: 0.035, anchor: .top)
      .contentShape(reveal)
      .position(x: viewport.size.width / 2, y: full.height / 2)
    }
    .onChange(of: aiEnabled) { _, enabled in
      if !enabled {
        model.quickChat.reset()
        if model.tab == .ai { model.tab = model.config.visibleTabs(aiEnabled: false).first ?? .clipboard }
      }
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
    let tabs = model.config.visibleTabs(aiEnabled: aiEnabled)
    let selected = tabs.contains(model.tab) ? model.tab : (tabs.first ?? .clipboard)
    return VStack(spacing: 10) {
      HStack(spacing: 10) {
        HStack(spacing: 3) {
          ForEach(tabs, id: \.self) { tab in
            let title = LocalizedStringKey("notch_" + tab.rawValue)
            Button {
              if tab == .ai { model.quickChat.focusRequested = true }
              guard selected != tab else { return }
              previousTab = selected
              withAnimation(reduceMotion ? nil : appearance.animation) {
                model.tab = tab
              }
            } label: {
              Image(systemName: tab.icon)
                .font(.system(size: 13, weight: .semibold)).frame(width: 36, height: 27)
                .foregroundStyle(
                  selected == tab ? accent.foreground : ClipboardColors(scheme: backgroundScheme).secondaryText)
                .scaleEffect(selected == tab && !reduceMotion ? 1.08 : 1)
                .contentShape(Rectangle())
            }
            .onDrop(of: tab == .share ? ["public.file-url"] : [],
                    isTargeted: Binding(get: { false }, set: { inside in
                      if inside && tab == .share && selected != tab {
                        previousTab = selected
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.32)) { model.tab = tab }
                      }
                    })) { _ in false }
            .help(Text(title)).accessibilityLabel(Text(title))
            .accessibilityAddTraits(selected == tab ? .isSelected : [])
          }
        }
        .background(alignment: .leading) {
          if let index = tabs.firstIndex(of: selected) {
            let origin = previousTab.flatMap { tabs.firstIndex(of: $0) } ?? index
            LiquidSelection(position: CGFloat(index), origin: CGFloat(origin),
                            destination: CGFloat(index), color: accent.background)
          }
        }
        .padding(3).background(.primary.opacity(0.08), in: Capsule())
        Text(LocalizedStringKey("notch_" + selected.rawValue)).font(.subheadline.bold())
          .lineLimit(1)
        Spacer(minLength: 0)
        Button {
          model.expand(false)
        } label: {
          Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold))
            .frame(width: 32, height: 32).background(.primary.opacity(0.08), in: Circle())
            .contentShape(Rectangle())
        }.iconHint("notch_collapse_panel")
      }.buttonStyle(NotchPress())

      Group {
        switch selected {
        case .clipboard:
          NotchClipboard(store: store, paste: { item in
            let target = store.pasteTarget
            model.expand(false)
            if let item { store.paste(item, to: target) }
          }, menuTracking: { model.clipboardMenuOpen = $0 })
        case .music: NotchMediaView(model: model)
        case .timer: timer
        case .calendar, .notes: entries
        case .translate: NotchTranslation(session: model.translator, store: store)
        case .share: NotchTransfers(center: store.transfers, store: store)
        case .ai: NotchChat(store: store, chat: model.quickChat)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .id(selected)
      .transition(reduceMotion ? .identity : .asymmetric(
        insertion: .opacity.combined(with: .offset(y: 9)),
        removal: .opacity.combined(with: .offset(y: -5))))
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
              if model.timerFinished {
                Image(systemName: "bell.badge.fill").foregroundStyle(.orange)
                  .symbolEffect(.pulse, isActive: !reduceMotion).accessibilityLabel(Text("timer_finished"))
              } else { Text(model.countdown.clock).monospacedDigit() }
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
      NotchTimerDial(timer: model.countdown, accent: Palette.color(accentKey), reduceMotion: reduceMotion)
        .id(model.countdown.mode)
        .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.9)))
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: model.countdown.mode)
      HStack {
        Button {
          model.countdown.adjust(minutes: -1)
        } label: {
          Image(systemName: "minus.circle.fill")
        }.buttonStyle(NotchPress()).iconHint("notch_subtract_minute")
        Button(
          model.countdown.deadline == nil
            ? LocalizedStringKey("start_btn") : LocalizedStringKey("Pause")
        ) { model.toggleCountdown() }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: model.countdown.deadline != nil)
        Button {
          model.countdown.adjust(minutes: 1)
        } label: {
          Image(systemName: "plus.circle.fill")
        }.buttonStyle(NotchPress()).iconHint("notch_add_minute")
        Button("notch_reset") {
          model.countdown.deadline = nil
          model.countdown.remaining = model.countdown.total
        }
      }.modifier(NotchCascade(delay: 0.07))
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
        TextField(calendar ? "notch_event" : "notch_note", text: calendar ? $eventDraft : $noteDraft).onSubmit { add(calendar) }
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
      .modifier(NotchCascade(delay: calendar ? 0.04 : 0))
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, entry in
              entryRow(entry, calendar: calendar)
                .id(entry.id)
                .transition(reduceMotion ? .identity : .asymmetric(
                  insertion: .opacity.combined(with: .offset(x: -12)),
                  removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .leading))))
                .modifier(NotchCascade(delay: Double(min(index, 4)) * 0.035))
            }
          }
          .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.1), value: rows.map(\.id))
        }
        .overlay {
          if rows.isEmpty {
            VStack(spacing: 6) {
              Image(systemName: calendar ? "calendar" : "square.and.pencil")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Palette.color(accentKey))
                .accessibilityHidden(true)
              Text(calendar ? "notch_no_events" : "notch_no_notes")
                .font(.callout).foregroundStyle(.secondary)
            }
            .modifier(NotchCascade(delay: 0.08))
            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.94)))
            .allowsHitTesting(false)
          }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.19), value: rows.isEmpty)
        .onChange(of: addedEntry) { _, id in
          guard let id, rows.contains(where: { $0.id == id }) else { return }
          withAnimation(reduceMotion ? nil : .smooth(duration: 0.27)) {
            proxy.scrollTo(id, anchor: .center)
          }
        }
      }
    }
  }

  private func entryRow(_ entry: NotchEntry, calendar: Bool) -> some View {
    let tint = Swatch.parse(entry.color)?.color ?? Palette.color(accentKey)
    return HStack {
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
        ).foregroundStyle(tint)
          .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
          .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.2), value: entry.checked)
      }.iconHint(statusAction)
      if calendar { Text(entry.date, style: .time).font(.caption) }
      Text(entry.text).strikethrough(calendar && entry.checked).lineLimit(2).textSelection(
        .enabled)
        .opacity(calendar && entry.checked ? 0.52 : 1)
        .animation(reduceMotion ? nil : .smooth(duration: 0.23), value: entry.checked)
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
    }.buttonStyle(NotchPress())
      .modifier(EntrySurface(color: tint, highlighted: !calendar && entry.checked))
  }

  func add(_ calendar: Bool) {
    let text = (calendar ? eventDraft : noteDraft).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    let entry = NotchEntry(text: text, date: calendar ? date : .now, color: color)
    if calendar {
      model.events.append(entry)
      eventDraft = ""
    } else {
      model.notes.insert(entry, at: 0)
      noteDraft = ""
    }
    addedEntry = entry.id
  }
}
private struct TimerScale: Shape {
  var reveal: CGFloat
  var animatableData: CGFloat {
    get { reveal }
    set { reveal = newValue }
  }

  func path(in rect: CGRect) -> Path {
    var path = Path()
    let radius = min(rect.width, rect.height) / 2
    for i in 0..<60 {
      let fraction = min(1, max(0, reveal * 64 - CGFloat(i)))
      guard fraction > 0 else { break }
      let angle = CGFloat(i) * .pi / 30
      let length: CGFloat = i.isMultiple(of: 5) ? 5 : 2
      func point(_ r: CGFloat) -> CGPoint {
        CGPoint(x: rect.midX + sin(angle) * r, y: rect.midY - cos(angle) * r)
      }
      path.move(to: point(radius - length))
      path.addLine(to: point(radius - length + length * fraction))
    }
    return path
  }
}

struct NotchTimerDial: View {
  let timer: Countdown
  let accent: Color
  let reduceMotion: Bool
  @State private var entered = false

  var body: some View {
    let ready = entered || reduceMotion
    let progress = ready ? timer.progress : 0
    let sweep = Animation.timingCurve(0.24, 0.67, 0.22, 1, duration: 0.64)
    ZStack {
      Circle().fill(RadialGradient(colors: [accent.opacity(0.03), accent.opacity(0.15)],
                                   center: .center, startRadius: 18, endRadius: 49))
      TimerScale(reveal: ready ? 1 : 0)
        .stroke(accent.opacity(0.78), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        .animation(reduceMotion ? nil : sweep, value: entered)
      ZStack {
        Circle().stroke(.primary.opacity(0.10), lineWidth: 4)
        Circle().trim(from: 0, to: progress)
          .stroke(AngularGradient(colors: [accent.opacity(0.55), accent, accent.opacity(0.92)],
                                  center: .center), style: StrokeStyle(lineWidth: 4, lineCap: .round))
          .rotationEffect(.degrees(-90))
        Circle().fill(accent).frame(width: 7, height: 7)
          .overlay(Circle().fill(.white.opacity(0.8)).padding(2))
          .shadow(color: accent.opacity(0.7), radius: 4)
          .offset(y: -41)
          .rotationEffect(.degrees(360 * progress))
      }
      .frame(width: 82, height: 82)
      .animation(reduceMotion ? nil : .smooth(duration: 0.38), value: timer.progress)
      .animation(reduceMotion ? nil : sweep, value: entered)
      if !reduceMotion {
        Circle().trim(from: 0, to: 0.14)
          .stroke(AngularGradient(colors: [.clear, accent, .white], center: .center,
                                  startAngle: .zero, endAngle: .degrees(50)),
                  style: StrokeStyle(lineWidth: 3, lineCap: .round))
          .frame(width: 82, height: 82)
          .rotationEffect(.degrees(entered ? 220 : -140))
          .opacity(entered ? 0 : 1)
          .animation(sweep, value: entered)
      }
      Text(timer.clock)
        .font(.system(size: 21, weight: .semibold, design: .rounded).monospacedDigit())
        .lineLimit(1).minimumScaleFactor(0.72).frame(width: 74)
        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(timer.remaining)))
        .animation(reduceMotion ? nil : .smooth(duration: 0.23), value: timer.remaining)
        .scaleEffect(ready ? 1 : 0.82)
        .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.22), value: entered)
    }
    .frame(width: 100, height: 100)
    .scaleEffect(ready ? 1 : 0.76)
    .animation(reduceMotion ? nil : .spring(duration: 0.43, bounce: 0.14), value: entered)
    .onAppear { entered = true }
    .accessibilityElement(children: .combine)
  }
}

private struct NotchCascade: ViewModifier {
  let delay: Double
  @State private var entered = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let ready = entered || reduceMotion
    content
      .opacity(ready ? 1 : 0)
      .offset(y: ready ? 0 : 10)
      .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.13).delay(delay), value: entered)
      .onAppear { entered = true }
  }
}

private struct EntrySurface: ViewModifier {
  let color: Color
  let highlighted: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hovered = false
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    content
      .padding(.horizontal, 9).padding(.vertical, 6)
      .background {
        shape.fill(.primary.opacity(hovered ? 0.12 : 0.06))
        shape.fill(color.opacity(highlighted ? 0.15 : 0))
        shape.strokeBorder(color.opacity(highlighted ? 0.4 : 0.10))
      }
      .onHover { hovered = $0 }
      .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovered)
      .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: highlighted)
  }
}

struct NotchGlassTint: View {
  static func strength(expanded: Bool, enabled: Bool, transparency: Double,
                       reduceTransparency: Bool, contrast: ColorSchemeContrast) -> Double {
    guard expanded, enabled, !reduceTransparency, contrast != .increased else { return 0 }
    return min(1, max(0, transparency / 100))
  }

  let base: Color
  let amount: Double

  var body: some View {
    LinearGradient(stops: [
      .init(color: base, location: 0),
      .init(color: base, location: 0.50),
      .init(color: base.opacity(1 - amount * 0.12), location: 0.68),
      .init(color: base.opacity(1 - amount * 0.54), location: 0.88),
      .init(color: base.opacity(1 - amount * 0.82), location: 1),
    ], startPoint: .top, endPoint: .bottom)
  }
}

struct NotchReveal: Shape {
  var size: CGSize
  let island: Bool
  var compactHeight: CGFloat = 26

  var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { AnimatablePair(size.width, size.height) }
    set { size = CGSize(width: newValue.first, height: newValue.second) }
  }

  func path(in rect: CGRect) -> Path {
    let w = size.width, h = size.height
    guard w > 0, h > 0 else { return Path() }
    let progress = min(1, max(0, (h - compactHeight) / max(1, rect.height - compactHeight)))
    // The centre leads the corners. Both rest states have a level lower edge.
    let tension = 4 * progress * (1 - progress)
    let drop = min(24 * tension, h * 0.18)
    let radius = min(w / 2, (h - drop) / 2, (island ? 22 : 16) + 26 * tension)
    let top = island ? radius : 0
    let left = rect.midX - w / 2, right = rect.midX + w / 2
    let y = rect.minY, bottom = y + h, shoulder = bottom - drop
    let span = (w / 2 - radius) * 0.46
    var path = Path()
    path.move(to: CGPoint(x: left + top, y: y))
    path.addLine(to: CGPoint(x: right - top, y: y))
    path.addQuadCurve(to: CGPoint(x: right, y: y + top), control: CGPoint(x: right, y: y))
    path.addLine(to: CGPoint(x: right, y: shoulder - radius))
    path.addQuadCurve(to: CGPoint(x: right - radius, y: shoulder), control: CGPoint(x: right, y: shoulder))
    path.addCurve(to: CGPoint(x: rect.midX, y: bottom),
                  control1: CGPoint(x: right - radius - span, y: shoulder),
                  control2: CGPoint(x: rect.midX + span, y: bottom))
    path.addCurve(to: CGPoint(x: left + radius, y: shoulder),
                  control1: CGPoint(x: rect.midX - span, y: bottom),
                  control2: CGPoint(x: left + radius + span, y: shoulder))
    path.addQuadCurve(to: CGPoint(x: left, y: shoulder - radius), control: CGPoint(x: left, y: shoulder))
    path.addLine(to: CGPoint(x: left, y: y + top))
    path.addQuadCurve(to: CGPoint(x: left + top, y: y), control: CGPoint(x: left, y: y))
    path.closeSubpath()
    return path
  }
}

struct NotchPress: ButtonStyle {
  @Environment(\.clipboardGlass) private var style
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.76 : 1)
      .scaleEffect(configuration.isPressed && !reduceMotion && style.motion != .off ? 0.91 : 1)
      .waterBounce(!configuration.isPressed, enabled: style.motion == .spring, amount: 0.14)
      .animation(reduceMotion ? nil : style.animation, value: configuration.isPressed)
  }
}

private struct LiquidSelection: View, Animatable {
  var position: CGFloat
  let origin: CGFloat
  let destination: CGFloat
  let color: Color
  var animatableData: CGFloat {
    get { position }
    set { position = newValue }
  }

  var body: some View {
    let distance = destination - origin
    let progress = distance == 0 ? 1 : min(1, max(0, (position - origin) / distance))
    let stretch = 4 * progress * (1 - progress)
    let extra = min(32, 10 + abs(distance) * 6) * stretch
    Capsule()
      .fill(color)
      .overlay(Capsule().strokeBorder(
        LinearGradient(colors: [.white.opacity(0.36), .clear, .white.opacity(0.12)],
                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
      .frame(width: 36 + extra, height: 27 - 3 * stretch)
      .offset(x: position * 39 - extra / 2)
      .allowsHitTesting(false)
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
  @AppStorage("onlineLyrics") private var onlineLyrics = true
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
      MediaSourceSettings(model: model)
      Section("notch_lyrics") {
        Toggle("notch_lyrics_auto", isOn: $onlineLyrics)
        Text("notch_lyrics_hint").font(.caption).foregroundStyle(.secondary)
      }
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
  @Namespace private var selection
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    let center = days.contains(selectedDay) ? selectedDay : today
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
                Capsule().fill(event.flatMap { Swatch.parse($0.color)?.color } ?? .clear)
                  .frame(width: selected ? 13 : 4, height: 4)
                  .scaleEffect(event == nil ? 0.01 : 1)
                  .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.22), value: event?.id)
              }
              .foregroundStyle(selected ? accent.foreground : ClipboardColors(scheme: scheme).text)
              .frame(width: 57).padding(.vertical, 4)
              .background {
                if selected {
                  RoundedRectangle(cornerRadius: 10).fill(accent.background)
                    .matchedGeometryEffect(id: "day", in: selection)
                } else {
                  RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.09))
                }
              }
            }
            .buttonStyle(NotchPress())
            .offset(y: selected && !reduceMotion ? -2 : 0)
            .modifier(NotchCascade(delay: min(0.14, abs(day.timeIntervalSince(center)) / 86400 * 0.028)))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(Text(day, format: .dateTime.weekday(.wide).day().month(.wide)))
          }
        }
        .padding(.vertical, 3)
        .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.13), value: selectedDay)
        .background(QuickScrollTarget(area: .calendarDays))
      }
      .onAppear { proxy.scrollTo(center, anchor: .center) }
      .onChange(of: selectedDay) { _, next in
        guard days.contains(next) else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.36)) {
          proxy.scrollTo(next, anchor: .center)
        }
      }
    }
  }
}

// The notch owns one short-lived conversation across displays. It never opens
// the saved chat book, so two windows cannot overwrite the same conversation.
@MainActor final class NotchChatSession: ObservableObject {
  let conversation = Conversation()
  @Published var draft = ""
  @Published var submitted = ""
  @Published var focusRequested = false

  func send(store: Store, mode: String, context: Int) {
    let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !question.isEmpty, !conversation.busy, conversation.pending == nil else { return }
    if conversation.turns.count > 40 {
      conversation.turns = Array(conversation.turns.suffix(40))
      let live = Set(conversation.turns.map(\.id))
      conversation.pages = conversation.pages.filter { live.contains($0.key) }
    }
    submitted = question
    draft = ""
    conversation.submit(question, store: store, models: .shared, mode: mode, context: context)
  }

  func reset() {
    conversation.stop()
    conversation.pending = nil
    conversation.pages = [:]
    conversation.turns = []
    conversation.activeIDs = []
    conversation.failure = ""
    submitted = ""
    focusRequested = false
    draft = ""
  }
}

struct NotchChat: View {
  @ObservedObject var store: Store
  @ObservedObject private var session: NotchChatSession
  @ObservedObject private var chat: Conversation
  @AppStorage("accentColor") private var accentKey = "indigo"
  @AppStorage("aiMode") private var mode = "balanced"
  @AppStorage("aiContext") private var context = 4096
  @Environment(\.accessibilityReduceMotion) private var reduced
  @FocusState private var focused: Bool
  @State private var copied: UUID?
  @State private var arrived = false
  private var accent: (background: Color, foreground: Color) { Palette.accent(accentKey) }
  private var motion: Animation? { reduced ? nil : .spring(duration: 0.34, bounce: 0.14) }
  private var empty: Bool { chat.turns.isEmpty && !chat.busy && chat.failure.isEmpty }

  init(store: Store, chat: NotchChatSession) {
    self.store = store
    self.session = chat
    self.chat = chat.conversation
  }

  var body: some View {
    VStack(spacing: 8) {
      if let plan = chat.pending {
        confirmation(plan)
      } else {
        ZStack {
          if empty {
            welcome.transition(reduced ? .identity : .opacity.combined(with: .scale(scale: 0.94)))
          } else {
            transcript.transition(reduced ? .identity : .opacity)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(motion, value: empty)
        composer
      }
    }
    .tint(accent.background)
    .onAppear { withAnimation(motion) { arrived = true } }
    .onChange(of: session.focusRequested, initial: true) { _, requested in
      if requested {
        focused = true
        session.focusRequested = false
      }
    }
    .onChange(of: chat.busy) { _, busy in
      if !busy && !chat.failure.isEmpty && session.draft.isEmpty { session.draft = session.submitted }
    }
  }

  private var welcome: some View {
    VStack(spacing: 9) {
      NotchAIOrb(accent: accent.background, busy: false)
        .frame(width: 50, height: 50)
        .scaleEffect(arrived || reduced ? 1 : 0.42)
        .rotationEffect(.degrees(arrived || reduced ? 0 : -36))
      Text("ai_chat_empty").font(.system(size: 16, weight: .semibold, design: .rounded))
      HStack(spacing: 7) {
        suggestion("notch_ai_images", icon: "photo.on.rectangle")
        suggestion("notch_ai_links", icon: "link")
      }.modifier(NotchCascade(delay: 0.07))
    }
  }

  private func suggestion(_ key: String, icon: String) -> some View {
    Button {
      session.draft = AppLanguage.text(key)
      focused = true
    } label: {
      Label(LocalizedStringKey(key), systemImage: icon).font(.caption.weight(.medium)).lineLimit(1)
        .padding(.horizontal, 11).frame(height: 26)
        .background(.primary.opacity(0.08), in: Capsule())
    }.buttonStyle(NotchPress())
  }

  private var transcript: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(spacing: 7) {
          ForEach(chat.turns) { turn in
            let user = turn.role == "user" || turn.role == "command"
            bubble(turn.text, user: user, copyID: turn.role == "assistant" ? turn.id : nil)
              .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 7)))
            if let page = chat.pages[turn.id] {
              ForEach(page.ids, id: \.self) { id in
                if let item = store.publicLibrary.clips.first(where: { $0.id == id && $0.agentEligible }) {
                  if page.extracted == true {
                    ForEach(AgentEvidence.links(item), id: \.self) { link in
                      result(Clip(content: link, kind: "url"))
                    }
                  } else {
                    result(item)
                  }
                }
              }
            }
          }
          if chat.busy {
            if chat.interpreting { bubble(session.submitted, user: true) }
            if chat.streaming.isEmpty {
              HStack(spacing: 7) {
                NotchAIOrb(accent: accent.background, busy: true).frame(width: 32, height: 32)
                Text(chat.interpreting ? "ai_interpreting_request" : "ai_generating_reply")
                  .font(.callout).foregroundStyle(.secondary).contentTransition(.opacity)
                Spacer()
              }
            } else {
              bubble(chat.streaming, user: false)
            }
          }
          if !chat.failure.isEmpty {
            Text(verbatim: chat.failure).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
          }
          Color.clear.frame(height: 1).id("bottom")
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .animation(motion, value: chat.turns.count)
      }
      .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
      .onChange(of: chat.busy) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
      .onChange(of: chat.turns.last?.id) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
      .onChange(of: chat.streaming) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
    }
  }

  private func bubble(_ text: String, user: Bool, copyID: UUID? = nil) -> some View {
    HStack(alignment: .top, spacing: 7) {
      if user { Spacer(minLength: 34) }
      Text(verbatim: text).font(.system(size: 13)).lineSpacing(2)
        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(user ? accent.background.opacity(0.25) : Color.primary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous))
      if let copyID {
        Button {
          if store.writeClipboard(Clip(content: text, kind: "text")) { copied = copyID }
        } label: {
          Image(systemName: copied == copyID ? "checkmark" : "doc.on.doc")
            .frame(width: 24, height: 28).contentTransition(reduced ? .identity : .symbolEffect(.replace))
        }.buttonStyle(NotchPress()).iconHint("copy")
      }
      if !user { Spacer(minLength: 8) }
    }
  }

  private func result(_ item: Clip) -> some View {
    Button {
      store.copy(item)
    } label: {
      HStack {
        if let bytes = item.image {
          ClipboardThumbnail(data: bytes, imageKey: item.imageKey)
            .frame(width: 44, height: 30).clipShape(RoundedRectangle(cornerRadius: 5))
        } else {
          Image(systemName: Clip.symbol(item.kind)).foregroundStyle(accent.background)
        }
        Text(verbatim: item.cardText).lineLimit(1)
        Spacer()
        Image(systemName: "doc.on.doc").foregroundStyle(.secondary)
      }
      .font(.callout).padding(7).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
    }.buttonStyle(NotchPress()).help("copy")
  }

  private func confirmation(_ plan: AgentPlan) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(verbatim: plan.message(receipt: false)).font(.headline)
      ScrollView {
        ForEach(plan.items) { item in
          HistoryCard(item: item).padding(4)
        }
      }
      HStack {
        Spacer()
        Button("cancel") { chat.decide(false, store: store) }
        Button(plan.delete ? LocalizedStringKey("delete") : "confirm") { chat.decide(true, store: store) }
          .buttonStyle(.borderedProminent).tint(plan.delete ? .red : accent.background)
      }
    }
  }

  private func send() {
    session.send(store: store, mode: mode, context: context)
  }

  private var composer: some View {
    let blank = session.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return HStack(spacing: 9) {
      Button { session.reset() } label: {
        Image(systemName: "square.and.pencil").frame(width: 28, height: 28)
      }.iconHint("ai_new_conversation").disabled(chat.busy || (empty && blank))
      TextField("ai_send_prompt", text: $session.draft).textFieldStyle(.plain)
        .focused($focused).onSubmit(send)
      Button {
        if chat.busy {
          chat.stop()
          if session.draft.isEmpty { session.draft = session.submitted }
        } else { send() }
      } label: {
        Image(systemName: chat.busy ? "stop.fill" : "arrow.up")
          .contentTransition(reduced ? .identity : .symbolEffect(.replace))
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(accent.foreground)
          .frame(width: 30, height: 30).background(accent.background, in: Circle())
          .opacity(blank && !chat.busy ? 0.5 : 1)
      }.disabled(blank && !chat.busy).iconHint(chat.busy ? "Stop" : "Send")
    }.buttonStyle(NotchPress())
      .padding(.leading, 9).padding(.trailing, 6).frame(height: 42)
      .background(.primary.opacity(0.085), in: Capsule())
      .overlay {
        Capsule().strokeBorder(
          LinearGradient(colors: [accent.background, .primary.opacity(0.18), accent.background],
                         startPoint: .topLeading, endPoint: .bottomTrailing),
          lineWidth: focused ? 1.5 : 1)
          .opacity(focused || chat.busy ? 1 : 0.4).allowsHitTesting(false)
      }
      .animation(motion, value: focused)
      .animation(motion, value: chat.busy)
      .modifier(NotchCascade(delay: 0.03))
  }
}

private struct NotchAIOrb: View {
  let accent: Color
  let busy: Bool
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduced || !busy)) { clock in
      let phase = reduced || !busy ? 0 : clock.date.timeIntervalSinceReferenceDate * 3
      ZStack {
        Circle().fill(accent.opacity(0.16))
        ForEach(0..<3, id: \.self) { index in
          let angle = phase + Double(index) * 2.094
          Ellipse()
            .stroke(LinearGradient(colors: [accent, .white.opacity(0.78), accent.opacity(0.25)],
                                   startPoint: .top, endPoint: .bottom), lineWidth: 1.35)
            .scaleEffect(x: 0.72 + 0.12 * sin(angle), y: 0.96)
            .rotationEffect(.radians(angle))
        }
        Image(systemName: "sparkles").font(.system(size: busy ? 13 : 20, weight: .medium))
          .scaleEffect(1 + 0.09 * sin(phase * 2))
      }.shadow(color: accent.opacity(0.4), radius: 4)
    }.accessibilityHidden(true)
  }
}

struct NotchAlarm: View {
  let mode: Countdown.Mode
  let total: Int
  let accent: Color
  let dismiss: () -> Void
  let restart: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.colorScheme) private var scheme
  @State private var ringing = false

  var body: some View {
    VStack(spacing: 11) {
      ZStack {
        ForEach(0..<3) { i in
          Circle().stroke(accent.opacity(0.75), lineWidth: 1.5)
            .scaleEffect(ringing ? 1.8 : 1).opacity(ringing ? 0 : 1)
            .animation(reduce ? nil : .easeOut(duration: 1.9).repeatForever(autoreverses: false)
              .delay(0.55 * Double(i)), value: ringing)
        }
        Circle().fill(accent.gradient).shadow(color: accent.opacity(0.55), radius: 14)
        Image(systemName: "bell.fill").font(.system(size: 29))
          .foregroundStyle(.white).shadow(radius: 2)
          .symbolEffect(.bounce, options: .repeat(3), value: ringing)
      }.frame(width: 60, height: 60).padding(.bottom, 6)
      Text("timer_finished").font(.system(size: 24, weight: .bold, design: .rounded))
      HStack(spacing: 6) {
        Text(LocalizedStringKey("notch_" + mode.rawValue))
        Text(verbatim: "·  " + String(format: "%02d:%02d", total / 60, total % 60))
      }.foregroundStyle(.secondary)
      HStack(spacing: 12) {
        Button("close", action: dismiss)
        Button("timer_again", systemImage: "arrow.clockwise", action: restart)
          .buttonStyle(.borderedProminent).tint(accent)
      }.buttonBorderShape(.capsule).controlSize(.large)
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(RadialGradient(colors: [accent.opacity(0.29), .clear],
                                 center: .top, startRadius: 5, endRadius: 340))
      .background(scheme == .dark ? Color.black : .white)
      .onAppear { ringing = !reduce }
  }
}

private struct MediaSourceSettings: View {
  @ObservedObject var model: Notch
  @State private var connecting = false
  @State private var status: LocalizedStringKey?
  @AppStorage("mediaSource.youtubeMusic") private var desktop = false
  var body: some View {
    Section("media_sources") {
      ForEach(MediaApp.allCases.filter { !$0.browser && $0 != .youtubeMusic }) { app in
        SourceToggle(app: app, model: model)
      }
      if MediaApp.youtubeMusic.installedURL != nil {
        Toggle("YouTube Music", isOn: $desktop)
          .onChange(of: desktop) { _, _ in status = nil; model.refresh() }
        if desktop {
          Text("media_desktop_hint").font(.caption).foregroundStyle(.secondary)
          HStack {
            Button("media_connect") {
              connecting = true
              status = nil
              Task {
                defer { connecting = false }
                do {
                  try await DesktopMusic.shared.connect()
                  status = "media_connected"
                  model.refresh()
                } catch { status = "media_connect_failed" }
              }
            }.disabled(connecting)
            if connecting { ProgressView().controlSize(.small) }
            if let status { Text(status).font(.caption) }
          }
        }
      }
      DisclosureGroup("YouTube / YouTube Music") {
        Text("media_browser_hint").font(.caption).foregroundStyle(.secondary)
        ForEach(MediaApp.allCases.filter { $0.browser && $0.installedURL != nil }) { app in
          SourceToggle(app: app, model: model)
        }
      }
    }
  }

  private struct SourceToggle: View {
    let app: MediaApp
    let model: Notch
    @AppStorage private var enabled: Bool
    init(app: MediaApp, model: Notch) {
      self.app = app
      self.model = model
      _enabled = AppStorage(wrappedValue: app.defaultEnabled, app.preference)
    }
    var body: some View {
      Toggle(app.name, isOn: $enabled)
        .disabled(app.installedURL == nil)
        .onChange(of: enabled) { _, _ in model.refresh() }
    }
  }
}
