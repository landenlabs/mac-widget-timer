// Copyright (c) 2026 LanDen Labs - Dennis Lang
import Foundation
import CoreGraphics
import TimerCore

final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var widgets: [WidgetConfig] { didSet { scheduleSave() } }
    // Runtime — not persisted. Updated by each DesktopWindowManager for the ScreenMapView.
    @Published var widgetSizes: [UUID: CGSize] = [:]

    private var saveWork: DispatchWorkItem?

    // MARK: - Persistence

    private struct Persisted: Codable {
        var widgets: [WidgetConfig]
    }

    // Hardcoded rather than Bundle.main.bundleIdentifier: a bare SwiftPM
    // binary has no Info.plist and reports a nil identifier, while the
    // installed .app bundle reports "com.landenlabs.macwidgettimer" — the two
    // launch paths would otherwise read/write different settings files.
    static var fileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("MacWidgetTimer")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? Self.decoder.decode(Persisted.self, from: data),
           !saved.widgets.isEmpty {
            // Alerts don't carry over a relaunch: a sound left "ringing" in the
            // file would otherwise start again at login.
            widgets = saved.widgets.map { w in
                var w = w
                for i in w.timers.indices { w.timers[i].dismiss() }
                return w
            }
            return
        }
        // Keep an unreadable file instead of silently replacing it with defaults.
        if FileManager.default.fileExists(atPath: Self.fileURL.path) {
            let bad = Self.fileURL.deletingPathExtension().appendingPathExtension("unreadable.json")
            try? FileManager.default.removeItem(at: bad)
            try? FileManager.default.copyItem(at: Self.fileURL, to: bad)
            NSLog("MacWidgetTimer: could not read settings; saved a copy to \(bad.path)")
        }
        widgets = [Self.defaultWidget()]
        saveNow()
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// Coalesces bursts of changes (corner-drag scaling, typing) into one write.
    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        guard let data = try? Self.encoder.encode(Persisted(widgets: widgets)) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    static func defaultWidget(name: String = "Timers") -> WidgetConfig {
        var five = TimerEntry(name: "5 Min", kind: .countdown, color: Palette.rowColors[0], durationSeconds: 300)
        five.sound = "Glass"
        let stopwatch = TimerEntry(name: "Stopwatch", kind: .stopwatch, color: Palette.rowColors[1])
        let morning = TimerEntry(name: "Morning", kind: .alarm, color: Palette.rowColors[2],
                                 alarmHour: 9, alarmMinute: 0, alarmRepeat: .weekdays)
        let one = TimerEntry(name: "1 Min", kind: .countdown, color: Palette.rowColors[3], durationSeconds: 60)
        return WidgetConfig(name: name, timers: [five, stopwatch, morning, one])
    }

    // MARK: - Lookup

    func widget(_ id: UUID) -> WidgetConfig? { widgets.first { $0.id == id } }

    func widgetIndex(containingTimer timerID: UUID) -> Int? {
        widgets.firstIndex { $0.timers.contains { $0.id == timerID } }
    }

    // MARK: - Widget management

    @discardableResult
    func addWidget() -> WidgetConfig {
        var w = Self.defaultWidget(name: "Timers \(widgets.count + 1)")
        w.timers = [TimerEntry(name: "Timer", kind: .countdown, color: Palette.rowColors[0])]
        widgets = widgets + [w]
        return w
    }

    func removeWidget(id: UUID) {
        guard widgets.count > 1 else { return }
        widgets = widgets.filter { $0.id != id }
    }

    func updateWidget(_ id: UUID, _ change: (inout WidgetConfig) -> Void) {
        guard let idx = widgets.firstIndex(where: { $0.id == id }) else { return }
        var updated = widgets
        change(&updated[idx])
        if updated != widgets { widgets = updated }
    }

    func toggleCollapsed(_ id: UUID) {
        updateWidget(id) { $0.collapsed.toggle() }
    }

    func setFontScale(_ scale: Double, for id: UUID) {
        let r = WidgetConfig.fontScaleRange
        let clamped = (min(max(scale, r.lowerBound), r.upperBound) * 100).rounded() / 100
        updateWidget(id) { $0.fontScale = clamped }
    }

    // MARK: - Timer management

    @discardableResult
    func addTimer(to widgetID: UUID, kind: TimerKind = .countdown) -> TimerEntry? {
        guard let idx = widgets.firstIndex(where: { $0.id == widgetID }) else { return nil }
        let used = widgets[idx].timers.map(\.color)
        let entry = TimerEntry(name: kind == .alarm ? "Alarm" : kind == .stopwatch ? "Stopwatch" : "Timer",
                               kind: kind, color: Palette.next(after: used))
        var updated = widgets
        updated[idx].timers.append(entry)
        updated[idx].collapsed = false
        widgets = updated
        return entry
    }

    func removeTimers(from widgetID: UUID, at offsets: IndexSet) {
        updateWidget(widgetID) { $0.timers.remove(atOffsets: offsets) }
    }

    func removeTimer(_ timerID: UUID) {
        guard let wi = widgetIndex(containingTimer: timerID) else { return }
        var updated = widgets
        updated[wi].timers.removeAll { $0.id == timerID }
        widgets = updated
    }

    func moveTimers(in widgetID: UUID, from source: IndexSet, to destination: Int) {
        updateWidget(widgetID) { $0.timers.move(fromOffsets: source, toOffset: destination) }
    }

    /// Mutates one timer in place (start/pause/reset/…); no-op if unchanged.
    func updateTimer(_ timerID: UUID, _ change: (inout TimerEntry) -> Void) {
        guard let wi = widgetIndex(containingTimer: timerID),
              let ti = widgets[wi].timers.firstIndex(where: { $0.id == timerID }) else { return }
        var entry = widgets[wi].timers[ti]
        change(&entry)
        guard entry != widgets[wi].timers[ti] else { return }
        var updated = widgets
        updated[wi].timers[ti] = entry
        widgets = updated
    }

    /// Stops every ringing alert.
    func dismissAll() {
        var updated = widgets
        for wi in updated.indices {
            for ti in updated[wi].timers.indices { updated[wi].timers[ti].dismiss() }
        }
        if updated != widgets { widgets = updated }
    }

    var isAnyRinging: Bool { widgets.contains(where: \.isRinging) }

    // MARK: - Position

    func updatePosition(for widgetID: UUID, x: Double, y: Double) {
        updateWidget(widgetID) {
            $0.widgetX = x
            $0.widgetY = y
            $0.screenPositions[ScreenFingerprint.current] = ScreenPosition(x: x, y: y)
        }
    }
}
