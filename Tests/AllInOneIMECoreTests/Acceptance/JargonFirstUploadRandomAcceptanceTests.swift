import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonFirstUploadRandomAcceptanceTests {
    enum Start: String, CaseIterable, Sendable { case everyMacSyncsWithoutAList, theMacOn078HasAListBeforeItsFirstSync }

    struct Macs: Sendable, CustomTestStringConvertible {
        let names: [String]
        var older: Set<String> = []
        var testDescription: String { names.map { older.contains($0) ? "\($0) on 0.7.8" : $0 }.joined(separator: ", ") }
    }

    @Test(arguments: [Macs(names: ["A", "B"]), Macs(names: ["A", "B", "C"])])
    func everyMacHoldsExactlyTheLinesThatWereAddedAndNeverRemovedOrChanged(_ macs: Macs) async throws {
        try await expectNoFault(on: macs, from: .everyMacSyncsWithoutAList, seeds: 1...40)
    }

    @Test(arguments: [Macs(names: ["A", "C"], older: ["C"]), Macs(names: ["A", "B", "C"], older: ["C"])], Start.allCases)
    func withAMacOn078NoLineThatStoodOnAnUpdatedMacIsLostUnlessItWasRemoved(_ macs: Macs, _ start: Start) async throws {
        try await expectNoFault(on: macs, from: start, seeds: macs.names.count == 2 ? 1...20 : 1...60)
    }

    private func expectNoFault(on macs: Macs, from start: Start, seeds: ClosedRange<Int>) async throws {
        let failed = try await withThrowingTaskGroup(of: Int?.self) { tasks in
            for seed in seeds {
                tasks.addTask { try Self.fault(after: RandomSteps(seed: seed, on: macs, from: start).all, on: macs).map { _ in seed } }
            }
            return try await tasks.reduce(into: [Int]()) { failed, seed in if let seed { failed.append(seed) } }.sorted()
        }
        let shortest = try failed.prefix(3).map { (seed: $0, steps: try Self.shortened(RandomSteps(seed: $0, on: macs, from: start).all, on: macs)) }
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
        enum Kind { case add, change, remove, removeNewest, sync, goOffline, comeBack }

        let kind: Kind, name: String
        var number = 0
    }

    struct RandomSteps {
        private(set) var all: [Step] = []
        private var random: HistoryRandom

        init(seed: Int, on macs: Macs, from start: Start) {
            random = HistoryRandom(state: UInt64(seed))
            let names = macs.names, older = names.filter { macs.older.contains($0) }
            switch start {
            case .everyMacSyncsWithoutAList:
                sync(names)
                let first = random.pick(names)
                add(1 + random.below(3), on: first)
                if random.below(4) < 3 { sync([first] + names.filter { $0 != first }) }
            case .theMacOn078HasAListBeforeItsFirstSync:
                for name in older {
                    add(1 + random.below(2), on: name)
                    sync([name])
                }
                for name in names where !older.contains(name) {
                    if random.below(2) == 0 { add(1, on: name) }
                    sync([name])
                }
            }
            if !older.isEmpty, random.below(4) > 0 {
                editAndSync(random.below(2), on: names)
                comeIntoConflict(oneOf: names)
                editAndSync(random.below(3), on: names)
            } else {
                editAndSync(10, on: names)
            }
        }

        private mutating func sync(_ names: [String]) { all += names.map { Step(kind: .sync, name: $0) } }

        private mutating func add(_ count: Int, on name: String) {
            for _ in 0..<count { all.append(Step(kind: .add, name: name, number: random.below(100))) }
        }

        private mutating func edit(_ name: String) {
            let kind = random.pick([Step.Kind.add, .change, .remove])
            all.append(Step(kind: kind, name: name, number: random.below(100)))
        }

        private mutating func editAndSync(_ count: Int, on names: [String]) {
            let end = all.count + count
            while all.count < end {
                let name = random.pick(names), number = random.below(100)
                all.append(Step(kind: random.pick([Step.Kind.add, .change, .remove, .sync]), name: name, number: number))
                if random.below(4) > 0 { sync([name]) }
            }
        }

        private mutating func comeIntoConflict(oneOf names: [String]) {
            let away = random.pick(names), others = names.filter { $0 != away }
            all.append(Step(kind: .goOffline, name: away))
            if random.below(4) > 0 {
                edit(away)
                sync([away])
            }
            let first = random.pick(others)
            edit(first)
            sync([first] + others.filter { $0 != first })
            if random.below(4) > 0 { all.append(Step(kind: .removeNewest, name: random.pick(others))) }
            all.append(Step(kind: .comeBack, name: away, number: random.below(2)))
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
        private let cloud: URL
        private let macs: [JargonPlayer]
        private var away: JargonPlayer?
        private var minute = 0.0
        private var added: [String] = [], removed: Set<String> = [], stood: Set<String> = []
        private var words: [String] = []

        init(on group: Macs) throws {
            let world = world
            memory = try MemoryFolder(linkedAt: world.root)
            cloud = world.drive("cloud")
            macs = group.names.map { JargonPlayer($0, older: group.older.contains($0), clock: 0, in: world) }
            for mac in macs {
                mac.use(drive: cloud)
                if !mac.isOlder { try ICloudSync.State(macID: "Mac \(mac.name)").write(to: mac.probe.engine.stateURL) }
            }
        }

        private subscript(_ name: String) -> JargonPlayer { macs.first { $0.name == name }! }
        private var hasOlder: Bool { macs.contains(where: \.isOlder) }
        private var wanted: Set<String> { (hasOlder ? stood : Set(added)).subtracting(removed) }

        mutating func play(_ step: Step) throws {
            let mac = self[step.name], held = mac.text.items
            let picked = held.isEmpty ? nil : held[step.number % held.count]
            switch (step.kind, step.kind == .removeNewest ? added.last { held.contains($0) } : picked) {
            case (.sync, _):
                try sync(mac)
                words.append("\(mac.name) syncs")
            case (.goOffline, _):
                goOffline(mac)
            case (.comeBack, _):
                comeBack(iCloudKeepsItsFiles: step.number == 0)
            case (.add, _):
                let new = newLine()
                edit(mac, "adds \(new)") { $0.insert(new, at: step.number % ($0.lines.count + 1)) }
            case let (.change, old?):
                let new = newLine()
                removed.insert(old)
                edit(mac, "changes \(old) to \(new)") { $0.change(old, to: new) }
            case let (.remove, old?), let (.removeNewest, old?):
                removed.insert(old)
                edit(mac, "removes \(old)") { $0.remove(old) }
            case (.change, nil), (.remove, nil), (.removeNewest, nil):
                break
            }
        }

        mutating func faultWhenAllHaveSynced() throws -> String? {
            comeBack(iCloudKeepsItsFiles: false)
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
            added.append(line)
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

        private mutating func goOffline(_ mac: JargonPlayer) {
            probeCopyDrive(cloud, mac.side.drive)
            mac.use(drive: mac.side.drive)
            away = mac
            words.append("\(mac.name) goes offline")
        }

        private mutating func comeBack(iCloudKeepsItsFiles: Bool) {
            guard let mac = away else { return }
            if iCloudKeepsItsFiles { probeCopyDrive(mac.side.drive, cloud) }
            mac.use(drive: cloud)
            away = nil
            words.append("\(mac.name) comes back\(iCloudKeepsItsFiles ? " and iCloud keeps its files" : "")")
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
