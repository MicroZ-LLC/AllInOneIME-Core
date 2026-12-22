import Crypto
import Foundation

public enum UpdateShare {
    public static func includes(_ share: Int?, version: String, number: String) -> Bool {
        guard let share, share != 100 else { return true }
        guard (1..<100).contains(share) else { return false }
        let hash = SHA256.hash(data: Data("\(number) \(version)".utf8)).prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return hash % 100 < UInt64(share)
    }
}

public struct UpdateQuiet: Equatable, Sendable {
    public static let interval: TimeInterval = 600

    public var lastKey: TimeInterval
    public var composing = false
    public var draft = false
    public var panelOpen = false
    public var answering = false
    public var agentRunning = false
    public var recording = false
    public var settingsOpen = false
    public var transferring = false

    public init(lastKey: TimeInterval) {
        self.lastKey = lastKey
    }

    public func isQuiet(now: TimeInterval) -> Bool {
        let busy = [composing, draft, panelOpen, answering, agentRunning, recording, settingsOpen, transferring]
        return now - lastKey >= Self.interval && !busy.contains(true)
    }
}

public struct UpdateAttempts: Codable, Equatable, Sendable {
    public static let limit = 3
    public static let interval: TimeInterval = 24 * 3600

    public var version: String
    public var failures: Int
    public var last: Date

    public init(version: String, failures: Int, last: Date) {
        self.version = version
        self.failures = failures
        self.last = last
    }

    public static func allows(_ version: String, after attempts: UpdateAttempts?, now: Date) -> Bool {
        guard let attempts, attempts.version == version else { return true }
        let since = now.timeIntervalSince(attempts.last)
        return attempts.failures < limit && (since < 0 || since >= interval)
    }

    public static func isExhausted(_ version: String, after attempts: UpdateAttempts?) -> Bool {
        guard let attempts, attempts.version == version else { return false }
        return attempts.failures >= limit
    }

    public static func adding(_ version: String, to attempts: UpdateAttempts?, counts: Bool, now: Date) -> UpdateAttempts {
        let failures = attempts.flatMap { $0.version == version ? $0.failures : nil } ?? 0
        return UpdateAttempts(version: version, failures: failures + (counts ? 1 : 0), last: now)
    }
}

public struct UpdateReminder: Codable, Equatable, Sendable {
    public static let firstInterval: TimeInterval = 3 * 24 * 3600
    public static let laterInterval: TimeInterval = 7 * 24 * 3600

    public var version: String
    public var times: Int
    public var last: Date

    public init(version: String, times: Int, last: Date) {
        self.version = version
        self.times = times
        self.last = last
    }

    public static func isDue(_ version: String, after reminder: UpdateReminder?, now: Date) -> Bool {
        guard let reminder, reminder.version == version else { return true }
        let since = now.timeIntervalSince(reminder.last)
        return since < 0 || since >= (reminder.times <= 1 ? firstInterval : laterInterval)
    }

    public static func adding(_ version: String, to reminder: UpdateReminder?, now: Date) -> UpdateReminder {
        let times = reminder.flatMap { $0.version == version ? $0.times : nil } ?? 0
        return UpdateReminder(version: version, times: times + 1, last: now)
    }
}

public struct AutomaticUpdate: Equatable, Sendable {
    public static let firstInstallDelay: TimeInterval = 24 * 3600

    public var version: String
    public var share: Int?
    public var number: String
    public var enabled: Bool
    public var inPlace: Bool
    public var told: Date?
    public var attempts: UpdateAttempts?

    public init(version: String, share: Int?, number: String, enabled: Bool, inPlace: Bool, told: Date?, attempts: UpdateAttempts?) {
        self.version = version
        self.share = share
        self.number = number
        self.enabled = enabled
        self.inPlace = inPlace
        self.told = told
        self.attempts = attempts
    }

    public func mayInstall(now: Date) -> Bool {
        guard enabled, inPlace, included, let told, now.timeIntervalSince(told) >= Self.firstInstallDelay else { return false }
        return UpdateAttempts.allows(version, after: attempts, now: now)
    }

    public var reminds: Bool { included && (!enabled || UpdateAttempts.isExhausted(version, after: attempts)) }

    private var included: Bool { UpdateShare.includes(share, version: version, number: number) }
}

public struct UpdateActivity: Equatable, Sendable {
    public private(set) var last: TimeInterval
    private var asleep: TimeInterval

    public init(uptime: TimeInterval, asleep: TimeInterval) {
        last = uptime
        self.asleep = asleep
    }

    public mutating func used(at uptime: TimeInterval) {
        last = max(last, uptime)
    }

    public mutating func look(uptime: TimeInterval, asleep: TimeInterval) {
        if asleep - self.asleep > 1 { last = uptime }
        self.asleep = asleep
    }
}
