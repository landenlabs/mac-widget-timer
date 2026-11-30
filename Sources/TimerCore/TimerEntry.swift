// Copyright (c) 2026 LanDen Labs - Dennis Lang
import Foundation

/// What a timer row does.
public enum TimerKind: String, Codable, CaseIterable, Sendable {
    case countdown   // counts down from a set duration to zero, then fires
    case stopwatch   // counts up from zero
    case alarm       // fires at a time of day (once, daily, or on chosen weekdays)

    public var label: String {
        switch self {
        case .countdown: return "Countdown"
        case .stopwatch: return "Stopwatch"
        case .alarm:     return "Alarm"
        }
    }

    /// SF Symbol name for the kind.
    public var symbol: String {
        switch self {
        case .countdown: return "timer"
        case .stopwatch: return "stopwatch"
        case .alarm:     return "alarm"
        }
    }
}

/// Run state of a timer. For alarms `.running` means "armed" and `.idle` means "off".
public enum TimerRunState: String, Codable, Sendable {
    case idle, running, paused, done
}

/// Which days an alarm repeats on.
public enum AlarmRepeat: String, Codable, CaseIterable, Sendable {
    case once, daily, weekdays, weekends, custom

    public var label: String {
        switch self {
        case .once:     return "Once"
        case .daily:    return "Every day"
        case .weekdays: return "Weekdays"
        case .weekends: return "Weekends"
        case .custom:   return "Custom"
        }
    }
}

/// How durations (countdown remaining, stopwatch elapsed) are written.
public enum DurationStyle: String, Codable, CaseIterable, Sendable {
    case auto      // 05:00, 1:05:00 once past an hour
    case hms       // always 00:05:00
    case compact   // 5m 00s, 1h 05m

    public var label: String {
        switch self {
        case .auto:    return "Auto (MM:SS)"
        case .hms:     return "HH:MM:SS"
        case .compact: return "1h 05m"
        }
    }
}

/// What happened during a `tick`.
public enum TimerEvent: Equatable, Sendable {
    /// The timer reached its target and started ringing.
    case fired
    /// The target passed while the app wasn't watching (sleep, quit) by more
    /// than the grace period; state was advanced without ringing.
    case missed
    /// The alert ran for its configured length and stopped by itself.
    case ringEnded
}

public struct TimerEntry: Identifiable, Codable, Equatable, Sendable {
    // MARK: Configuration (persisted)

    public var id: UUID
    public var name: String
    public var kind: TimerKind
    /// Row color as "#RRGGBB".
    public var color: String

    // Countdown
    public var durationSeconds: Int
    /// Restart automatically when the countdown reaches zero (interval timer).
    public var autoRepeat: Bool

    // Alarm
    public var alarmHour: Int
    public var alarmMinute: Int
    public var alarmRepeat: AlarmRepeat
    /// Calendar weekdays (1 = Sunday … 7 = Saturday) used when `alarmRepeat == .custom`.
    public var alarmDays: [Int]
    public var snoozeMinutes: Int
    /// Show "in 3h 12m" after the alarm time.
    public var showTimeUntil: Bool
    public var use24Hour: Bool

    // Display
    public var durationStyle: DurationStyle
    public var showTenths: Bool

    // On completion
    /// "" = silent, a system sound name ("Glass"), or an absolute path to a sound file.
    public var sound: String
    /// Keep replaying the sound while ringing.
    public var repeatSound: Bool
    public var flash: Bool
    public var notify: Bool
    /// Seconds to ring before stopping by itself; 0 = until dismissed.
    public var alertSeconds: Int

    // MARK: Runtime state (persisted so timers survive a relaunch)

    public var state: TimerRunState
    public var startedAt: Date?
    /// Elapsed time banked before the current run segment (pauses).
    public var accumulated: TimeInterval
    /// When the countdown reached zero (drives the "+00:12" overtime display).
    public var finishedAt: Date?
    /// Next scheduled alarm time while armed.
    public var nextFire: Date?
    /// Schedule `nextFire` was computed for; a mismatch means the alarm settings changed.
    public var scheduledFor: String?
    public var snoozeUntil: Date?
    public var isRinging: Bool
    public var ringStartedAt: Date?

