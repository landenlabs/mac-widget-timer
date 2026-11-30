// Copyright (c) 2026 LanDen Labs - Dennis Lang
import XCTest
@testable import TimerCore

final class TimerEntryTests: XCTestCase {
    /// Fixed Gregorian calendar in UTC so weekday/time math is deterministic.
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// 2026-11-30 is a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0, month: Int = 11) -> Date {
        cal.date(from: DateComponents(year: 2026, month: month, day: day,
                                      hour: hour, minute: minute, second: second))!
    }

    // MARK: Countdown

    func testCountdownRunsPausesAndFires() {
        var t = TimerEntry(kind: .countdown, durationSeconds: 10)
        let t0 = date(30, 12, 0)
        t.primaryAction(at: t0)                                  // start
        XCTAssertEqual(t.state, .running)
        XCTAssertEqual(t.remaining(at: t0.addingTimeInterval(4)), 6, accuracy: 0.001)

        t.primaryAction(at: t0.addingTimeInterval(4))            // pause
        XCTAssertEqual(t.state, .paused)
        XCTAssertEqual(t.remaining(at: t0.addingTimeInterval(100)), 6, accuracy: 0.001)

        let resume = t0.addingTimeInterval(20)
        t.primaryAction(at: resume)                              // resume
        XCTAssertEqual(t.tick(at: resume.addingTimeInterval(5.9)), [])
        XCTAssertEqual(t.tick(at: resume.addingTimeInterval(6.1)), [.fired])
        XCTAssertEqual(t.state, .done)
        XCTAssertTrue(t.isRinging)
        XCTAssertEqual(t.finishedAt!.timeIntervalSince(resume), 6, accuracy: 0.001)

        t.primaryAction(at: resume.addingTimeInterval(7))        // stop alert, stays done
        XCTAssertFalse(t.isRinging)
        XCTAssertEqual(t.state, .done)
        t.primaryAction(at: resume.addingTimeInterval(8))        // reset
        XCTAssertEqual(t.state, .idle)
        XCTAssertEqual(t.remaining(at: resume), 10)
    }

    func testCountdownMissedWhileAsleepDoesNotRing() {
        var t = TimerEntry(kind: .countdown, durationSeconds: 60)
        let t0 = date(30, 12, 0)
        t.start(at: t0)
        XCTAssertEqual(t.tick(at: t0.addingTimeInterval(60 + TimerEntry.missedGrace + 5)), [.missed])
        XCTAssertEqual(t.state, .done)
        XCTAssertFalse(t.isRinging)
    }

    func testAutoRepeatRestartsAlignedToPeriod() {
        var t = TimerEntry(kind: .countdown, durationSeconds: 10)
        t.autoRepeat = true
        let t0 = date(30, 12, 0)
        t.start(at: t0)
        XCTAssertEqual(t.tick(at: t0.addingTimeInterval(10.2)), [.fired])
        XCTAssertEqual(t.state, .running)
        XCTAssertEqual(t.startedAt, t0.addingTimeInterval(10))
        // Asleep for 35 s more: skip whole periods, keep phase.
        t.dismiss()
        XCTAssertEqual(t.tick(at: t0.addingTimeInterval(45)), [.fired])
        XCTAssertEqual(t.startedAt, t0.addingTimeInterval(40))
    }

    func testAlertStopsAfterAlertSeconds() {
        var t = TimerEntry(kind: .countdown, durationSeconds: 1)
        t.alertSeconds = 5
        let t0 = date(30, 12, 0)
        t.start(at: t0)
        XCTAssertEqual(t.tick(at: t0.addingTimeInterval(1)), [.fired])
        XCTAssertEqual(t.tick(at: t0.addingTimeInterval(5)), [])
        XCTAssertEqual(t.tick(at: t0.addingTimeInterval(6.1)), [.ringEnded])
        XCTAssertFalse(t.isRinging)

        t.reset()
        t.alertSeconds = 0                                     // until stopped
        t.start(at: t0)
        _ = t.tick(at: t0.addingTimeInterval(1))
        XCTAssertEqual(t.tick(at: t0.addingTimeInterval(3600)), [])
        XCTAssertTrue(t.isRinging)
    }

    // MARK: Stopwatch

    func testStopwatchAccumulatesAcrossPauses() {
        var t = TimerEntry(kind: .stopwatch)
        let t0 = date(30, 12, 0)
        t.primaryAction(at: t0)
        t.primaryAction(at: t0.addingTimeInterval(3))
        t.primaryAction(at: t0.addingTimeInterval(10))
        XCTAssertEqual(t.elapsed(at: t0.addingTimeInterval(12.5)), 5.5, accuracy: 0.001)
        XCTAssertEqual(t.tick(at: t0.addingTimeInterval(99999)), [])
        t.reset()
        XCTAssertEqual(t.elapsed(at: t0), 0)
        XCTAssertEqual(t.state, .idle)
    }

    // MARK: Alarm

    func testAlarmNextOccurrenceRespectsRepeat() {
        var a = TimerEntry(kind: .alarm, alarmHour: 9, alarmMinute: 0, alarmRepeat: .daily)
        let mon0800 = date(30, 8, 0)
        let mon1000 = date(30, 10, 0)
        XCTAssertEqual(a.nextOccurrence(after: mon0800, calendar: cal), date(30, 9, 0))
        XCTAssertEqual(a.nextOccurrence(after: mon1000, calendar: cal), date(1, 9, 0, month: 12))

        a.alarmRepeat = .weekends                                   // next Saturday 5 Dec
        XCTAssertEqual(a.nextOccurrence(after: mon1000, calendar: cal), date(5, 9, 0, month: 12))

        a.alarmRepeat = .custom
        a.alarmDays = [4]                                           // Wednesday 2 Dec
        XCTAssertEqual(a.nextOccurrence(after: mon1000, calendar: cal), date(2, 9, 0, month: 12))

        a.alarmDays = [2]                                           // Monday, already passed today
        XCTAssertEqual(a.nextOccurrence(after: mon1000, calendar: cal), date(7, 9, 0, month: 12))

        // Exactly at the alarm time counts as passed (strictly after).
        a.alarmRepeat = .daily
        XCTAssertEqual(a.nextOccurrence(after: date(30, 9, 0), calendar: cal), date(1, 9, 0, month: 12))
    }

    func testDailyAlarmFiresAndRearms() {
        var a = TimerEntry(kind: .alarm, alarmHour: 9, alarmMinute: 0, alarmRepeat: .daily)
        a.arm(at: date(30, 8, 0), calendar: cal)
        XCTAssertTrue(a.isArmed)
        XCTAssertEqual(a.tick(at: date(30, 8, 59, 59), calendar: cal), [])
        XCTAssertEqual(a.tick(at: date(30, 9, 0, 0), calendar: cal), [.fired])
        XCTAssertTrue(a.isRinging)
        XCTAssertTrue(a.isArmed)
        XCTAssertEqual(a.nextFire, date(1, 9, 0, month: 12))
        // Doesn't fire twice.
        XCTAssertEqual(a.tick(at: date(30, 9, 0, 30), calendar: cal), [])
    }

    func testOnceAlarmDisarmsAfterFiring() {
        var a = TimerEntry(kind: .alarm, alarmHour: 9, alarmMinute: 0, alarmRepeat: .once)
        a.arm(at: date(30, 8, 0), calendar: cal)
        XCTAssertEqual(a.tick(at: date(30, 9, 0, 1), calendar: cal), [.fired])
        XCTAssertFalse(a.isArmed)
        XCTAssertTrue(a.isRinging)
        XCTAssertNil(a.nextFire)
    }

    func testSnoozeRingsAgainAndKeepsSchedule() {
        var a = TimerEntry(kind: .alarm, alarmHour: 9, alarmMinute: 0, alarmRepeat: .once)
        a.snoozeMinutes = 5
        a.arm(at: date(30, 8, 0), calendar: cal)
        _ = a.tick(at: date(30, 9, 0), calendar: cal)
        a.snooze(at: date(30, 9, 1))
        XCTAssertFalse(a.isRinging)
        XCTAssertTrue(a.isArmed)                                    // once-alarm re-armed for the snooze
        XCTAssertEqual(a.effectiveFire, date(30, 9, 6))
        XCTAssertEqual(a.tick(at: date(30, 9, 5, 59), calendar: cal), [])
        XCTAssertEqual(a.tick(at: date(30, 9, 6), calendar: cal), [.fired])
        XCTAssertNil(a.snoozeUntil)
        XCTAssertFalse(a.isArmed)
    }

    func testChangingAlarmTimeReschedules() {
        var a = TimerEntry(kind: .alarm, alarmHour: 9, alarmMinute: 0, alarmRepeat: .daily)
        a.arm(at: date(30, 8, 0), calendar: cal)
        a.alarmHour = 8
        a.alarmMinute = 30
        XCTAssertEqual(a.tick(at: date(30, 8, 10), calendar: cal), [])
        XCTAssertEqual(a.nextFire, date(30, 8, 30))
    }

    func testMissedAlarmAfterSleepDoesNotRing() {
        var a = TimerEntry(kind: .alarm, alarmHour: 9, alarmMinute: 0, alarmRepeat: .daily)
        a.arm(at: date(30, 8, 0), calendar: cal)
        XCTAssertEqual(a.tick(at: date(30, 11, 0), calendar: cal), [.missed])
        XCTAssertFalse(a.isRinging)
        XCTAssertEqual(a.nextFire, date(1, 9, 0, month: 12))
    }

    func testChangeKindResetsState() {
        var t = TimerEntry(kind: .countdown, durationSeconds: 10)
        t.start(at: date(30, 8, 0))
        t.changeKind(to: .alarm)
        XCTAssertEqual(t.kind, .alarm)
        XCTAssertEqual(t.state, .idle)
        XCTAssertNil(t.startedAt)
        t.arm(at: date(30, 8, 0), calendar: cal)
        t.changeKind(to: .stopwatch)
        XCTAssertEqual(t.state, .idle)
        XCTAssertNil(t.nextFire)
    }

    // MARK: Codable

    func testRoundTripAndTolerantDecode() throws {
        var t = TimerEntry(name: "Tea", kind: .countdown, durationSeconds: 180)
        t.start(at: date(30, 8, 0))
        let data = try JSONEncoder().encode(t)
        XCTAssertEqual(try JSONDecoder().decode(TimerEntry.self, from: data), t)

        let partial = #"{"name":"Old","kind":"alarm","alarmHour":7}"#.data(using: .utf8)!
        let old = try JSONDecoder().decode(TimerEntry.self, from: partial)
        XCTAssertEqual(old.name, "Old")
        XCTAssertEqual(old.kind, .alarm)
        XCTAssertEqual(old.alarmHour, 7)
        XCTAssertEqual(old.alarmMinute, 0)
        XCTAssertEqual(old.state, .idle)

        // Running without a start time is repaired to paused.
        let broken = #"{"kind":"stopwatch","state":"running","accumulated":12}"#.data(using: .utf8)!
        let fixed = try JSONDecoder().decode(TimerEntry.self, from: broken)
        XCTAssertEqual(fixed.state, .paused)
        XCTAssertEqual(fixed.elapsed(at: Date()), 12)
    }
}

