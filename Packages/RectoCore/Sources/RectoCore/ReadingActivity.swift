import Foundation

/// Central limits for local reading activity tracking. Changing a value here
/// changes both the reader tracker and every derived statistic consistently.
public enum ReadingActivityPolicy {
    /// Shortest stretch persisted as a reading session.
    public static let minimumSessionSeconds: Int = 10
    /// Largest gap between reading events that can count as active time.
    public static let idleGapCapSeconds: TimeInterval = 180
    /// Total daily active time required for a day to count toward streaks.
    public static let readingDayThresholdSeconds: Int = 60
    /// Forward progression steps larger than this are jumps, not reading.
    public static let maxAcceptedProgressionStep: Double = 0.05
    /// A single session can count at most one full book of forward progress.
    public static let maxProgressionReadPerSession: Double = 1.0
}

/// Daily reading goal stored with the global reading defaults. The goal only
/// drives progress display; it never rewrites past reading-day streaks.
public enum DailyReadingGoal: Int, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case off = 0
    case tenMinutes = 10
    case fifteenMinutes = 15
    case twentyMinutes = 20
    case thirtyMinutes = 30
    case fortyFiveMinutes = 45
    case sixtyMinutes = 60

    public var id: Int { rawValue }
    public var minutes: Int { rawValue }
    public var seconds: Int { rawValue * 60 }

    public var label: String {
        self == .off ? "Off" : "\(rawValue) min"
    }
}

/// One immutable foreground reading event for one book. Sessions are additive
/// facts keyed by `id`, so backup merges never overwrite earlier activity.
public struct ReadingSession: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var bookId: String
    public var startedAtMs: Int64
    public var endedAtMs: Int64
    public var activeSeconds: Int
    public var progressionRead: Double
    public var startProgression: Double
    public var endProgression: Double
    public var deviceId: String
    public var createdAtMs: Int64

    public init(
        id: String = UUID().uuidString,
        bookId: String,
        startedAtMs: Int64,
        endedAtMs: Int64,
        activeSeconds: Int,
        progressionRead: Double,
        startProgression: Double,
        endProgression: Double,
        deviceId: String,
        createdAtMs: Int64
    ) {
        self.id = id
        self.bookId = bookId
        self.startedAtMs = startedAtMs
        self.endedAtMs = endedAtMs
        self.activeSeconds = activeSeconds
        self.progressionRead = progressionRead
        self.startProgression = startProgression
        self.endProgression = endProgression
        self.deviceId = deviceId
        self.createdAtMs = createdAtMs
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case bookId = "book_id"
        case startedAtMs = "started_at_ms"
        case endedAtMs = "ended_at_ms"
        case activeSeconds = "active_seconds"
        case progressionRead = "progression_read"
        case startProgression = "start_progression"
        case endProgression = "end_progression"
        case deviceId = "device_id"
        case createdAtMs = "created_at_ms"
    }
}

/// Pure reading-session state machine. The reader feeds foreground activity
/// and scene changes in; the tracker caps idle gaps, bounds progression jumps
/// and emits immutable sessions on pause or finish. Every transition takes an
/// explicit date so the behaviour is testable without sleeping.
public struct ReadingActivityTracker: Sendable {
    public let deviceId: String

    public private(set) var bookID: String?
    public private(set) var isActive: Bool
    public private(set) var sessionStartedAt: Date?
    public private(set) var currentProgression: Double

    private var lastActivityAt: Date?
    private var accumulatedSeconds: TimeInterval
    private var startProgression: Double
    private var progressionRead: Double

    public init(deviceId: String) {
        self.deviceId = deviceId
        bookID = nil
        isActive = false
        sessionStartedAt = nil
        currentProgression = 0
        lastActivityAt = nil
        accumulatedSeconds = 0
        startProgression = 0
        progressionRead = 0
    }

    /// Starts tracking a foreground reading stretch. If another stretch is
    /// still active it is finalized first and returned so no time is lost.
    @discardableResult
    public mutating func start(bookID: String, progression: Double, at date: Date) -> ReadingSession? {
        let pending = finish(at: date)
        let clamped = Self.clampedProgression(progression)
        self.bookID = bookID
        isActive = true
        sessionStartedAt = date
        lastActivityAt = date
        accumulatedSeconds = 0
        startProgression = clamped
        currentProgression = clamped
        progressionRead = 0
        return pending
    }

