import Foundation

public struct VoiceMode: Sendable {
    public enum Phase: Equatable, Sendable {
        case ready, listening, finishing, placed, unsure, kept
        case failed(String)
    }

    public enum Action: Equatable, Sendable {
        case start(id: Int)
        case stop(id: Int)
        case cancel(id: Int)
        case put(String)
        case copy(String)
    }

    public static let silenceLimit: TimeInterval = 30
    public static let finishLimit: TimeInterval = 25
    public static let placedShows: TimeInterval = 6

    public private(set) var phase = Phase.ready
    public private(set) var heard = ""
    public private(set) var saved = ""
    private var last = ""
    public private(set) var id = 0
    private var target: String?
    private var changedAt: TimeInterval = 0
    private var startedAt: TimeInterval = 0

    public init() {}

    public var isRecording: Bool { phase == .listening || phase == .finishing }
    public var text: String { SpeechText.joined(saved, heard) }
    public var copyable: String { isRecording ? "" : saved.isEmpty ? last : saved }

    public mutating func press(field: String?, now: TimeInterval) -> [Action] {
        switch phase {
        case .finishing: return []
        case .listening: return stop(into: field, now: now)
        case .placed, .unsure: saved = ""
        case .ready, .kept, .failed: break
        }
        id += 1
        last = ""
        (phase, heard, target) = (.listening, "", nil)
        (startedAt, changedAt) = (now, now)
        return [.start(id: id)]
    }

    private mutating func stop(into field: String?, now: TimeInterval) -> [Action] {
        (phase, target, changedAt) = (.finishing, field, now)
        return [.stop(id: id)]
    }

    public mutating func hears(_ text: String, id: Int, now: TimeInterval) {
        guard isRecording, id == self.id, text != heard else { return }
        heard = text
        if phase == .listening { changedAt = now }
    }

    public mutating func finished(_ text: String, id: Int, field: String?, now: TimeInterval, nothingHeard: String) -> [Action] {
        guard isRecording, id == self.id else { return [] }
        heard = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let stoppedIn = target
        (saved, heard, target) = (self.text, "", nil)
        guard !saved.isEmpty else {
            show(.failed(nothingHeard), now: now)
            return []
        }
        show(.kept, now: now)
        return stoppedIn != nil && stoppedIn == field ? [.put(saved)] : []
    }

    public mutating func failed(_ message: String, id: Int, now: TimeInterval) {
        guard isRecording, id == self.id else { return }
        (saved, heard, target) = (text, "", nil)
        show(.failed(message), now: now)
    }

    public mutating func placed(now: TimeInterval) {
        if phase == .kept || phase == .unsure { show(.placed, now: now) }
    }

    public mutating func notSeen(now: TimeInterval) {
        if phase == .kept { show(.unsure, now: now) }
    }

    public mutating func putKept() -> [Action] {
        if phase == .unsure { phase = .kept }
        return phase == .kept ? [.put(saved)] : []
    }

    public mutating func copy() -> [Action] {
        guard !copyable.isEmpty else { return [] }
        (phase, last, saved) = (.ready, copyable, "")
        return [.copy(last)]
    }

    public mutating func discard() -> [Action] {
        last = ""
        defer { (phase, heard, saved, target) = (saved.isEmpty || !isRecording ? .ready : .kept, "", isRecording ? saved : "", nil) }
        return isRecording ? [.cancel(id: id)] : []
    }

    public mutating func away(now: TimeInterval) -> [Action] { phase == .listening ? stop(into: nil, now: now) : [] }

    public mutating func tick(now: TimeInterval, limit: TimeInterval, nothingHeard: String) -> [Action] {
        switch phase {
        case .listening where now - changedAt >= Self.silenceLimit || now - startedAt >= limit:
            return stop(into: nil, now: now)
        case .finishing where now - changedAt >= Self.finishLimit:
            let ended = id
            return [.cancel(id: ended)] + finished(heard, id: ended, field: nil, now: now, nothingHeard: nothingHeard)
        case .placed where now - changedAt >= Self.placedShows:
            (phase, last, saved) = (.ready, saved, "")
        case .failed where now - changedAt >= Self.placedShows:
            phase = saved.isEmpty ? .ready : .kept
        default: break
        }
        return []
    }

    private mutating func show(_ phase: Phase, now: TimeInterval) { (self.phase, changedAt) = (phase, now) }
}
