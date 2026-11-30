// Copyright (c) 2026 LanDen Labs - Dennis Lang
import Foundation

/// Text formatting for timer rows. Pure functions so they can be unit tested.
public enum TimerFormat {

    /// True when the user's locale writes times as 24-hour.
    public static var localePrefers24Hour: Bool {
        let fmt = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "H"
        return !fmt.contains("a")
    }

    /// Formats a duration.
    /// - Parameters:
    ///   - roundUp: round partial seconds up (countdowns read 00:01 until they hit zero).
    ///   - tenths: append ".d" tenths of a second.
    public static func duration(_ seconds: TimeInterval, style: DurationStyle,
                                tenths: Bool = false, roundUp: Bool = false) -> String {
        let s = max(0, seconds)
        let totalTenths: Int
        let whole: Int
        if tenths {
            totalTenths = Int((s * 10).rounded(roundUp ? .up : .down))
            whole = totalTenths / 10
        } else {
            totalTenths = 0
            whole = Int(roundUp ? s.rounded(.up) : s.rounded(.down))
        }
        let h = whole / 3600, m = (whole % 3600) / 60, sec = whole % 60
        let suffix = tenths ? ".\(totalTenths % 10)" : ""

        switch style {
        case .auto:
            return h > 0
                ? String(format: "%d:%02d:%02d", h, m, sec) + suffix
                : String(format: "%02d:%02d", m, sec) + suffix
        case .hms:
            return String(format: "%02d:%02d:%02d", h, m, sec) + suffix
        case .compact:
            if h > 0 { return String(format: "%dh %02dm", h, m) }
            if m > 0 { return String(format: "%dm %02d", m, sec) + suffix + "s" }
            return "\(sec)" + suffix + "s"
        }
    }

    /// "09:00" or "9:00 AM".
    public static func clock(hour: Int, minute: Int, use24Hour: Bool) -> String {
        if use24Hour { return String(format: "%02d:%02d", hour, minute) }
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d %@", h12, minute, hour < 12 ? "AM" : "PM")
    }

    /// "in 3d 4h", "in 17h 08m", "in 5m 03s", "in 9s".
    public static func until(_ interval: TimeInterval) -> String {
        let t = Int(max(0, interval).rounded(.up))
        let d = t / 86400, h = (t % 86400) / 3600, m = (t % 3600) / 60, s = t % 60
        if d > 0 { return "in \(d)d \(h)h" }
        if h > 0 { return String(format: "in %dh %02dm", h, m) }
        if m > 0 { return String(format: "in %dm %02ds", m, s) }
        return "in \(s)s"
    }

    /// Short weekday names (Sun…Sat) for calendar weekdays 1…7.
    public static func weekdaySymbol(_ weekday: Int, calendar: Calendar = .current) -> String {
        let symbols = calendar.shortWeekdaySymbols
        guard (1...symbols.count).contains(weekday) else { return "?" }
        return symbols[weekday - 1]
    }

    /// Human description of an alarm's repeat days, e.g. "Mon Wed Fri".
    public static func repeatDescription(_ entry: TimerEntry, calendar: Calendar = .current) -> String {
        switch entry.alarmRepeat {
        case .custom:
            let days = entry.alarmDays.sorted()
            if days.isEmpty || days.count == 7 { return "Every day" }
            return days.map { weekdaySymbol($0, calendar: calendar) }.joined(separator: " ")
        default:
            return entry.alarmRepeat.label
        }
    }

    /// Main time text shown on the widget row.
    public static func display(_ e: TimerEntry, at now: Date) -> String {
        switch e.kind {
        case .countdown:
            if e.state == .done {
                let over = e.finishedAt.map { now.timeIntervalSince($0) } ?? 0
                return "+" + duration(over, style: e.durationStyle)
            }
            let value = e.state == .idle ? TimeInterval(e.durationSeconds) : e.remaining(at: now)
            return duration(value, style: e.durationStyle, tenths: e.showTenths, roundUp: !e.showTenths)
        case .stopwatch:
            return duration(e.elapsed(at: now), style: e.durationStyle, tenths: e.showTenths)
        case .alarm:
            return clock(hour: e.alarmHour, minute: e.alarmMinute, use24Hour: e.use24Hour)
        }
    }

    /// Secondary text (alarm "in 3h 12m" / "off" / "snoozed"), or nil.
    public static func detail(_ e: TimerEntry, at now: Date) -> String? {
        guard e.kind == .alarm else { return nil }
        if e.isRinging { return "ringing" }
        guard e.state == .running else { return "off" }
        guard e.showTimeUntil, let fire = e.effectiveFire else {
            return e.snoozeUntil != nil ? "snoozed" : nil
        }
        let text = until(fire.timeIntervalSince(now))
        return e.snoozeUntil != nil ? "snooze \(text)" : text
    }

    /// One-line summary for lists in Settings, e.g. "5m 00s", "stopwatch", "09:00 Weekdays".
    public static func summary(_ e: TimerEntry) -> String {
        switch e.kind {
        case .countdown:
            return duration(TimeInterval(e.durationSeconds), style: .compact) + (e.autoRepeat ? " ↻" : "")
        case .stopwatch:
            return "stopwatch"
        case .alarm:
            return clock(hour: e.alarmHour, minute: e.alarmMinute, use24Hour: e.use24Hour)
                + " " + repeatDescription(e)
        }
    }
}
