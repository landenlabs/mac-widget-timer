// Copyright (c) 2026 LanDen Labs - Dennis Lang
import SwiftUI
import TimerCore
import UniformTypeIdentifiers

// MARK: - Navigation

enum SettingsNav: Hashable {
    case about
    case widget(UUID)
    case timer(UUID)
}

/// Shared selection so the widget and menu can open Settings on a given page.
final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()
    @Published var nav: SettingsNav = .about
}

// MARK: - SettingsView

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var router: SettingsRouter
    var onPositionChanged: (() -> Void)?

    var body: some View {
        HSplitView {
            sidebar.frame(minWidth: 210, maxWidth: 260)
            detail.frame(minWidth: 500)
        }
        .frame(minWidth: 740, minHeight: 560)
        .onChange(of: appState.widgets) { widgets in
            // Fall back when the selected widget/timer was removed.
            switch router.nav {
            case .widget(let id) where !widgets.contains(where: { $0.id == id }),
                 .timer(let id) where !widgets.flatMap(\.timers).contains(where: { $0.id == id }):
                router.nav = widgets.first.map { .widget($0.id) } ?? .about
            default:
                break
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $router.nav) {
                Label("About", systemImage: "info.circle").tag(SettingsNav.about)

                ForEach(appState.widgets) { widget in
                    Section(widget.name) {
                        Label("Widget", systemImage: "slider.horizontal.3")
                            .tag(SettingsNav.widget(widget.id))
                        ForEach(widget.timers) { entry in
                            TimerListRow(entry: entry).tag(SettingsNav.timer(entry.id))
                        }
                        .onDelete { appState.removeTimers(from: widget.id, at: $0) }
                        .onMove { appState.moveTimers(in: widget.id, from: $0, to: $1) }
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(maxHeight: .infinity)

            Divider()
            HStack(spacing: 0) {
                Menu {
                    Button("Countdown") { addTimer(.countdown) }
                    Button("Stopwatch") { addTimer(.stopwatch) }
                    Button("Alarm")     { addTimer(.alarm) }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 30, height: 22)
                .help("Add a timer to this widget")

                if canRemoveSelected {
                    Divider().frame(height: 16)
                    Button { removeSelected() } label: {
                        Image(systemName: "minus").frame(width: 26, height: 22)
                    }
                    .buttonStyle(.borderless)
                    .help(isWidgetSelected ? "Remove this widget" : "Remove this timer")
                }

                Spacer()

                Divider().frame(height: 16)
                Button {
                    let w = appState.addWidget()
                    router.nav = .widget(w.id)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                        Text("Widget").font(.system(size: 11))
                    }
                    .frame(height: 22)
                    .padding(.horizontal, 6)
                }
                .buttonStyle(.borderless)
                .help("Add a new widget")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(.bar)
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        switch router.nav {
        case .about:
            AboutView()
        case .widget(let id):
            if let idx = appState.widgets.firstIndex(where: { $0.id == id }) {
                WidgetGeneralView(appState: appState, widget: $appState.widgets[idx],
                                  onPositionChanged: onPositionChanged)
                    .id(id)
            }
        case .timer(let id):
            if let wi = appState.widgetIndex(containingTimer: id),
               let ti = appState.widgets[wi].timers.firstIndex(where: { $0.id == id }) {
                TimerEditView(entry: $appState.widgets[wi].timers[ti])
                    .id(id)
            }
        }
    }

    // MARK: Helpers

    private var isWidgetSelected: Bool {
        if case .widget = router.nav { return true }
        return false
    }

    private var selectedWidgetID: UUID? {
        switch router.nav {
        case .widget(let id): return id
        case .timer(let id):  return appState.widgetIndex(containingTimer: id).map { appState.widgets[$0].id }
        case .about:          return appState.widgets.first?.id
        }
    }

    private var canRemoveSelected: Bool {
        switch router.nav {
        case .widget(let id): return appState.widgets.count > 1 && appState.widget(id) != nil
        case .timer(let id):  return appState.widgetIndex(containingTimer: id) != nil
        case .about:          return false
        }
    }

    private func addTimer(_ kind: TimerKind) {
        guard let wid = selectedWidgetID, let e = appState.addTimer(to: wid, kind: kind) else { return }
        router.nav = .timer(e.id)
    }

    private func removeSelected() {
        switch router.nav {
        case .widget(let id):
            appState.removeWidget(id: id)
        case .timer(let id):
            let wid = selectedWidgetID
            appState.removeTimer(id)
            if let wid { router.nav = .widget(wid) }
        case .about:
            break
        }
    }
}

private struct TimerListRow: View {
    let entry: TimerEntry

    var body: some View {
        Label {
            HStack(spacing: 6) {
                Text(entry.name.isEmpty ? "(unnamed)" : entry.name).lineLimit(1)
                Spacer(minLength: 4)
                Text(TimerFormat.summary(entry))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        } icon: {
            Image(systemName: entry.kind.symbol)
                .overlay(alignment: .bottomTrailing) {
                    Circle()
                        .fill(Color(hex: entry.color) ?? .white)
                        .frame(width: 7, height: 7)
                        .shadow(color: .black.opacity(0.4), radius: 1)
                }
        }
    }
}

// MARK: - Widget panel

struct WidgetGeneralView: View {
    @ObservedObject var appState: AppState
    @Binding var widget: WidgetConfig
    var onPositionChanged: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Widget").font(.headline)
                Form {
                    LabeledContent("Name") {
                        TextField("", text: $widget.name, prompt: Text("Widget name")).labelsHidden().frame(maxWidth: 220)
                    }
                    LabeledContent("Layer") {
                        Picker("", selection: $widget.layer) {
                            ForEach(WidgetLayer.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 240)
                    }
                    LabeledContent("Collapsed") {
                        Toggle("Show only the title bar", isOn: $widget.collapsed)
                    }
                }

                Divider()

                Text("Appearance").font(.headline)
                Form {
                    LabeledContent("Background") {
                        HStack(spacing: 10) {
                            ColorPicker("", selection: hexColorBinding($widget.backgroundColor, fallback: .black),
                                        supportsOpacity: false)
                                .labelsHidden()
                            Text(widget.backgroundColor)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                    LabeledContent("Opacity: \(Int((widget.backgroundOpacity * 100).rounded()))%") {
                        Slider(value: $widget.backgroundOpacity, in: 0...1).frame(maxWidth: 220)
                    }
                    LabeledContent("Size: \(Int((widget.fontScale * 100).rounded()))%") {
                        HStack {
                            Slider(value: $widget.fontScale, in: WidgetConfig.fontScaleRange)
                                .frame(maxWidth: 220)
                            Button("Reset") { widget.fontScale = 1 }.controlSize(.small)
                        }
                    }
                    LabeledContent("Show") {
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("Title bar", isOn: $widget.showTitleBar)
                            Toggle("Timer type icons", isOn: $widget.showTypeIcons)
                            Toggle("Countdown progress bar", isOn: $widget.showProgress)
                            Toggle("Text shadow (for a transparent background)", isOn: $widget.textShadow)
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                Text("Tip: hover the widget and drag its bottom-right corner to resize it; drag the title bar to move it.")
                    .font(.caption).foregroundColor(.secondary)

                Divider()

                Text("Position").font(.headline)
                ScreenMapView(
                    widgetX: posXBinding,
                    widgetY: posYBinding,
                    widgetSize: appState.widgetSizes[widget.id] ?? CGSize(width: 220, height: 120)
                ) { onPositionChanged?() }

                HStack(spacing: 20) {
                    coordField(label: "X:", value: posXBinding)
                    coordField(label: "Y:", value: posYBinding)
                }
                Text("(0, 0) = screen bottom-left; Y is the widget's top edge. Drag the blue block above to reposition.")
                    .font(.caption).foregroundColor(.secondary)

                Divider()

                Text("System").font(.headline)
                LaunchAtLoginToggle()
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var posXBinding: Binding<Double> {
        Binding(
            get: { widget.positionX },
            set: { newX in
                widget.widgetX = newX
                widget.screenPositions[ScreenFingerprint.current] = ScreenPosition(x: newX, y: widget.positionY)
            }
        )
    }

    private var posYBinding: Binding<Double> {
        Binding(
            get: { widget.positionY },
            set: { newY in
                widget.widgetY = newY
                widget.screenPositions[ScreenFingerprint.current] = ScreenPosition(x: widget.positionX, y: newY)
            }
        )
    }

    private func coordField(label: String, value: Binding<Double>) -> some View {
        HStack(spacing: 6) {
            Text(label).frame(width: 18, alignment: .trailing)
            TextField("0", value: value, formatter: NumberFormatter())
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
                .onChange(of: value.wrappedValue) { _ in onPositionChanged?() }
        }
    }
}

/// Binds a "#RRGGBB" string to a ColorPicker.
func hexColorBinding(_ hex: Binding<String>, fallback: Color) -> Binding<Color> {
    Binding(
        get: { Color(hex: hex.wrappedValue) ?? fallback },
        set: { if let s = $0.hexString { hex.wrappedValue = s } }
    )
}

// MARK: - Timer editor

struct TimerEditView: View {
    @Binding var entry: TimerEntry

    private static let presets: [(String, Int)] = [
        ("1m", 60), ("3m", 180), ("5m", 300), ("10m", 600), ("15m", 900),
        ("25m", 1500), ("30m", 1800), ("45m", 2700), ("1h", 3600),
    ]
    private static let alertLengths: [(String, Int)] = [
        ("5 seconds", 5), ("10 seconds", 10), ("30 seconds", 30), ("1 minute", 60),
        ("5 minutes", 300), ("Until stopped", 0),
    ]

    var body: some View {
        Form {
            Section("Timer") {
                LabeledContent("Name") {
                    TextField("", text: $entry.name, prompt: Text("e.g. Tea"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                }
                LabeledContent("Type") {
                    Picker("", selection: kindBinding) {
                        ForEach(TimerKind.allCases, id: \.self) { k in
                            Label(k.label, systemImage: k.symbol).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 320)
                }
                LabeledContent("Color") {
                    HStack(spacing: 6) {
                        ColorPicker("", selection: hexColorBinding($entry.color, fallback: .white),
                                    supportsOpacity: false)
                            .labelsHidden()
                        ForEach(Palette.rowColors, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex)!)
                                .frame(width: 16, height: 16)
                                .overlay(Circle().stroke(Color.primary.opacity(entry.color == hex ? 0.9 : 0),
                                                         lineWidth: 2))
                                .onTapGesture { entry.color = hex }
                        }
                    }
                }
                LabeledContent("Status") { statusControls }
            }

            switch entry.kind {
            case .countdown: countdownSection
            case .stopwatch: stopwatchSection
            case .alarm:     alarmSection
            }

            if entry.kind != .stopwatch { completionSection }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Sections

    private var countdownSection: some View {
        Section("Countdown") {
            LabeledContent("Duration") {
                HStack(spacing: 4) {
                    durationField(value: hoursBinding, range: 0...99, unit: "h")
                    durationField(value: minutesBinding, range: 0...59, unit: "m")
                    durationField(value: secondsBinding, range: 0...59, unit: "s")
                }
            }
            LabeledContent("Presets") {
                HStack(spacing: 4) {
                    ForEach(Self.presets, id: \.1) { p in
                        Button(p.0) { entry.durationSeconds = p.1 }
                            .controlSize(.small)
                    }
                }
            }
            Toggle("Repeat — restart automatically at zero", isOn: $entry.autoRepeat)
            displayStyleRows
        }
    }

    private var stopwatchSection: some View {
        Section("Stopwatch") {
            displayStyleRows
            Text("Click the row on the widget to start, pause and resume. Use the ↺ button or right-click to reset.")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private var displayStyleRows: some View {
        LabeledContent("Format") {
            Picker("", selection: $entry.durationStyle) {
                ForEach(DurationStyle.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .frame(maxWidth: 180)
        }
        Toggle("Show tenths of a second (redraws 10× a second — uses more CPU)", isOn: $entry.showTenths)
    }

    private var alarmSection: some View {
        Section("Alarm") {
            LabeledContent("Time") {
                DatePicker("", selection: alarmTimeBinding, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.stepperField)
                    .frame(maxWidth: 120)
            }
            LabeledContent("Repeat") {
                Picker("", selection: $entry.alarmRepeat) {
                    ForEach(AlarmRepeat.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .frame(maxWidth: 180)
            }
            if entry.alarmRepeat == .custom {
                LabeledContent("Days") {
                    HStack(spacing: 4) {
                        ForEach(weekdayOrder, id: \.self) { day in
                            Toggle(TimerFormat.weekdaySymbol(day), isOn: dayBinding(day))
                                .toggleStyle(.button)
                                .controlSize(.small)
                        }
                    }
                }
            }
            LabeledContent("Snooze") {
                Stepper("\(entry.snoozeMinutes) min", value: $entry.snoozeMinutes, in: 1...60)
            }
            Toggle("24-hour time", isOn: $entry.use24Hour)
            Toggle("Show time remaining (\"in 3h 12m\")", isOn: $entry.showTimeUntil)
        }
    }

    private var completionSection: some View {
        Section("When it goes off") {
            LabeledContent("Sound") {
                HStack(spacing: 6) {
                    Picker("", selection: $entry.sound) {
                        Text("None").tag("")
                        Divider()
                        ForEach(SoundPlayer.systemSounds, id: \.self) { Text($0).tag($0) }
                        if entry.sound.hasPrefix("/") {
                            Divider()
                            Text((entry.sound as NSString).lastPathComponent).tag(entry.sound)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 180)
                    Button("File…") { chooseSoundFile() }
                    Button {
                        SoundPlayer.shared.test(entry.sound)
                    } label: {
                        Label("Test", systemImage: "play.fill")
                    }
                }
            }
            Toggle("Repeat sound until the alert stops", isOn: $entry.repeatSound)
            LabeledContent("Alert length") {
                Picker("", selection: $entry.alertSeconds) {
                    ForEach(Self.alertLengths, id: \.1) { Text($0.0).tag($0.1) }
                }
                .labelsHidden()
                .frame(maxWidth: 180)
            }
            Toggle("Flash the widget", isOn: $entry.flash)
            VStack(alignment: .leading, spacing: 2) {
                Toggle("Show a macOS notification", isOn: $entry.notify)
                    .disabled(!Notifier.isAvailable)
                if !Notifier.isAvailable {
                    Text("Notifications need the installed app (build_app.sh).")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }

    // MARK: Status

    private var statusControls: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            HStack(spacing: 8) {
                Text(TimerFormat.display(entry, at: ctx.date))
                    .font(.system(.body, design: .monospaced).bold())
                    .foregroundColor(Color(hex: entry.color) ?? .primary)
                if let d = TimerFormat.detail(entry, at: ctx.date) {
                    Text(d).font(.system(.caption, design: .monospaced)).foregroundColor(.secondary)
                }
                Spacer(minLength: 8)
                if entry.isRinging {
                    Button("Stop Alert") { entry.dismiss() }
                }
                switch entry.kind {
                case .alarm:
                    Button(entry.isArmed ? "Turn Off" : "Turn On") { entry.primaryAction(at: Date()) }
                case .countdown, .stopwatch:
                    Button(entry.state == .running ? "Pause" : entry.state == .paused ? "Resume" : "Start") {
                        if entry.state == .running { entry.pause(at: Date()) } else { entry.start(at: Date()) }
                    }
                    Button("Reset") { entry.reset() }.disabled(entry.state == .idle)
                }
            }
        }
    }

    // MARK: Bindings

    private var kindBinding: Binding<TimerKind> {
        Binding(get: { entry.kind }, set: { entry.changeKind(to: $0) })
    }

    private var hoursBinding: Binding<Int> {
        Binding(get: { entry.durationSeconds / 3600 },
                set: { entry.durationSeconds = $0 * 3600 + entry.durationSeconds % 3600 })
    }
    private var minutesBinding: Binding<Int> {
        Binding(get: { (entry.durationSeconds % 3600) / 60 },
                set: { entry.durationSeconds = (entry.durationSeconds / 3600) * 3600 + $0 * 60 + entry.durationSeconds % 60 })
    }
    private var secondsBinding: Binding<Int> {
        Binding(get: { entry.durationSeconds % 60 },
                set: { entry.durationSeconds = (entry.durationSeconds / 60) * 60 + $0 })
    }

    private func durationField(value: Binding<Int>, range: ClosedRange<Int>, unit: String) -> some View {
        HStack(spacing: 2) {
            TextField("", value: Binding(
                get: { value.wrappedValue },
                set: { value.wrappedValue = min(max($0, range.lowerBound), range.upperBound) }
            ), formatter: NumberFormatter())
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 44)
            Stepper("", value: value, in: range).labelsHidden()
            Text(unit).foregroundColor(.secondary)
                .padding(.trailing, 6)
        }
    }

    private var alarmTimeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: entry.alarmHour, minute: entry.alarmMinute,
                                      second: 0, of: Date()) ?? Date()
            },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                entry.alarmHour = c.hour ?? entry.alarmHour
                entry.alarmMinute = c.minute ?? entry.alarmMinute
            }
        )
    }

    /// Weekdays starting from the locale's first day of the week.
    private var weekdayOrder: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    private func dayBinding(_ day: Int) -> Binding<Bool> {
        Binding(
            get: { entry.alarmDays.contains(day) },
            set: { on in
                var days = Set(entry.alarmDays)
                if on { days.insert(day) } else { days.remove(day) }
                entry.alarmDays = days.sorted()
            }
        )
    }

    private func chooseSoundFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/System/Library/Sounds")
        if panel.runModal() == .OK, let url = panel.url {
            entry.sound = url.path
        }
    }
}

// MARK: - Animated GIF view (plays once, stops on last frame)

struct AnimatedGIFView: NSViewRepresentable {
    let url: URL?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSImageView {
        let v = NSImageView()
        v.imageScaling = .scaleProportionallyDown
        v.animates = false
        if let url { context.coordinator.load(url: url, into: v) }
        return v
    }

    func updateNSView(_ v: NSImageView, context: Context) {}

    final class Coordinator {
        private var timer: Timer?
        private var frames: [(image: NSImage, duration: TimeInterval)] = []
        private var frameIndex = 0
        private weak var imageView: NSImageView?

        func load(url: URL, into imageView: NSImageView) {
            self.imageView = imageView
            guard let data = try? Data(contentsOf: url) else { return }

            // Pre-extract every frame as an independent NSImage via CGImage so each
            // is a true snapshot — mutating NSBitmapImageRep.currentFrame in-place
            // doesn't reliably refresh an NSImageView without this copy step.
            guard let source = NSImage(data: data),
                  let rep = source.representations.compactMap({ $0 as? NSBitmapImageRep }).first,
                  let frameCount = rep.value(forProperty: .frameCount) as? Int,
                  frameCount > 1
            else {
                imageView.image = NSImage(data: data)
                return
            }

            frames = (0..<frameCount).compactMap { i in
                rep.setProperty(.currentFrame, withValue: NSNumber(value: i))
                let duration = (rep.value(forProperty: .currentFrameDuration) as? TimeInterval) ?? 0.1
                guard let cg = rep.cgImage else { return nil }
                return (NSImage(cgImage: cg, size: rep.size), duration)
            }
            guard !frames.isEmpty else { return }

            frameIndex = 0
            show(frameIndex)
            scheduleNext()
        }

        private func show(_ index: Int) {
            imageView?.image = frames[index].image
        }

        private func scheduleNext() {
            let delay = frames[frameIndex].duration
            timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                guard let self else { return }
                let next = self.frameIndex + 1
                guard next < self.frames.count else { return }  // stop — stay on last frame
                self.frameIndex = next
                self.show(next)
                self.scheduleNext()
            }
        }

        deinit { timer?.invalidate() }
    }
}

// MARK: - About

struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {

                if let gifURL = Bundle.module.url(forResource: "landen_labs_about", withExtension: "gif") {
                    AnimatedGIFView(url: gifURL)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 200)
                }

                HStack(spacing: 16) {
                    Image(systemName: "timer")
                        .font(.system(size: 48))
                        .foregroundColor(.accentColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mac Timer Widget - LanDen Labs (2026)")
                            .font(.title.bold())
                        Text("Version \(displayVersion)")
                            .foregroundColor(.secondary)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Description").font(.headline)
                    Text("A lightweight desktop widget with countdown timers, stopwatches and alarms. Each timer has its own color, sound, flash and notification settings. Supports multiple independent widgets, each with its own per-display position, size and collapsed state.")
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Using the widget").font(.headline)
                    infoRow("Click row",    "Start / pause / resume a timer · turn an alarm on or off · stop an alert")
                    infoRow("Click title",  "Collapse or expand the widget")
                    infoRow("Drag title",   "Move the widget")
                    infoRow("Drag corner",  "Hover, then drag the bottom-right grip to resize")
                    infoRow("Right-click",  "Timer actions, snooze, new timer, settings")
                    infoRow("Menu bar",     "Move / Resize mode, add or remove widgets, launch at login")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Details").font(.headline)
                    infoRow("Author",   "Dennis Lang")
                    infoRow("Built",    buildDate)
                    infoRow("Settings", AppState.fileURL.path)
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([AppState.fileURL])
                    }
                    .padding(.top, 4)
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Created by LanDen Labs (2026)")
                        .foregroundColor(.secondary)
                    HStack(spacing: 4) {
                        Text("GitHub:").foregroundColor(.secondary)
                        Link("https://github.com/landenlabs/mac-widget-timer",
                             destination: URL(string: "https://github.com/landenlabs/mac-widget-timer")!)
                            .font(.system(.body, design: .monospaced))
                    }
                }
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var displayVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? appVersion
        if let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String, b != v { return "\(v) (\(b))" }
        return v
    }

    private var buildDate: String {
        guard let url = Bundle.main.executableURL,
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date else { return appBuildDate }
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        fmt.timeStyle = .short
        return fmt.string(from: date)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label).foregroundColor(.secondary).frame(width: 96, alignment: .leading)
            Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Screen mini-map

/// Mini-map of the entire desktop (the bounding union of every connected
/// display). Each screen is drawn to scale so the widget can be dragged or
/// clicked onto any monitor. `widgetX` is the left edge and `widgetY` is the
/// TOP edge in global (bottom-left origin) coordinates — matching how the
/// window manager stores and restores the position.
struct ScreenMapView: View {
    @Binding var widgetX: Double
    @Binding var widgetY: Double
    var widgetSize: CGSize
    var onChanged: () -> Void

    private let maxMap = CGSize(width: 360, height: 202)

    private var screenFrames: [CGRect] {
        let frames = NSScreen.screens.map { $0.frame }
        return frames.isEmpty ? [CGRect(x: 0, y: 0, width: 2560, height: 1440)] : frames
    }

    private var desktop: CGRect {
        screenFrames.dropFirst().reduce(screenFrames[0]) { $0.union($1) }
    }

    private var scale: Double {
        min(maxMap.width / desktop.width, maxMap.height / desktop.height)
    }
    private var mapSize: CGSize {
        CGSize(width: desktop.width * scale, height: desktop.height * scale)
    }

    private func mapRect(_ f: CGRect) -> CGRect {
        CGRect(x: (f.minX - desktop.minX) * scale,
               y: (desktop.maxY - f.maxY) * scale,
               width: f.width * scale,
               height: f.height * scale)
    }

    private var widgetMapRect: CGRect {
        let global = CGRect(x: widgetX, y: widgetY - widgetSize.height,
                            width: widgetSize.width, height: widgetSize.height)
        let r = mapRect(global)
        return CGRect(x: r.minX, y: r.minY, width: max(10, r.width), height: max(5, r.height))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(screenFrames.enumerated()), id: \.offset) { _, f in
                let r = mapRect(f)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.black.opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
            }
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.accentColor.opacity(0.85))
                .frame(width: widgetMapRect.width, height: widgetMapRect.height)
                .offset(x: widgetMapRect.minX, y: widgetMapRect.minY)
        }
        .frame(width: mapSize.width, height: mapSize.height)
        .coordinateSpace(name: "screenMap")
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("screenMap"))
                .onChanged { value in
                    let gx = value.location.x / scale + desktop.minX
                    let gyTop = desktop.maxY - value.location.y / scale
                    widgetX = max(desktop.minX, min(gx, desktop.maxX - widgetSize.width))
                    widgetY = max(desktop.minY + widgetSize.height, min(gyTop, desktop.maxY))
                    onChanged()
                }
        )
        .help("Click or drag to reposition the widget on any display")
    }
}

/// "Launch at login" checkbox. Holds its own state so the checkmark refreshes after toggling.
struct LaunchAtLoginToggle: View {
    @State private var enabled = LoginItem.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Launch at login", isOn: Binding(
                get: { enabled },
                set: { LoginItem.set(enabled: $0); enabled = LoginItem.isEnabled }
            ))
            .disabled(!LoginItem.isRunningFromAppBundle)
            if !LoginItem.isRunningFromAppBundle {
                Text("Only available when running the installed app from /Applications.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }
}