final class TimerFormatTests: XCTestCase {
    func testDurationStyles() {
        XCTAssertEqual(TimerFormat.duration(300, style: .auto), "05:00")
        XCTAssertEqual(TimerFormat.duration(3905, style: .auto), "1:05:05")
        XCTAssertEqual(TimerFormat.duration(65, style: .hms), "00:01:05")
        XCTAssertEqual(TimerFormat.duration(65, style: .compact), "1m 05s")
        XCTAssertEqual(TimerFormat.duration(3900, style: .compact), "1h 05m")
        XCTAssertEqual(TimerFormat.duration(9, style: .compact), "9s")
        XCTAssertEqual(TimerFormat.duration(-3, style: .auto), "00:00")
    }

    func testRoundingAndTenths() {
        XCTAssertEqual(TimerFormat.duration(4.2, style: .auto, roundUp: true), "00:05")
        XCTAssertEqual(TimerFormat.duration(4.2, style: .auto), "00:04")
        XCTAssertEqual(TimerFormat.duration(4.27, style: .auto, tenths: true), "00:04.2")
        XCTAssertEqual(TimerFormat.duration(64.27, style: .compact, tenths: true), "1m 04.2s")
    }

    func testClockAndUntil() {
        XCTAssertEqual(TimerFormat.clock(hour: 9, minute: 5, use24Hour: true), "09:05")
        XCTAssertEqual(TimerFormat.clock(hour: 0, minute: 5, use24Hour: false), "12:05 AM")
        XCTAssertEqual(TimerFormat.clock(hour: 13, minute: 30, use24Hour: false), "1:30 PM")
        XCTAssertEqual(TimerFormat.until(9), "in 9s")
        XCTAssertEqual(TimerFormat.until(303), "in 5m 03s")
        XCTAssertEqual(TimerFormat.until(17 * 3600 + 8 * 60), "in 17h 08m")
        XCTAssertEqual(TimerFormat.until(3 * 86400 + 4 * 3600 + 5), "in 3d 4h")
    }

    func testDisplay() {
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        var c = TimerEntry(kind: .countdown, durationSeconds: 300)
        XCTAssertEqual(TimerFormat.display(c, at: t0), "05:00")
        c.start(at: t0)
        XCTAssertEqual(TimerFormat.display(c, at: t0.addingTimeInterval(0.5)), "05:00")
        XCTAssertEqual(TimerFormat.display(c, at: t0.addingTimeInterval(1.5)), "04:59")
        c.tick(at: t0.addingTimeInterval(300))
        XCTAssertEqual(TimerFormat.display(c, at: t0.addingTimeInterval(312)), "+00:12")

        var a = TimerEntry(kind: .alarm, alarmHour: 9, alarmMinute: 0)
        a.use24Hour = true
        XCTAssertEqual(TimerFormat.display(a, at: t0), "09:00")
        XCTAssertEqual(TimerFormat.detail(a, at: t0), "off")
    }
}
