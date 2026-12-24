import Foundation
import AllInOneIMECore

enum HostEvent {
    case key(KeyEvent, time: TimeInterval)
    case modifiers(ModifierChange, code: UInt16)
}

struct HostAgenda {
    enum Item {
        case copy(HostEvent)
        case timer(TimerID)
        case lockOff
    }

    private var items: [(due: TimeInterval, order: Int, item: Item)] = []
    private var added = 0

    mutating func add(_ item: Item, at due: TimeInterval) {
        added += 1
        items.append((due, added, item))
    }

    mutating func next(until time: TimeInterval) -> (due: TimeInterval, item: Item)? {
        guard let index = items.indices.filter({ items[$0].due <= time })
            .min(by: { (items[$0].due, items[$0].order) < (items[$1].due, items[$1].order) }) else { return nil }
        let next = items.remove(at: index)
        return (next.due, next.item)
    }

    var lastCopy: TimeInterval? {
        items.filter { if case .copy = $0.item { true } else { false } }.map(\.due).max()
    }
}

struct CommitLedger {
    private(set) var expected: [Character: Int] = [:]
    private(set) var committed: Set<Character> = []
    private(set) var dropped = ""

    mutating func reset(to text: String) {
        expected = [:]
        committed = []
        dropped = ""
        for character in text { expected[character, default: 0] += 1 }
    }

    mutating func put(_ text: String) {
        for character in text {
            expected[character, default: 0] += 1
            committed.insert(character)
        }
    }

    mutating func drop(_ text: String) {
        dropped += text
        put(text)
    }

    mutating func take(_ text: String) {
        for character in text where expected[character, default: 0] > 0 { expected[character, default: 0] -= 1 }
    }

    func mismatches(in document: String) -> [(character: Character, has: Int, should: Int)] {
        var has: [Character: Int] = [:]
        for character in document { has[character, default: 0] += 1 }
        return committed.sorted().compactMap { character in
            let (found, wanted) = (has[character] ?? 0, expected[character] ?? 0)
            return found == wanted ? nil : (character, found, wanted)
        }
    }
}

struct HostFailure: Equatable, CustomStringConvertible {
    var line: Int
    var message: String

    var description: String { "line \(line): \(message)" }
}

final class HostSettings: @unchecked Sendable {
    var config: Config

    init(_ config: Config) { self.config = config }
}

final class HostClock: @unchecked Sendable {
    var now: TimeInterval = 100
    var clicked = false
}

struct HostTurnCalls: Sendable {
    var line: Int
    var what: String
    var calls: HostCallCount
    var spent: TimeInterval
}