    /// Resumes tracking at a known progression after a pause.
    @discardableResult
    public mutating func resume(bookID: String, progression: Double, at date: Date) -> ReadingSession? {
        start(bookID: bookID, progression: progression, at: date)
    }

    /// Records a location change or page turn. Small forward steps count as
    /// read progress; backwards moves and large jumps only reset the anchor.
    public mutating func activity(progression: Double, at date: Date) {
        guard isActive else { return }
        accumulateTime(to: date)
        let clamped = Self.clampedProgression(progression)
        let delta = clamped - currentProgression
        let acceptedUpperBound = ReadingActivityPolicy.maxAcceptedProgressionStep + 0.000_001
        if delta > 0, delta <= acceptedUpperBound {
            progressionRead = min(
                progressionRead + delta,
                ReadingActivityPolicy.maxProgressionReadPerSession
            )
        }
        currentProgression = clamped
    }

    /// Records interaction that keeps the reading stretch alive without a
    /// page turn, such as opening the HUD or selecting a footnote.
    public mutating func touch(at date: Date) {
        guard isActive else { return }
        accumulateTime(to: date)
    }

    /// Stops tracking and returns the completed session if it meets the
    /// minimum duration. Safe to call repeatedly; only the first call returns
    /// a session.
    @discardableResult
    public mutating func pause(at date: Date) -> ReadingSession? {
        guard isActive, let bookID, let sessionStartedAt else { return nil }
        accumulateTime(to: date)
        let activeSeconds = max(1, Int(accumulatedSeconds.rounded()))
        let session: ReadingSession?
        if activeSeconds >= ReadingActivityPolicy.minimumSessionSeconds {
            let endedAtMs = Self.epochMs(date)
            session = ReadingSession(
                bookId: bookID,
                startedAtMs: Self.epochMs(sessionStartedAt),
                endedAtMs: endedAtMs,
                activeSeconds: activeSeconds,
                progressionRead: progressionRead,
                startProgression: startProgression,
                endProgression: currentProgression,
                deviceId: deviceId,
                createdAtMs: endedAtMs
            )
        } else {
            session = nil
        }
        resetSession()
        return session
    }

    /// Ends the current stretch. Idempotent.
    @discardableResult
    public mutating func finish(at date: Date) -> ReadingSession? {
        pause(at: date)
    }

    private mutating func accumulateTime(to date: Date) {
        guard let lastActivityAt else { return }
        let elapsed = date.timeIntervalSince(lastActivityAt)
        guard elapsed > 0 else { return }
        accumulatedSeconds += min(elapsed, ReadingActivityPolicy.idleGapCapSeconds)
        self.lastActivityAt = date
    }

    private mutating func resetSession() {
        bookID = nil
        isActive = false
        sessionStartedAt = nil
        lastActivityAt = nil
        accumulatedSeconds = 0
        startProgression = 0
        currentProgression = 0
        progressionRead = 0
    }

    private static func clampedProgression(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    private static func epochMs(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
}

/// Compact, locale-independent duration labels used by Reading Stats and
/// Folio Details.
public enum ReadingDurationFormatter {
    public static func compact(_ seconds: Int) -> String {
        let clamped = max(seconds, 0)
        if clamped == 0 { return "0m" }
        if clamped < 60 { return "\(clamped)s" }
        let totalMinutes = clamped / 60
        if totalMinutes < 60 { return "\(totalMinutes)m" }
        if totalMinutes < 24 * 60 {
            let hours = totalMinutes / 60
            let minutes = totalMinutes % 60
            return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
        }
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        return hours == 0 ? "\(days)d" : "\(days)d \(hours)h"
    }

    public static func spoken(_ seconds: Int) -> String {
        let clamped = max(seconds, 0)
        if clamped < 60 {
            return "\(clamped) \(clamped == 1 ? "second" : "seconds")"
        }
        let totalMinutes = clamped / 60
        if totalMinutes < 60 {
            return "\(totalMinutes) \(totalMinutes == 1 ? "minute" : "minutes")"
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        var parts = ["\(hours) \(hours == 1 ? "hour" : "hours")"]
        if minutes > 0 {
            parts.append("\(minutes) \(minutes == 1 ? "minute" : "minutes")")
        }
        return parts.joined(separator: " ")
    }
}
