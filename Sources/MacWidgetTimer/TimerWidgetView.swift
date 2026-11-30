// Copyright (c) 2026 LanDen Labs - Dennis Lang
import SwiftUI
import TimerCore

/// Widths of the aligned text columns, measured across all rows.
private struct ColumnWidthsKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: max)
    }
}

private enum Column: Int { case name, time, detail }

private extension View {
    /// Applies a drop shadow only when enabled (a clear shadow still costs a render pass).
    @ViewBuilder
    func textShadow(_ on: Bool) -> some View {
        if on { shadow(color: .black.opacity(0.85), radius: 2, x: 1, y: 1) } else { self }
    }
}

private extension View {
    /// Measures the view's natural width into column `col` and pads it to the column's width.
    func column(_ col: Column, widths: [Int: CGFloat], alignment: Alignment) -> some View {
        fixedSize()
            .background(GeometryReader { g in
                Color.clear.preference(key: ColumnWidthsKey.self, value: [col.rawValue: g.size.width])
            })
            .frame(minWidth: widths[col.rawValue] ?? 0, alignment: alignment)
    }
}

struct TimerWidgetView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowManager: DesktopWindowManager
    let widgetID: UUID
    @State private var columnWidths: [Int: CGFloat] = [:]

    private var config: WidgetConfig? { appState.widget(widgetID) }

    var body: some View {
        if let config {
            let r = refresh(config)
            TimelineView(.periodic(from: r.phase, by: r.interval)) { ctx in
                widget(config, now: ctx.date)
            }
        }
    }

    /// Redraw only as often as the text can change. Ticks are phased to a running
    /// timer's start so its seconds flip exactly on time. Rows showing tenths
    /// redraw just their own time label at 10 Hz (see `timeText`).
    private func refresh(_ c: WidgetConfig) -> (phase: Date, interval: TimeInterval) {
        let running = c.timers.filter { $0.state == .running && $0.kind != .alarm }
        let phase = (running.compactMap(\.startedAt).min() ?? Date(timeIntervalSinceReferenceDate: 0))
            .addingTimeInterval(0.02)
        if c.isRinging { return (phase, 0.5) }   // blink
        return (phase, 1)
    }

    // MARK: - Widget

    private func widget(_ c: WidgetConfig, now: Date) -> some View {
        let s = c.fontScale
        let flashOn = c.isFlashing && Int(now.timeIntervalSinceReferenceDate * 2) % 2 == 0
        let showTitle = c.showTitleBar || c.collapsed || c.timers.isEmpty

        return VStack(alignment: .leading, spacing: 0) {
            if showTitle {
                titleBar(c, now: now)
            }
            if !c.collapsed {
                if showTitle {
                    Rectangle()
                        .fill(Color.white.opacity(0.15))
                        .frame(height: 1)
                        .padding(.top, 5 * s)
                        .padding(.bottom, 4 * s)
                }
                if c.timers.isEmpty {
                    Text("No timers — right-click to add one")
                        .font(.system(size: 11 * s))
                        .foregroundColor(.white.opacity(0.6))
                        .padding(.vertical, 4 * s)
                } else {
                    VStack(alignment: .leading, spacing: 2 * s) {
                        let anyDetail = c.timers.contains { TimerFormat.detail($0, at: now) != nil }
                        ForEach(c.timers) { row($0, config: c, now: now, detailColumn: anyDetail) }
                    }
                    .onPreferenceChange(ColumnWidthsKey.self) { columnWidths = $0 }
                }
            }
        }
        .padding(.horizontal, 12 * s)
        .padding(.top, 8 * s)
        .padding(.bottom, 9 * s)
        .frame(minWidth: c.collapsed ? 120 * s : 180 * s, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10 * s)
                .fill((Color(hex: c.backgroundColor) ?? .black).opacity(c.backgroundOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10 * s)
                .stroke(flashOn ? Color(hex: Palette.alert)! : Color.white.opacity(c.backgroundOpacity > 0.05 ? 0.12 : 0),
                        lineWidth: flashOn ? 3 : 1)
        )
        .overlay {
            if windowManager.isEditing {
                RoundedRectangle(cornerRadius: 10 * s)
                    .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [6, 3]))
                    .overlay(alignment: .bottom) {
                        Text("drag to move · drag right/bottom edge to resize")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 4)
                            .background(Color.black.opacity(0.6))
                            .offset(y: 7)
                    }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if windowManager.isHovering && !windowManager.isEditing && !c.collapsed {
                ScaleGrip(size: 12)
                    .padding(3)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .onChanged { _ in windowManager.scaleDrag(ended: false) }
                        .onEnded   { _ in windowManager.scaleDrag(ended: true) })
                    .help("Drag to resize")
            }
        }
        .overlay(alignment: .topTrailing) {
            if !showTitle && windowManager.isHovering && !windowManager.isEditing {
                hoverButtons(scale: s)
                    .padding(4)
                    .background(Capsule().fill(Color.black.opacity(0.5)))
                    .padding(3)
            }
        }
        .fixedSize()
        .contextMenu { widgetMenu(c) }
    }

    // MARK: - Title bar

    private func titleBar(_ c: WidgetConfig, now: Date) -> some View {
        let s = c.fontScale
        return HStack(spacing: 6 * s) {
            HStack(spacing: 5 * s) {
                Image(systemName: c.collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 8 * s, weight: .bold))
                    .foregroundColor(.white.opacity(0.45))
                    .frame(width: 9 * s)
                Image(systemName: c.isRinging ? "bell.and.waves.left.and.right.fill" : "timer")
                    .font(.system(size: 11 * s))
                    .foregroundColor(c.isRinging ? Color(hex: Palette.alert)! : .white.opacity(0.55))
                Text(c.name)
                    .font(.system(size: 11 * s, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
                if c.collapsed, let summary = collapsedSummary(c, now: now) {
                    Text(summary.text)
                        .font(.system(size: 11 * s, weight: .semibold, design: .monospaced))
                        .foregroundColor(summary.color)
                        .lineLimit(1)
                }
                Spacer(minLength: 8 * s)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { _ in windowManager.moveDrag(ended: false) }
                .onEnded { _ in
                    if windowManager.moveDrag(ended: true) < 3 { appState.toggleCollapsed(widgetID) }
                })
            .help("Click to collapse / expand · drag to move")

            if windowManager.isHovering && !windowManager.isEditing {
                hoverButtons(scale: s)
            }
        }
        .frame(minHeight: 16 * s)
        .textShadow(c.textShadow)
    }

    private func hoverButtons(scale s: Double) -> some View {
        HStack(spacing: 6 * s) {
            iconButton("gearshape.fill", help: "Settings", scale: s) {
                AppDelegate.shared?.openSettings(select: .widget(widgetID))
            }
            iconButton("info.circle.fill", help: "About", scale: s) {
                AppDelegate.shared?.openSettings(select: .about)
            }
        }
    }

    private func iconButton(_ symbol: String, help: String, scale s: Double,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11 * s))
                .foregroundColor(.white.opacity(0.75))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    /// The most urgent timer, shown next to the name while collapsed.
    private func collapsedSummary(_ c: WidgetConfig, now: Date) -> (text: String, color: Color)? {
        let pick: TimerEntry? =
            c.timers.first(where: \.isRinging)
            ?? c.timers.filter { $0.kind == .countdown && $0.state == .running }
                .min { $0.remaining(at: now) < $1.remaining(at: now) }
            ?? c.timers.first { $0.kind == .stopwatch && $0.state == .running }
            ?? c.timers.filter(\.isArmed)
                .min { ($0.effectiveFire ?? .distantFuture) < ($1.effectiveFire ?? .distantFuture) }
        guard let e = pick else { return nil }
        let color = e.isRinging ? Color(hex: Palette.alert)! : (Color(hex: e.color) ?? .white)
        return ("\(e.name) \(TimerFormat.display(e, at: now))", color)
    }

    // MARK: - Row

    private func row(_ e: TimerEntry, config c: WidgetConfig, now: Date, detailColumn: Bool) -> some View {
        let s = c.fontScale
        let alert = Color(hex: Palette.alert)!
        let base = Color(hex: e.color) ?? .white
        let blinkOff = e.isRinging && Int(now.timeIntervalSinceReferenceDate * 2) % 2 == 1
        let color = e.isRinging || e.state == .done && e.kind == .countdown ? alert : base
        let active = e.state == .running || e.isRinging
        let dim = e.kind == .alarm && !e.isArmed && !e.isRinging
        let detail = TimerFormat.detail(e, at: now)

        return VStack(alignment: .leading, spacing: 2 * s) {
            HStack(spacing: 7 * s) {
                Circle()
                    .fill(color)
                    .frame(width: 7 * s, height: 7 * s)
                if c.showTypeIcons {
                    Image(systemName: e.kind.symbol)
                        .font(.system(size: 11 * s))
                        .foregroundColor(.white.opacity(0.45))
                        .frame(width: 13 * s)
                }
                Text(e.name.isEmpty ? e.kind.label : e.name)
                    .font(.system(size: 13 * s, weight: active ? .semibold : .regular))
                    .foregroundColor(color)
                    .lineLimit(1)
                    .column(.name, widths: columnWidths, alignment: .leading)
                timeText(e, now: now)
                    .font(.system(size: 14 * s, weight: .bold, design: .monospaced))
                    .foregroundColor(color.opacity(blinkOff ? 0.35 : 1))
                    .column(.time, widths: columnWidths, alignment: .trailing)
                if detailColumn {
                    Text(detail ?? "")
                        .font(.system(size: 11 * s, weight: .medium, design: .monospaced))
                        .foregroundColor(color.opacity(0.75))
                        .column(.detail, widths: columnWidths, alignment: .leading)
                }
                stateIcon(e, scale: s)
            }
            .opacity(dim ? 0.55 : 1)
            .contentShape(Rectangle())
            .onTapGesture { act(e.id) { $0.primaryAction(at: Date()) } }
            .help(rowHelp(e))

            if c.showProgress && e.kind == .countdown && (e.state == .running || e.state == .paused) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(base.opacity(0.8))
                            .frame(width: g.size.width * (1 - e.progress(at: now)))
                    }
                }
                .frame(height: 2 * s)
                .padding(.leading, 14 * s)
            }
        }
        .padding(.vertical, 2 * s)
        .textShadow(c.textShadow)
        .contextMenu { rowMenu(e, config: c) }
    }

    /// Time label. A running timer showing tenths gets its own fast timeline so the
    /// rest of the widget keeps redrawing once a second.
    @ViewBuilder
    private func timeText(_ e: TimerEntry, now: Date) -> some View {
        if e.showTenths && e.state == .running && e.kind != .alarm {
            TimelineView(.periodic(from: e.startedAt ?? now, by: 0.1)) { ctx in
                Text(TimerFormat.display(e, at: ctx.date))
            }
        } else {
            Text(TimerFormat.display(e, at: now))
        }
    }

    @ViewBuilder
    private func stateIcon(_ e: TimerEntry, scale s: Double) -> some View {
        HStack(spacing: 4 * s) {
            if e.kind != .alarm && e.state == .paused {
                Button { act(e.id) { $0.reset() } } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10 * s, weight: .semibold))
                        .foregroundColor(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("Reset")
            }
            Image(systemName: stateSymbol(e))
                .font(.system(size: 10 * s, weight: .semibold))
                .foregroundColor(e.isRinging ? Color(hex: Palette.alert)! : .white.opacity(0.55))
                .frame(width: 14 * s)
        }
    }

    /// Symbol for what a click will do (alarms: on/off state).
    private func stateSymbol(_ e: TimerEntry) -> String {
        if e.isRinging { return "bell.slash.fill" }
        switch e.kind {
        case .alarm:
            return e.isArmed ? "bell.fill" : "bell.slash"
        case .countdown, .stopwatch:
            switch e.state {
            case .idle, .paused: return "play.fill"
            case .running:       return "pause.fill"
            case .done:          return "arrow.counterclockwise"
            }
        }
    }

    private func rowHelp(_ e: TimerEntry) -> String {
        if e.isRinging { return "Click to stop the alert" }
        switch e.kind {
        case .alarm: return e.isArmed ? "Click to turn the alarm off" : "Click to turn the alarm on"
        default:
            switch e.state {
            case .idle:    return "Click to start"
            case .running: return "Click to pause"
            case .paused:  return "Click to resume"
            case .done:    return "Click to reset"
            }
        }
    }

    private func act(_ id: UUID, _ change: (inout TimerEntry) -> Void) {
        appState.updateTimer(id, change)
    }

    // MARK: - Menus

    @ViewBuilder
    private func rowMenu(_ e: TimerEntry, config c: WidgetConfig) -> some View {
        if e.isRinging {
            Button("Stop Alert") { act(e.id) { $0.dismiss() } }
            if e.kind == .alarm {
                Button("Snooze \(e.snoozeMinutes) min") { act(e.id) { $0.snooze(at: Date()) } }
            }
            Divider()
        }
        switch e.kind {
        case .alarm:
            Button(e.isArmed ? "Turn Off" : "Turn On") { act(e.id) { $0.primaryAction(at: Date()) } }
        case .countdown, .stopwatch:
            switch e.state {
            case .idle:    Button("Start")  { act(e.id) { $0.start(at: Date()) } }
            case .running: Button("Pause")  { act(e.id) { $0.pause(at: Date()) } }
            case .paused:  Button("Resume") { act(e.id) { $0.start(at: Date()) } }
            case .done:    Button("Restart") { act(e.id) { $0.reset(); $0.start(at: Date()) } }
            }
            Button("Reset") { act(e.id) { $0.reset() } }
                .disabled(e.state == .idle)
        }
        Divider()
        Button("Edit \"\(e.name)\"…") { AppDelegate.shared?.openSettings(select: .timer(e.id)) }
        Button("Remove \"\(e.name)\"") { appState.removeTimer(e.id) }
        Divider()
        widgetMenu(c)
    }

    @ViewBuilder
    private func widgetMenu(_ c: WidgetConfig) -> some View {
        Menu("New Timer") {
            Button("Countdown") { addTimer(.countdown) }
            Button("Stopwatch") { addTimer(.stopwatch) }
            Button("Alarm")     { addTimer(.alarm) }
        }
        Button(c.collapsed ? "Expand" : "Collapse") { appState.toggleCollapsed(widgetID) }
        Button(windowManager.isEditing ? "Done Moving" : "Move / Resize…") { windowManager.toggleEditMode() }
        Divider()
        Button("Settings…") { AppDelegate.shared?.openSettings(select: .widget(widgetID)) }
        Button("About…")    { AppDelegate.shared?.openSettings(select: .about) }
        if appState.isAnyRinging {
            Button("Stop All Alerts") { appState.dismissAll() }
        }
        Divider()
        if appState.widgets.count > 1 {
            Button("Remove Widget") { appState.removeWidget(id: widgetID) }
        }
        Button("Quit") { NSApp.terminate(nil) }
    }

    private func addTimer(_ kind: TimerKind) {
        if let e = appState.addTimer(to: widgetID, kind: kind) {
            AppDelegate.shared?.openSettings(select: .timer(e.id))
        }
    }
}