    /// A target more than this far in the past is treated as missed, not rung.
    public static let missedGrace: TimeInterval = 60

    public init(name: String = "Timer",
                kind: TimerKind = .countdown,
                color: String = "#A6E3A1",
                durationSeconds: Int = 300,
                alarmHour: Int = 9,
                alarmMinute: Int = 0,
                alarmRepeat: AlarmRepeat = .daily) {
        self.id = UUID()
        self.name = name
        self.kind = kind
        self.color = color
        self.durationSeconds = durationSeconds
        self.autoRepeat = false
        self.alarmHour = alarmHour
        self.alarmMinute = alarmMinute
        self.alarmRepeat = alarmRepeat
        self.alarmDays = [2, 3, 4, 5, 6]
        self.snoozeMinutes = 5
        self.showTimeUntil = true
        self.use24Hour = TimerFormat.localePrefers24Hour
        self.durationStyle = .auto
        self.showTenths = false
        self.sound = "Glass"
        self.repeatSound = true
        self.flash = true
        self.notify = true
        self.alertSeconds = 60
        self.state = .idle
        self.startedAt = nil
        self.accumulated = 0
        self.finishedAt = nil
        self.nextFire = nil
        self.scheduledFor = nil
        self.snoozeUntil = nil
        self.isRinging = false
        self.ringStartedAt = nil
    }

    // MARK: Queries

    public func elapsed(at now: Date) -> TimeInterval {
        guard state == .running, let s = startedAt else { return accumulated }
        return max(0, accumulated + now.timeIntervalSince(s))
    }

    public func remaining(at now: Date) -> TimeInterval {
        max(0, TimeInterval(durationSeconds) - elapsed(at: now))
    }

    /// Fraction 0…1 of the countdown that has run (for a progress bar).
    public func progress(at now: Date) -> Double {
        guard kind == .countdown, durationSeconds > 0 else { return 0 }
        if state == .done { return 1 }
        return min(1, elapsed(at: now) / TimeInterval(durationSeconds))
    }

    /// True for alarms that are on (armed).
    public var isArmed: Bool { kind == .alarm && state == .running }

    /// When the alarm will next ring (snooze wins over the regular schedule).
    public var effectiveFire: Date? { snoozeUntil ?? nextFire }

    /// Key describing the alarm schedule; when it changes the next fire time is recomputed.
    public var scheduleKey: String {
        "\(alarmHour):\(alarmMinute):\(alarmRepeat.rawValue):\(alarmDays.sorted())"
    }

    public func allows(weekday: Int) -> Bool {
        switch alarmRepeat {
        case .once, .daily: return true
        case .weekdays:     return (2...6).contains(weekday)
        case .weekends:     return weekday == 1 || weekday == 7
        case .custom:       return alarmDays.isEmpty || alarmDays.contains(weekday)
        }
    }

