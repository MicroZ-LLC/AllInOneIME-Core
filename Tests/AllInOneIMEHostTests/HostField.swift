import Foundation
import AllInOneIMECore
import AllInOneIMETestSupport

final class HostField {
    let host: FakeHost
    let profile: HostProfile
    private(set) var calls = HostCallCount()
    private var turn: (selected: Range<Int>, marked: Range<Int>?)?
    var answers = HostAnswers()
    private(set) var spent: TimeInterval = 0

    init(host: FakeHost, profile: HostProfile) {
        (self.host, self.profile) = (host, profile)
    }

    var shown: NSString {
        let document = host.document as NSString
        guard !host.marked.isEmpty else { return document }
        return document.replacingCharacters(in: NSRange(location: host.caret, length: 0), with: host.marked) as NSString
    }

    var markedNow: Range<Int>? {
        host.marked.isEmpty ? nil : host.caret..<host.caret + (host.marked as NSString).length
    }

    var selectedNow: Range<Int> {
        if let marked = markedNow { return marked.upperBound..<marked.upperBound }
        return host.selection ?? host.caret..<host.caret
    }

    func beginTurn() {
        turn = profile.staleRanges ? (selectedNow, markedNow) : nil
    }

    func endTurn() { turn = nil }

    func length() -> Int {
        count(.length)
        let told = profile.tellsLength ? shown.length : 0
        return answers.garbled(told) { [shown.length + 50, Int(Int32.max), -1, 0] }
    }

    func selectedRange() -> Range<Int>? {
        count(.selectedRange)
        let told = profile.tellsRanges ? turn?.selected ?? selectedNow : nil
        let end = shown.length
        return answers.garbled(told) { [nil, end + 10..<end + 12, 0..<end + 100, Int(Int32.max)..<Int(Int32.max)] }
    }

    func markedRange() -> Range<Int>? {
        count(.markedRange)
        let told = profile.tellsRanges ? turn.map(\.marked) ?? markedNow : nil
        return answers.garbled(told) { [0..<5, shown.length..<shown.length + 3, nil] }
    }

    func substring(_ range: Range<Int>) -> String? {
        count(.substring)
        return answers.garbled(text(in: range)) { [nil, "", "garbage 😀", String(repeating: "x", count: range.count + 7)] }
    }

    func text(in range: Range<Int>) -> String? {
        let text = shown
        if profile.substringClips {
            let caret = (turn?.selected ?? selectedNow).lowerBound, reach = profile.substringReach ?? text.length
            let part = range.clamped(to: max(caret - reach, 0)..<max(min(caret + reach, text.length), 0))
            return part.isEmpty ? nil : text.substring(with: NSRange(location: part.lowerBound, length: part.count))
        }
        guard range.lowerBound >= 0, range.upperBound <= text.length else { return nil }
        if let reach = profile.substringReach {
            let caret = (turn?.selected ?? selectedNow).lowerBound
            guard range.lowerBound >= caret - reach, range.upperBound <= caret + reach, reach > 0 else { return nil }
        }
        return text.substring(with: NSRange(location: range.lowerBound, length: range.count))
    }

    func takeCalls() -> HostCallCount {
        defer { (calls, spent) = (HostCallCount(), 0) }
        return calls
    }

    private func count(_ call: HostCall) {
        calls.add(call)
        spent += answers.latency[call] ?? 0
    }
}

struct HostCallCount: Equatable, Sendable, CustomStringConvertible {
    private var counts: [HostCall: Int] = [:]

    mutating func add(_ call: HostCall) { counts[call, default: 0] += 1 }

    subscript(call: HostCall) -> Int {
        call == .total ? counts.values.reduce(0, +) : counts[call] ?? 0
    }

    var description: String {
        HostCall.allCases.filter { $0 != .total && self[$0] > 0 }.map { "\($0.rawValue) \(self[$0])" }.joined(separator: ", ")
    }
}

struct HostAnswers {
    var latency: [HostCall: TimeInterval] = [:]
    var garbageEvery = 0
    var random = HostStress.SplitMix(seed: 1)

    mutating func garbled<T>(_ told: T, _ garbage: () -> [T]) -> T {
        guard garbageEvery > 0, random.next(below: garbageEvery) == 0 else { return told }
        return random.pick(garbage())
    }
}
