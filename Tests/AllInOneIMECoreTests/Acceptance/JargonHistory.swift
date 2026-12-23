import Foundation
import Testing
@testable import AllInOneIMECore

struct JargonHistoryPlan: Sendable, CustomTestStringConvertible {
    let newer: Int, older: Int, switches: Bool
    var testDescription: String { "\(newer) Macs, \(older) on 0.7.8\(switches ? ", those of this version switched off and on" : "")" }
}

struct JargonHistoryResult {
    var lost: [String] = [], twice: [String] = [], back: [String] = []
    var differ = false, restless = false
    var rounds = 0, longest = 0
    var story = ""
    var failed: Bool { !lost.isEmpty || !twice.isEmpty || !back.isEmpty || differ || restless }
}

struct JargonHistory {
    let seed: Int
    let plan: JargonHistoryPlan
    let world = ProbeWorld()
    let cloud = JargonCloud()
    let macs: [JargonPlayer]
    var random: HistoryRandom
    var owed: Set<String> = ["start 1", "start 2", "start 3"]
    var removed: Set<String> = []
    var mayComeBack: Set<String> = []
    var twins: Set<String> = []
    var minute = 0.0
    var count = 0
    var events = 0
    var log: [String] = []

    init(seed: Int, plan: JargonHistoryPlan) throws {
        self.seed = seed
        self.plan = plan
        var random = HistoryRandom(state: UInt64(seed) &* 6151 &+ UInt64(plan.newer * 100 + plan.older * 10 + (plan.switches ? 1 : 0)))
        let total = plan.newer + plan.older, late = random.below(total), wrong = Double(random.below(19) - 9)
        let world = world
        macs = (0..<total).map {
            JargonPlayer(String(UnicodeScalar(UInt8(65 + $0))), older: $0 >= plan.newer, clock: $0 == late ? wrong : 0, in: world)
        }
        self.random = random
        log.append("clock of \(macs[late].name) \(Int(wrong)) min")
        macs[0].save(JargonText(Data("start 1\nstart 2\nstart 3\n".utf8)), at: 0)
        for _ in 0..<2 { for index in macs.indices { try sync(index) } }
        minute = 20
    }

    var isReady: Bool { macs.allSatisfy { $0.bytes == Data("start 1\nstart 2\nstart 3\n".utf8) } }

    mutating func next() -> Double {
        minute += 1
        return minute
    }

    mutating func note(_ what: String) { log.append("@\(Int(minute)) \(what)") }

    mutating func afterRun(_ index: Int) {
        let mac = macs[index]
        if !mac.isOlder { owed.formUnion(mac.text.items) }
        if plan.switches { mayComeBack.formUnion(removed) }
    }

    @discardableResult
    mutating func sync(_ index: Int, before: [JargonCloudFile] = JargonCloudFile.allCases, after: [JargonCloudFile] = JargonCloudFile.allCases,
                       during: [JargonCloudFile] = []) throws -> Bool {
        let mac = macs[index], cloud = cloud
        var moved = false
        for file in before where cloud.exchange(file, with: mac.side) { moved = true }
        if try mac.run(at: next(), during: during.isEmpty ? nil : { for file in during { cloud.exchange(file, with: mac.side) } }) { moved = true }
        for file in after where cloud.exchange(file, with: mac.side) { moved = true }
        if !during.isEmpty { noteUnfinished(index) } else if before.count == 2, mac.hasSynced { mac.isUnfinished = false }
        afterRun(index)
        return moved
    }

    mutating func noteUnfinished(_ index: Int) {
        macs[index].isUnfinished = true
        mayComeBack.formUnion(removed.intersection(macs[index].text.items))
    }

    mutating func newLine() -> String {
        count += 1
        return random.pick(["term ", "词 ", "語 ", "🙂 "]) + "\(count)"
    }

    mutating func add(_ line: String, on index: Int) {
        var text = macs[index].text
        text.insert(line, at: random.below(text.lines.count + 1))
        save(text, on: index, "+\(line)")
    }

    mutating func save(_ text: JargonText, on index: Int, _ what: String) {
        macs[index].save(text, at: next())
        if !macs[index].isOlder { owed.formUnion(text.items) }
        note(macs[index].name + what)
    }

    mutating func noteRemoved(_ line: String, on index: Int) {
        removed.insert(line)
        if macs.contains(where: \.isUnfinished) || twins.contains(line) || plan.switches || plan.older > 0 { mayComeBack.insert(line) }
    }

    mutating func removeOrChange(_ index: Int, change: Bool) {
        var text = macs[index].text
        guard text.items.count > 1 else { return add(newLine(), on: index) }
        let line = random.pick(text.items)
        noteRemoved(line, on: index)
        if change {
            let new = newLine()
            text.change(line, to: new)
            save(text, on: index, "~\(line)>\(new)")
        } else {
            text.remove(line)
            save(text, on: index, "-\(line)")
        }
    }

    mutating func sameChangeOnTwoMacs() {
        let pair = Array(random.shuffled(Array(macs.indices)).prefix(2))
        let shared = macs[pair[0]].text.items.filter(Set(macs[pair[1]].text.items).contains)
        if random.below(2) == 0, shared.count > 1 {
            let line = random.pick(shared)
            for index in pair {
                noteRemoved(line, on: index)
                var text = macs[index].text
                text.remove(line)
                save(text, on: index, "-\(line) (both)")
            }
        } else {
            let line = newLine()
            twins.insert(line)
            for index in pair { add(line, on: index) }
        }
    }

