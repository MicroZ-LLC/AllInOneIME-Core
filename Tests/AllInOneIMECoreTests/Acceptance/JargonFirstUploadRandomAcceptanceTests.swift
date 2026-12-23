import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonFirstUploadRandomAcceptanceTests {
    struct Macs: Sendable, CustomTestStringConvertible {
        let names: [String]
        var older: Set<String> = []
        var testDescription: String { names.map { older.contains($0) ? "\($0) on 0.7.8" : $0 }.joined(separator: ", ") }
    }

    @Test(arguments: [Macs(names: ["A", "B"]), Macs(names: ["A", "B", "C"])])
    func everyMacHoldsExactlyTheLinesThatWereAddedAndNeverRemovedOrChanged(_ macs: Macs) async throws {
        try await expectNoFault(on: macs, seeds: 1...80)
    }

    @Test(arguments: [Macs(names: ["A", "C"], older: ["C"]), Macs(names: ["A", "B", "C"], older: ["C"])])
    func withAMacOn078NoLineThatStoodOnAnUpdatedMacIsLostUnlessItWasRemoved(_ macs: Macs) async throws {
        try await expectNoFault(on: macs, seeds: 1...40)
    }

    private func expectNoFault(on macs: Macs, seeds: ClosedRange<Int>) async throws {
        let failed = try await withThrowingTaskGroup(of: Int?.self) { tasks in
            for seed in seeds {
                tasks.addTask { try Self.fault(after: Step.random(seed, on: macs.names), on: macs).map { _ in seed } }
            }
            return try await tasks.reduce(into: [Int]()) { failed, seed in if let seed { failed.append(seed) } }.sorted()
        }
        let shortest = try failed.prefix(3).map { (seed: $0, steps: try Self.shortened(Step.random($0, on: macs.names), on: macs)) }
            .min { $0.steps.count < $1.steps.count }
        let story = try shortest.flatMap { try Self.fault(after: $0.steps, on: macs) } ?? ""
        #expect(failed.isEmpty, "\(failed.count) of \(seeds.count) histories fail, seeds \(failed). The shortest, from seed \(shortest?.seed ?? 0): \(story)")
    }

    private static func fault(after steps: [Step], on macs: Macs) throws -> String? {
        var history = try History(on: macs)
        for step in steps { try history.play(step) }
        return try history.faultWhenAllHaveSynced()
    }

    private static func shortened(_ steps: [Step], on macs: Macs) throws -> [Step] {
        var steps = steps, count = Int.max
        while steps.count < count {
            count = steps.count
            for index in steps.indices.reversed() {
                var fewer = steps
                fewer.remove(at: index)
                if try fault(after: fewer, on: macs) != nil { steps = fewer }
            }
        }
        return steps
    }
}

private extension JargonFirstUploadRandomAcceptanceTests {
    struct Step {
        enum Kind: CaseIterable { case add, change, remove, sync }

        let kind: Kind, name: String, number: Int

        static func random(_ seed: Int, on names: [String]) -> [Step] {
            var random = HistoryRandom(state: UInt64(seed))
            let first = random.pick(names)
            var steps = (0...random.below(3)).map { _ in Step(kind: .add, name: first, number: random.below(100)) }
            if random.below(4) < 3 { steps += ([first] + names.filter { $0 != first }).map { Step(kind: .sync, name: $0, number: 0) } }
            let end = steps.count + 10
            while steps.count < end {
                let name = random.pick(names), number = random.below(100)
                steps.append(Step(kind: random.pick(Kind.allCases), name: name, number: number))
                if random.below(4) > 0 { steps.append(Step(kind: .sync, name: name, number: 0)) }
            }
            return steps
        }
    }

    final class MemoryFolder {
        private let folder: URL

