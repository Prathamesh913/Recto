import Foundation
import Testing
@testable import RectoCore

@Suite("Reading activity tracker and formatting")
struct ReadingActivityTests {
    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int = 0,
        _ minute: Int = 0,
        _ second: Int = 0
    ) throws -> Date {
        try #require(utc.date(from: DateComponents(
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )))
    }

    @Test("Caps idle gaps and ignores backward or jump-sized progression changes")
    func accumulatesBoundedProgress() throws {
        var tracker = ReadingActivityTracker(deviceId: "device-a")
        let start = try date(2026, 12, 15, 10, 0, 0)

        let pending = tracker.start(bookID: "book-1", progression: 0.10, at: start)
        #expect(pending == nil)
        tracker.activity(progression: 0.11, at: start.addingTimeInterval(30))
        tracker.activity(progression: 0.10, at: start.addingTimeInterval(60))
        tracker.activity(progression: 0.20, at: start.addingTimeInterval(75))
        tracker.activity(progression: 0.21, at: start.addingTimeInterval(100))
        tracker.activity(progression: 0.22, at: start.addingTimeInterval(400))

        let finished = tracker.finish(at: start.addingTimeInterval(410))
        let session = try #require(finished)
        #expect(session.bookId == "book-1")
        #expect(session.deviceId == "device-a")
        #expect(session.activeSeconds == 290)
        #expect(abs(session.progressionRead - 0.03) < 0.000_001)
        #expect(abs(session.startProgression - 0.10) < 0.000_001)
        #expect(abs(session.endProgression - 0.22) < 0.000_001)
        #expect(session.startedAtMs == Int64(start.timeIntervalSince1970 * 1000))
        #expect(session.endedAtMs == Int64(start.addingTimeInterval(410).timeIntervalSince1970 * 1000))
        #expect(tracker.finish(at: start.addingTimeInterval(420)) == nil)
    }

    @Test("Touch adds active time without changing read progress")
    func touchKeepsSessionAlive() throws {
        var tracker = ReadingActivityTracker(deviceId: "device-a")
        let start = try date(2026, 12, 15, 11, 0, 0)
        tracker.start(bookID: "book-1", progression: 0.50, at: start)
        tracker.touch(at: start.addingTimeInterval(45))
        tracker.activity(progression: 0.51, at: start.addingTimeInterval(60))
        tracker.touch(at: start.addingTimeInterval(90))
        let paused = tracker.pause(at: start.addingTimeInterval(100))
        let session = try #require(paused)
        #expect(session.activeSeconds == 100)
        #expect(abs(session.progressionRead - 0.01) < 0.000_001)
    }

    @Test("Pause and resume split sessions and drop stretches under ten seconds")
    func pauseResumeAndMinimum() throws {
        var tracker = ReadingActivityTracker(deviceId: "device-a")
        let start = try date(2026, 12, 15, 12, 0, 0)

        tracker.start(bookID: "book-1", progression: 0.10, at: start)
        tracker.activity(progression: 0.12, at: start.addingTimeInterval(15))
        let paused = tracker.pause(at: start.addingTimeInterval(20))
        let first = try #require(paused)
        #expect(first.activeSeconds == 20)
        #expect(first.bookId == "book-1")
        #expect(tracker.pause(at: start.addingTimeInterval(25)) == nil)

        tracker.resume(bookID: "book-1", progression: 0.12, at: start.addingTimeInterval(90))
        tracker.activity(progression: 0.125, at: start.addingTimeInterval(95))
        #expect(tracker.finish(at: start.addingTimeInterval(98)) == nil)
    }

    @Test("Starting another stretch returns the pending qualified session")
    func startReturnsPendingSession() throws {
        var tracker = ReadingActivityTracker(deviceId: "device-a")
        let start = try date(2026, 12, 15, 13, 0, 0)
        tracker.start(bookID: "book-1", progression: 0.20, at: start)
        tracker.touch(at: start.addingTimeInterval(30))
        let pendingSession = tracker.start(bookID: "book-2", progression: 0.05, at: start.addingTimeInterval(31))
        let pending = try #require(pendingSession)
        #expect(pending.bookId == "book-1")
        #expect(pending.activeSeconds == 31)
        tracker.touch(at: start.addingTimeInterval(50))
        let finished = tracker.finish(at: start.addingTimeInterval(51))
        let second = try #require(finished)
        #expect(second.bookId == "book-2")
        #expect(second.activeSeconds == 20)
    }

    @Test("Counts at most one full book of forward progress per session")
    func progressCap() throws {
        var tracker = ReadingActivityTracker(deviceId: "device-a")
        let start = try date(2026, 12, 15, 14, 0, 0)
        var time = start
        tracker.start(bookID: "book-1", progression: 0.0, at: time)
        for step in 1...10 {
            time = time.addingTimeInterval(1)
            tracker.activity(progression: Double(step) * 0.05, at: time)
        }
        time = time.addingTimeInterval(1)
        tracker.activity(progression: 0.0, at: time)
        for step in 1...20 {
            time = time.addingTimeInterval(1)
            tracker.activity(progression: Double(step) * 0.05, at: time)
        }
        let finished = tracker.finish(at: time.addingTimeInterval(1))
        let session = try #require(finished)
        #expect(session.progressionRead == 1.0)
    }

    @Test("Compact and spoken duration labels stay literal")
    func durationFormatting() {
        #expect(ReadingDurationFormatter.compact(0) == "0m")
        #expect(ReadingDurationFormatter.compact(-5) == "0m")
        #expect(ReadingDurationFormatter.compact(45) == "45s")
        #expect(ReadingDurationFormatter.compact(60) == "1m")
        #expect(ReadingDurationFormatter.compact(3_599) == "59m")
        #expect(ReadingDurationFormatter.compact(3_600) == "1h")
        #expect(ReadingDurationFormatter.compact(44_400) == "12h 20m")
        #expect(ReadingDurationFormatter.compact(86_400) == "1d")
        #expect(ReadingDurationFormatter.compact(93_600) == "1d 2h")
        #expect(ReadingDurationFormatter.spoken(0) == "0 seconds")
        #expect(ReadingDurationFormatter.spoken(60) == "1 minute")
        #expect(ReadingDurationFormatter.spoken(3_720) == "1 hour 2 minutes")
    }
}