    /// First alarm time strictly after `date` on an allowed day.
    public func nextOccurrence(after date: Date, calendar: Calendar = .current) -> Date? {
        let startOfDay = calendar.startOfDay(for: date)
        for offset in 0...8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: startOfDay),
                  let candidate = calendar.date(bySettingHour: alarmHour, minute: alarmMinute,
                                                second: 0, of: day)
            else { continue }
            if candidate > date && allows(weekday: calendar.component(.weekday, from: candidate)) {
                return candidate
            }
        }
        return nil
    }

    // MARK: Control

    /// Single click on the row: the most likely next action for the current state.
    public mutating func primaryAction(at now: Date, calendar: Calendar = .current) {
        if isRinging { dismiss(); return }
        switch kind {
        case .countdown, .stopwatch:
            switch state {
            case .idle:    start(at: now)
            case .running: pause(at: now)
            case .paused:  start(at: now)
            case .done:    reset()
            }
        case .alarm:
            state == .running ? disarm() : arm(at: now, calendar: calendar)
        }
    }

    /// Start from idle/done, or resume from paused.
    public mutating func start(at now: Date) {
        if kind == .alarm { arm(at: now); return }
        if state == .done { reset() }
        if state == .running { return }
        if state == .idle { accumulated = 0 }
        startedAt = now
        finishedAt = nil
        state = .running
    }

    public mutating func pause(at now: Date) {
        guard state == .running, kind != .alarm else { return }
        accumulated = elapsed(at: now)
        startedAt = nil
        state = .paused
    }

    public mutating func reset() {
        if kind == .alarm { disarm(); return }
        state = .idle
        startedAt = nil
        accumulated = 0
        finishedAt = nil
        isRinging = false
        ringStartedAt = nil
    }

    public mutating func arm(at now: Date, calendar: Calendar = .current) {
        guard kind == .alarm else { return }
        state = .running
        snoozeUntil = nil
        nextFire = nextOccurrence(after: now, calendar: calendar)
        scheduledFor = scheduleKey
    }

    public mutating func disarm() {
        guard kind == .alarm else { return }
        state = .idle
        nextFire = nil
        scheduledFor = nil
        snoozeUntil = nil
        isRinging = false
        ringStartedAt = nil
    }

    /// Stop the alert. The timer keeps its state (done countdown, armed alarm).
    public mutating func dismiss() {
        isRinging = false
        ringStartedAt = nil
    }

    /// Stop ringing and ring again in `snoozeMinutes`. Alarms only.
    public mutating func snooze(at now: Date) {
        guard kind == .alarm, isRinging else { return }
        dismiss()
        if state != .running {   // a one-time alarm disarms itself when it fires
            state = .running
            nextFire = nil
            scheduledFor = scheduleKey
        }
        snoozeUntil = now.addingTimeInterval(TimeInterval(max(1, snoozeMinutes) * 60))
    }

    /// Called when the user changes the timer type in settings.
    public mutating func changeKind(to newKind: TimerKind) {
        guard newKind != kind else { return }
        dismiss()
        if kind == .alarm { disarm() } else { reset() }
        kind = newKind
        reset()
    }

    // MARK: Tick

    /// Advance the timer to `now`. Returns events the UI should react to.
    @discardableResult
    public mutating func tick(at now: Date, calendar: Calendar = .current) -> [TimerEvent] {
        var events: [TimerEvent] = []

        if isRinging, alertSeconds > 0, let rs = ringStartedAt,
           now.timeIntervalSince(rs) >= TimeInterval(alertSeconds) {
            dismiss()
            events.append(.ringEnded)
        }

        switch kind {
        case .countdown:
            guard state == .running, let s = startedAt else { break }
            let duration = TimeInterval(max(0, durationSeconds))
            let fireTime = s.addingTimeInterval(duration - accumulated)
            guard now >= fireTime else { break }
            let late = now.timeIntervalSince(fireTime)

            if autoRepeat && duration >= 1 {
                // Restart from the moment it hit zero, skipping whole periods
                // that passed while the app wasn't running.
                let periods = floor(late / duration)
                startedAt = fireTime.addingTimeInterval(periods * duration)
                accumulated = 0
            } else {
                state = .done
                startedAt = nil
                accumulated = duration
                finishedAt = fireTime
            }
            events.append(ring(at: now, late: late))

        case .stopwatch:
            break

        case .alarm:
            guard state == .running else { break }
            if scheduledFor != scheduleKey {
                // Settings changed: recompute (a pending snooze still wins).
                nextFire = nextOccurrence(after: now, calendar: calendar)
                scheduledFor = scheduleKey
            }
            if nextFire == nil && snoozeUntil == nil {
                nextFire = nextOccurrence(after: now, calendar: calendar)
            }
            guard let fire = effectiveFire, now >= fire else { break }
            let late = now.timeIntervalSince(fire)
            snoozeUntil = nil
            if alarmRepeat == .once {
                state = .idle
                nextFire = nil
                scheduledFor = nil
            } else {
                nextFire = nextOccurrence(after: now, calendar: calendar)
            }
            events.append(ring(at: now, late: late))
        }
        return events
    }

    private mutating func ring(at now: Date, late: TimeInterval) -> TimerEvent {
        guard late <= Self.missedGrace else { return .missed }
        isRinging = true
        ringStartedAt = now
        return .fired
    }

    // MARK: Codable (tolerant of missing keys so older settings files still load)

    enum CodingKeys: String, CodingKey {
        case id, name, kind, color, durationSeconds, autoRepeat
        case alarmHour, alarmMinute, alarmRepeat, alarmDays, snoozeMinutes, showTimeUntil, use24Hour
        case durationStyle, showTenths
        case sound, repeatSound, flash, notify, alertSeconds
        case state, startedAt, accumulated, finishedAt, nextFire, scheduledFor, snoozeUntil
        case isRinging, ringStartedAt
    }

    public init(from decoder: Decoder) throws {
        let d = TimerEntry()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id              = try c.decodeIfPresent(UUID.self,          forKey: .id)              ?? UUID()
        name            = try c.decodeIfPresent(String.self,        forKey: .name)            ?? d.name
        kind            = try c.decodeIfPresent(TimerKind.self,     forKey: .kind)            ?? d.kind
        color           = try c.decodeIfPresent(String.self,        forKey: .color)           ?? d.color
        durationSeconds = try c.decodeIfPresent(Int.self,           forKey: .durationSeconds) ?? d.durationSeconds
        autoRepeat      = try c.decodeIfPresent(Bool.self,          forKey: .autoRepeat)      ?? d.autoRepeat
        alarmHour       = try c.decodeIfPresent(Int.self,           forKey: .alarmHour)       ?? d.alarmHour
        alarmMinute     = try c.decodeIfPresent(Int.self,           forKey: .alarmMinute)     ?? d.alarmMinute
        alarmRepeat     = try c.decodeIfPresent(AlarmRepeat.self,   forKey: .alarmRepeat)     ?? d.alarmRepeat
        alarmDays       = try c.decodeIfPresent([Int].self,         forKey: .alarmDays)       ?? d.alarmDays
        snoozeMinutes   = try c.decodeIfPresent(Int.self,           forKey: .snoozeMinutes)   ?? d.snoozeMinutes
        showTimeUntil   = try c.decodeIfPresent(Bool.self,          forKey: .showTimeUntil)   ?? d.showTimeUntil
        use24Hour       = try c.decodeIfPresent(Bool.self,          forKey: .use24Hour)       ?? d.use24Hour
        durationStyle   = try c.decodeIfPresent(DurationStyle.self, forKey: .durationStyle)   ?? d.durationStyle
        showTenths      = try c.decodeIfPresent(Bool.self,          forKey: .showTenths)      ?? d.showTenths
        sound           = try c.decodeIfPresent(String.self,        forKey: .sound)           ?? d.sound
        repeatSound     = try c.decodeIfPresent(Bool.self,          forKey: .repeatSound)     ?? d.repeatSound
        flash           = try c.decodeIfPresent(Bool.self,          forKey: .flash)           ?? d.flash
        notify          = try c.decodeIfPresent(Bool.self,          forKey: .notify)          ?? d.notify
        alertSeconds    = try c.decodeIfPresent(Int.self,           forKey: .alertSeconds)    ?? d.alertSeconds
        state           = try c.decodeIfPresent(TimerRunState.self, forKey: .state)           ?? .idle
        startedAt       = try c.decodeIfPresent(Date.self,          forKey: .startedAt)
        accumulated     = try c.decodeIfPresent(Double.self,        forKey: .accumulated)     ?? 0
        finishedAt      = try c.decodeIfPresent(Date.self,          forKey: .finishedAt)
        nextFire        = try c.decodeIfPresent(Date.self,          forKey: .nextFire)
        scheduledFor    = try c.decodeIfPresent(String.self,        forKey: .scheduledFor)
        snoozeUntil     = try c.decodeIfPresent(Date.self,          forKey: .snoozeUntil)
        isRinging       = try c.decodeIfPresent(Bool.self,          forKey: .isRinging)       ?? false
        ringStartedAt   = try c.decodeIfPresent(Date.self,          forKey: .ringStartedAt)
        // A timer saved mid-run must have a start time; repair rather than crash later.
        if state == .running && kind != .alarm && startedAt == nil { state = .paused }
    }
}