        init?(linkedAt link: URL) throws {
            let memory = URL(fileURLWithPath: "/dev/shm"), files = FileManager.default
            guard files.isWritableFile(atPath: memory.path) else { return nil }
            folder = memory.appendingPathComponent(link.lastPathComponent)
            try files.createDirectory(at: folder, withIntermediateDirectories: false)
            try files.createSymbolicLink(at: link, withDestinationURL: folder)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    struct History {
        private let world = ProbeWorld()
        private let memory: MemoryFolder?
        private let macs: [JargonPlayer]
        private var minute = 0.0
        private var added: Set<String> = [], removed: Set<String> = [], stood: Set<String> = []
        private var words = ["every Mac syncs without a list"]

        init(on group: Macs) throws {
            let world = world
            memory = try MemoryFolder(linkedAt: world.root)
            macs = group.names.map { JargonPlayer($0, older: group.older.contains($0), clock: 0, in: world) }
            for mac in macs {
                mac.use(drive: world.drive("cloud"))
                if !mac.isOlder { try ICloudSync.State(macID: "Mac \(mac.name)").write(to: mac.probe.engine.stateURL) }
                try sync(mac)
            }
        }

        private subscript(_ name: String) -> JargonPlayer { macs.first { $0.name == name }! }
        private var hasOlder: Bool { macs.contains(where: \.isOlder) }
        private var wanted: Set<String> { (hasOlder ? stood : added).subtracting(removed) }

        mutating func play(_ step: Step) throws {
            let mac = self[step.name], held = mac.text.items
            let old = held.isEmpty ? nil : held[step.number % held.count]
            switch (step.kind, old) {
            case (.sync, _):
                try sync(mac)
                words.append("\(mac.name) syncs")
            case (.add, _):
                let new = newLine()
                edit(mac, "adds \(new)") { $0.insert(new, at: step.number % ($0.lines.count + 1)) }
            case let (.change, old?):
                let new = newLine()
                removed.insert(old)
                edit(mac, "changes \(old) to \(new)") { $0.change(old, to: new) }
            case let (.remove, old?):
                removed.insert(old)
                edit(mac, "removes \(old)") { $0.remove(old) }
            case (.change, nil), (.remove, nil):
                break
            }
        }

        mutating func faultWhenAllHaveSynced() throws -> String? {
            var syncs = 0, quiet = 0
            while quiet < macs.count {
                if syncs == 8 * macs.count { return told("after 8 rounds the Macs still upload") }
                quiet = try sync(macs[syncs % macs.count]) ? 0 : quiet + 1
                syncs += 1
            }
            let isRight = macs.allSatisfy { mac in
                let held = mac.text.items
                return hasOlder ? mac.isOlder || wanted.isSubset(of: held) : held.sorted() == wanted.sorted()
            }
            return isRight && macs.allSatisfy { $0.bytes == macs[0].bytes } ? nil : told("all sync")
        }

        private mutating func nextMinute() -> Double {
            minute += 1
            return minute
        }

        private mutating func newLine() -> String {
            let line = "line \(added.count + 1)"
            added.insert(line)
            return line
        }

        private mutating func edit(_ mac: JargonPlayer, _ what: String, _ change: (inout JargonText) -> Void) {
            var text = mac.text
            change(&text)
            mac.save(text, at: nextMinute())
            noteLines(on: mac)
            words.append("\(mac.name) \(what)")
        }

        @discardableResult
        private mutating func sync(_ mac: JargonPlayer) throws -> Bool {
            let before = mac.bytes, hasMoved = try mac.run(at: nextMinute())
            if mac.bytes != before { probeTouch(mac.file, mac.date(minute)) }
            noteLines(on: mac)
            return hasMoved
        }

        private mutating func noteLines(on mac: JargonPlayer) {
            if !mac.isOlder { stood.formUnion(mac.text.items) }
        }

        private func told(_ end: String) -> String {
            let held = macs.map { "\($0.name) holds \($0.text.items)" }.joined(separator: ", ")
            return "\(words.joined(separator: ", ")), \(end): \(held), wanted \(wanted.sorted())"
        }
    }
}