    mutating func changeLineEnds(_ index: Int, last: Bool) {
        var text = macs[index].text
        if last { text.removeLastLineEnd() } else { text.switchLineEnds() }
        save(text, on: index, last ? " no last line end" : " other line ends")
    }

    mutating func switchOffOrOn(_ index: Int) throws {
        let mac = macs[index], on = mac.isOff
        mac.turn(on: on, byCategory: random.below(2) == 0, at: next())
        note(mac.name + (on ? " on" : " off"))
        if !on { try sync(index) }
    }

    mutating func step() throws {
        events += 1
        let index = random.below(macs.count), name = macs[index].name
        switch random.below(plan.switches ? 26 : 23) {
        case 0...4: add(newLine(), on: index)
        case 5...6: removeOrChange(index, change: false)
        case 7...8: removeOrChange(index, change: true)
        case 9: changeLineEnds(index, last: random.below(2) == 0)
        case 10...11: sameChangeOnTwoMacs()
        case 12...16:
            try sync(index)
            note(name + " syncs")
        case 17...19:
            let choices: [[JargonCloudFile]] = [[], [.settings], [.list], [.settings, .list]]
            let before = random.pick(choices), after = random.pick(choices)
            try sync(index, before: before, after: after)
            note("\(name) syncs, down \(before.map(\.rawValue)), up \(after.map(\.rawValue))")
        case 20...21 where !macs[index].isOlder:
            let crash = random.pick(JargonCrash.allCases), arrives = random.below(3) > 0
            if arrives { for file in JargonCloudFile.allCases { cloud.exchange(file, with: macs[index].side) } }
            macs[index].runStopped(crash, at: next())
            noteUnfinished(index)
            afterRun(index)
            note("\(name) stopped \(crash.rawValue)")
        case 22 where !macs[index].isOlder:
            let during = random.pick([[JargonCloudFile.settings], [.list], [.settings, .list]])
            try sync(index, before: [], during: during)
            note("\(name) syncs while \(during.map(\.rawValue)) arrives")
        case 23...25 where !macs[index].isOlder: try switchOffOrOn(index)
        default: try sync(index)
        }
    }

    mutating func settle() throws -> Int {
        note("settling")
        for index in macs.indices where macs[index].isOff { try switchOffOrOn(index) }
        for round in 1...(macs.count + 4) {
            var quiet = true
            for index in random.shuffled(Array(macs.indices)) where try sync(index) {
                quiet = false
                note("\(macs[index].name) settles")
            }
            if quiet { return round }
        }
        return .max
    }

    mutating func play(_ steps: Int) throws -> JargonHistoryResult {
        for _ in 0..<steps { try step() }
        var result = JargonHistoryResult()
        try check(&result, "after the history")
        guard !result.failed else { return result }
        for index in macs.indices where !macs[index].isOlder {
            let text = macs[index].text
            if let line = text.items.first, text.items.count > 1 {
                removed.insert(line)
                mayComeBack.remove(line)
                twins.remove(line)
                var shorter = text
                shorter.remove(line)
                save(shorter, on: index, "-\(line) (last)")
            }
            add(newLine(), on: index)
            if plan.switches || plan.older > 0 { _ = try settle() }
        }
        try check(&result, "after a last change on each Mac")
        return result
    }

    private mutating func check(_ result: inout JargonHistoryResult, _ when: String) throws {
        let rounds = try settle()
        result.restless = rounds == .max
        result.rounds = max(result.rounds, rounds)
        for index in macs.indices where try sync(index) { result.restless = true }
        let files = macs.map(\.bytes), items = macs.map(\.text.items)
        result.differ = files.contains { $0 != files[0] }
        result.lost = owed.subtracting(removed).filter { line in items.contains { !$0.contains(line) } }.sorted()
        result.twice = Set(items[0]).filter { line in items[0].filter { $0 == line }.count > 1 }.sorted()
        result.back = removed.subtracting(mayComeBack).filter { line in items.contains { $0.contains(line) } }.sorted()
        result.longest = events
        let held = zip(macs, files).map { "\($0.name)=\(String(decoding: $1, as: UTF8.self).debugDescription)" }.joined(separator: "\n")
        result.story = "seed \(seed), \(plan.testDescription), \(when): lost \(result.lost), twice \(result.twice), back \(result.back), "
            + "differ \(result.differ), restless \(result.restless)\n\(held)\n\(cloudStory)\n\(log.joined(separator: " | "))"
    }

    private var cloudStory: String {
        func shown(_ entry: ICloudSync.Entry?) -> String {
            guard let entry else { return "none" }
            let holders = macs.filter { ICloudSync.fileValue($0.bytes) == entry.value }.map(\.name)
            let id = macs.first { $0.id == entry.stamp.by }?.name ?? entry.stamp.by
            return "\(id) \(Int(entry.stamp.modified.timeIntervalSince(pt(0)) / 60)) (held by \(holders))"
        }
        return macs.map { mac in
            let settings = (try? Data(contentsOf: mac.side.url(.settings))).flatMap { try? ICloudSync.RemoteSettings.parse($0) }
            let list = (try? Data(contentsOf: mac.side.url(.list))) ?? Data()
            return "\(mac.name) record \(shown(mac.record)), sees \(shown(settings?.entries[ICloudSync.jargonKey])), "
                + "list \(String(decoding: list, as: UTF8.self).debugDescription)"
        }.joined(separator: "\n")
    }
}