/// Three diagonal lines — the classic bottom-right resize grip.
private struct ScaleGrip: View {
    let size: CGFloat
    var body: some View {
        Canvas { ctx, sz in
            for i in 1...3 {
                let o = sz.width * CGFloat(i) / 3.5
                var p = Path()
                p.move(to: CGPoint(x: sz.width, y: sz.height - o))
                p.addLine(to: CGPoint(x: sz.width - o, y: sz.height))
                ctx.stroke(p, with: .color(.white.opacity(0.6)), lineWidth: 1.2)
            }
        }
        .frame(width: size, height: size)
    }
}

extension Color {
    init?(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: hex).scanHexInt64(&int), hex.count == 6 || hex.count == 8 else { return nil }
        let r, g, b, a: Double
        switch hex.count {
        case 6:
            (r, g, b, a) = (Double((int >> 16) & 0xFF) / 255,
                            Double((int >> 8)  & 0xFF) / 255,
                            Double( int        & 0xFF) / 255, 1)
        default:
            (r, g, b, a) = (Double((int >> 24) & 0xFF) / 255,
                            Double((int >> 16) & 0xFF) / 255,
                            Double((int >> 8)  & 0xFF) / 255,
                            Double( int        & 0xFF) / 255)
        }
        self.init(red: r, green: g, blue: b, opacity: a)
    }

    /// "#RRGGBB" for this color (sRGB).
    var hexString: String? {
        guard let ns = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X",
                      Int((ns.redComponent   * 255).rounded()),
                      Int((ns.greenComponent * 255).rounded()),
                      Int((ns.blueComponent  * 255).rounded()))
    }
}
