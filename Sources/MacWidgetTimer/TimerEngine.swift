// Copyright (c) 2026 LanDen Labs - Dennis Lang
import AppKit
import Combine
import TimerCore
import UserNotifications

/// Drives every timer: advances state a few times a second, fires alerts,
/// and keeps sounds in step with which timers are ringing.
final class TimerEngine {
    static let shared = TimerEngine()

    private let appState = AppState.shared
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?

    func start() {
        Notifier.installDelegate()
        Notifier.requestAuthorizationIfNeeded(for: appState.widgets)
        tick()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // Catch up immediately after sleep instead of waiting for the next tick.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let o = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        SoundPlayer.shared.stopAll()
    }

    private func tick() {
        let now = Date()
        var widgets = appState.widgets
        var fired: [(TimerEntry, WidgetConfig)] = []

        for wi in widgets.indices {
            for ti in widgets[wi].timers.indices {
                let events = widgets[wi].timers[ti].tick(at: now)
                if events.contains(.fired) { fired.append((widgets[wi].timers[ti], widgets[wi])) }
            }
        }
        if widgets != appState.widgets { appState.widgets = widgets }

        for (entry, widget) in fired {
            if !entry.repeatSound { SoundPlayer.shared.playOnce(entry.sound) }
            if entry.notify { Notifier.post(entry: entry, widgetName: widget.name) }
        }
        SoundPlayer.shared.sync(looping: widgets.flatMap(\.timers).filter { $0.isRinging && $0.repeatSound })
    }
}

// MARK: - Sound

/// Plays system sounds ("Glass") or sound files (absolute path).
final class SoundPlayer {
    static let shared = SoundPlayer()

    static let systemSounds: [String] = {
        let dir = URL(fileURLWithPath: "/System/Library/Sounds")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        let list = names.map { ($0 as NSString).deletingPathExtension }.sorted()
        return list.isEmpty
            ? ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse",
               "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]
            : list
    }()

    /// Looping sounds keyed by timer id.
    private var looping: [UUID: NSSound] = [:]
    /// One-shot sounds kept alive until they finish.
    private var oneShots: [NSSound] = []

    static func makeSound(_ spec: String) -> NSSound? {
        guard !spec.isEmpty else { return nil }
        if spec.hasPrefix("/") {
            return NSSound(contentsOf: URL(fileURLWithPath: spec), byReference: true)
        }
        return NSSound(named: NSSound.Name(spec))?.copy() as? NSSound
    }

    func playOnce(_ spec: String) {
        guard let s = Self.makeSound(spec) else { return }
        oneShots.removeAll { !$0.isPlaying }
        s.play()
        oneShots.append(s)
    }

    /// Preview from Settings.
    func test(_ spec: String) {
        oneShots.forEach { $0.stop() }
        if spec.isEmpty { NSSound.beep(); return }
        playOnce(spec)
    }

    /// Start loops for newly ringing timers and stop loops for timers that stopped.
    func sync(looping ringing: [TimerEntry]) {
        let wanted = Dictionary(ringing.map { ($0.id, $0.sound) }, uniquingKeysWith: { a, _ in a })
        for (id, sound) in looping where wanted[id] == nil {
            sound.stop()
            looping.removeValue(forKey: id)
        }
        for (id, spec) in wanted where looping[id] == nil {
            guard let s = Self.makeSound(spec) else { continue }
            s.loops = true
            s.play()
            looping[id] = s
        }
    }

    func stopAll() {
        looping.values.forEach { $0.stop() }
        looping.removeAll()
        oneShots.forEach { $0.stop() }
        oneShots.removeAll()
    }
}

// MARK: - Notifications

/// macOS notifications. UNUserNotificationCenter needs a real .app bundle
/// (it traps in a bare SwiftPM binary), so everything is gated on that.
enum Notifier {
    static var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    /// Shows banners even while the app is frontmost (e.g. Settings is open).
    private final class Presenter: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(_ center: UNUserNotificationCenter,
                                    willPresent notification: UNNotification,
                                    withCompletionHandler completionHandler:
                                        @escaping (UNNotificationPresentationOptions) -> Void) {
            completionHandler([.banner, .list])   // the widget plays its own sound
        }
    }
    private static let presenter = Presenter()

    static func installDelegate() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().delegate = presenter
    }

    static func requestAuthorizationIfNeeded(for widgets: [WidgetConfig]) {
        guard isAvailable, widgets.flatMap(\.timers).contains(where: \.notify) else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error { NSLog("MacWidgetTimer: notification authorization failed: \(error)") }
        }
    }

    static func post(entry: TimerEntry, widgetName: String) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        switch entry.kind {
        case .countdown:
            content.title = "\(entry.name) — time's up"
            content.body = TimerFormat.duration(TimeInterval(entry.durationSeconds), style: .compact)
                + (entry.autoRepeat ? " · restarted" : "") + " · \(widgetName)"
        case .alarm:
            content.title = "⏰ \(entry.name)"
            content.body = TimerFormat.clock(hour: entry.alarmHour, minute: entry.alarmMinute,
                                             use24Hour: entry.use24Hour) + " · \(widgetName)"
        case .stopwatch:
            return
        }
        let request = UNNotificationRequest(identifier: entry.id.uuidString, content: content, trigger: nil)
        let center = UNUserNotificationCenter.current()
        // Asks only the first time; later calls return the stored answer.
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            center.add(request) { error in
                if let error { NSLog("MacWidgetTimer: notification failed: \(error)") }
            }
        }
    }
}
