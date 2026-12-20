import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct Q4RReaderGapRandom {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}

private func q4rItemName(_ i: Int) -> String {
    var n = i, s = ""
    repeat { s.append(Character(UnicodeScalar(UInt8(97 + n % 26)))); n /= 26 } while n > 0
    return "zz" + s
}

private func q4rThreeMacs(_ name: String) throws -> (r: Sync3Rig, c: ProbeMac) {
    let r = try Sync3Rig(name)
    let c = ProbeMac("\(name)-C", in: r.p.world, drive: r.p.drive) { r.p.list.prepare(&$0) }
    c.sync(at: pt(7)); r.p.a.sync(at: pt(7.5)); r.p.b.sync(at: pt(8)); c.sync(at: pt(8.5))
    try #require(r.p.list.start.allSatisfy { c.commands.contains($0) }, "setup: C holds the start list (\(c.commands))")
    return (r, c)
}

private func q4rFourRoundsOfAllThree(_ r: Sync3Rig, _ c: ProbeMac, from minute: Double) {
    for i in 0..<4 {
        let m = minute + Double(3 * i)
        r.p.a.sync(at: pt(m)); r.p.b.sync(at: pt(m + 1)); c.sync(at: pt(m + 2))
    }
}

private func q4rExpectKeptRemovedSameAndQuiet(_ r: Sync3Rig, _ c: ProbeMac, kept: [String], removed: [String], _ what: String) {
    let text = "A: \(r.p.a.commands), B: \(r.p.b.commands), C: \(c.commands)"
    for item in kept {
        expectProbe(r.p.a.commands.contains(item) && r.p.b.commands.contains(item) && c.commands.contains(item), "\(what): \(item) on all three Macs (\(text))")
    }
    for item in removed {
        expectProbe(!r.p.a.commands.contains(item) && !r.p.b.commands.contains(item) && !c.commands.contains(item), "\(what): \(item) stays removed on all three Macs (\(text))")
    }
    expectProbe(r.p.a.commands == r.p.b.commands && r.p.b.commands == c.commands, "\(what): the same list on every Mac (\(text))")
    let (a, b, cc) = (r.p.a.sync(at: pt(80)), r.p.b.sync(at: pt(81)), c.sync(at: pt(82)))
    expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty && cc.uploaded.isEmpty, "\(what): one more run of each uploads nothing (\(a.uploaded), \(b.uploaded), \(cc.uploaded))")
}

private func q4rSeededReaderGapRunEndsQuietWithTheSameListsAndNothingLost(seed: Int, steps: Int, finalRounds: Int) throws {
    let p = SyncedPair(.commands, "q4r-gap-\(seed)")
    try #require(p.ready, "setup: \(p.report)")
    let c = ProbeMac("q4r-gap-\(seed)-C", in: p.world, drive: p.drive) { p.list.prepare(&$0) }
    c.sync(at: pt(7)); p.a.sync(at: pt(7.5)); p.b.sync(at: pt(8)); c.sync(at: pt(8.5))
    try #require(p.list.start.allSatisfy(c.commands.contains), "setup: C holds the start list (\(c.commands))")
    let macs = [p.a, p.b, c], names = ["A", "B", "C"]
    var rng = Q4RReaderGapRandom(state: UInt64(seed) &* 7919 &+ 17 &+ 3 &* 101)
    var added = Set<String>(), removed = Set<String>(), counter = seed * 1000, log: [String] = []
    var minute = 10.0
    var snapshotCount = 0
    func snapshot() -> URL {
        snapshotCount += 1
        let url = p.world.root.appendingPathComponent("q4r-snapshot-\(snapshotCount)")
        probeCopyDrive(p.drive, url)
        return url
    }
    func edit(_ i: Int, at m: Double) {
        let mac = macs[i], present = mac.commands
        if present.isEmpty || rng.below(10) < 6 {
            counter += 1
            let name = q4rItemName(counter)
            added.insert(name)
            mac.edit(at: pt(m)) { $0.customCommands.append(probeCommand(name)) }
            log.append("\(names[i])+\(name)")
        } else {
            let name = present[rng.below(present.count)]
            removed.insert(name)
            mac.edit(at: pt(m)) { cfg in cfg.customCommands.removeAll { $0.name == name } }
            log.append("\(names[i])-\(name)")
        }
    }
    for _ in 0..<steps {
        let op = rng.below(10), x = rng.below(3)
        var y = rng.below(2)
        if y >= x { y += 1 }
        if op >= 8 {
            let z = 3 - x - y
            let k = 2 + rng.below(3), m = rng.below(k - 1)
            var view: URL?
            var zTook: [Int] = []
            for j in 0..<k {
                let t = minute + 0.05 * Double(j + 1)
                edit(x, at: t); macs[x].sync(at: pt(t + 0.01))
                if j == m { macs[y].sync(at: pt(t + 0.015)); view = snapshot() }
                if rng.below(2) == 0 { macs[z].sync(at: pt(t + 0.02)); zTook.append(j + 1) }
            }
            if let view { probeCopyDrive(view, p.drive) }
            edit(y, at: minute + 0.4); macs[y].sync(at: pt(minute + 0.45))
            log.append("gap\(k) \(names[x])>\(names[y])@\(m + 1) \(names[z])took\(zTook)")
            if rng.below(2) == 0 { macs[z].sync(at: pt(minute + 0.5)); log.append("\(names[z])s") }
            minute += 1
            continue
        }
        switch op {
        case 0...3:
            edit(x, at: minute); macs[x].sync(at: pt(minute + 0.5)); log.append("\(names[x])s")
        case 4...5:
            macs[x].sync(at: pt(minute + 0.5)); log.append("\(names[x])s")
        default:
            let before = snapshot(), yFirst = rng.below(2) == 0
            edit(x, at: minute + (yFirst ? 0.2 : 0.1)); edit(y, at: minute + (yFirst ? 0.1 : 0.2))
            macs[x].sync(at: pt(minute + 0.5)); probeCopyDrive(before, p.drive); macs[y].sync(at: pt(minute + 0.6))
            log.append("race \(names[x])>\(names[y])")
        }
        minute += 1
    }
    for i in 0..<finalRounds {
        for j in macs.indices { macs[j].sync(at: pt(minute + Double(i * macs.count + j))) }
    }
    minute += Double(finalRounds * macs.count) + 1
    let last = macs.indices.map { macs[$0].sync(at: pt(minute + Double($0))) }
    let lists = macs.map(\.commands)
    let alive = Set(p.list.start).union(added).subtracting(removed)
    let lost = alive.filter { item in lists.contains { !$0.contains(item) } }.sorted()
    let back = removed.filter { item in lists.contains { $0.contains(item) } }.sorted()
    withKnownIssue("a Mac merges another Mac's entry using as common copy a record that entry never saw, and an item is lost", isIntermittent: false) {
        expectProbe(lost.isEmpty, "seed \(seed): nothing lost (\(lost); \(lists); \(log.joined(separator: " ")))")
    }
    expectProbe(back.isEmpty, "seed \(seed): a removal stays removed (\(back); \(lists))")
    expectProbe(lists.allSatisfy { $0 == lists[0] }, "seed \(seed): the same list on every Mac (\(lists))")
    expectProbe(last.allSatisfy(\.uploaded.isEmpty), "seed \(seed): the last run of each uploads nothing (\(last.map(\.uploaded)))")
}

@Suite(.serialized)
struct Quality079CoreSync4ReviewAcceptanceTests {
    @Test(arguments: [false, true], [false, true])
    func aReaderThatMissedTheUploadTheRemoverSawLeavesTheRemovalStanding(_ bAlsoAdds: Bool, _ readerFirst: Bool) throws {
        let (r, c) = try q4rThreeMacs("q4r-d1-\(bAlsoAdds)-\(readerFirst)")
        var rig = r
        try rig.aAdds("delta", edit: 10, sync: 11)
        c.sync(at: pt(11.5))
        try #require(c.commands.contains("delta"), "setup: C took A#1 (\(c.commands))")
        try rig.aAdds("kilo", edit: 12, sync: 12.5)
        rig.p.b.sync(at: pt(13))
        try #require(rig.p.b.commands.contains("kilo"), "setup: B took A#2 (\(rig.p.b.commands))")
        rig.snapshot("two")
        try rig.aAdds("lima", edit: 13.5, sync: 14)
        c.sync(at: pt(14.5))
        try #require(c.commands.contains("lima") && c.commands.contains("kilo"), "setup: C took A#3 (\(c.commands))")
        try rig.restore("two")
        rig.p.b.edit(at: pt(15)) { cfg in
            cfg.customCommands.removeAll { $0.name == "kilo" }
            if bAlsoAdds { cfg.customCommands.append(probeCommand("echo")) }
        }
        let run = rig.p.b.sync(at: pt(15.5))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's write went up (\(run.uploaded))")
        if readerFirst {
            c.sync(at: pt(16)); rig.p.a.sync(at: pt(17))
        } else {
            rig.p.a.sync(at: pt(16)); c.sync(at: pt(17))
        }
        q4rFourRoundsOfAllThree(rig, c, from: 18)
        q4rExpectKeptRemovedSameAndQuiet(rig, c, kept: ["delta", "lima", "alpha", "beta", "gamma"] + (bAlsoAdds ? ["echo"] : []), removed: ["kilo"],
                                         "d1 bAlsoAdds=\(bAlsoAdds) readerFirst=\(readerFirst)")
    }

    @Test(arguments: [false, true])
    func aReaderThatMissedTheRemoversOwnUploadLeavesTheRemovalStanding(_ readerFirst: Bool) throws {
        let (r, c) = try q4rThreeMacs("q4r-d2-\(readerFirst)")
        var rig = r
        rig.p.b.edit(at: pt(10)) { $0.customCommands.append(probeCommand("yankee")) }
        let b1 = rig.p.b.sync(at: pt(10.2))
        try #require(b1.uploaded.contains(ICloudSync.commandsKey), "setup: B#1 (\(b1.uploaded))")
        rig.p.a.sync(at: pt(10.5))
        try #require(rig.p.a.commands.contains("yankee"), "setup: A took B#1 (\(rig.p.a.commands))")
        rig.snapshot("b1")
        try rig.aAdds("delta", edit: 11, sync: 11.5)
        c.sync(at: pt(12))
        try #require(c.commands.contains("delta") && c.commands.contains("yankee"), "setup: C took A#1 (\(c.commands))")
        try rig.restore("b1")
        rig.p.b.edit(at: pt(12.5)) { cfg in
            cfg.customCommands.removeAll { $0.name == "yankee" }
            cfg.customCommands.append(probeCommand("echo"))
        }
        let run = rig.p.b.sync(at: pt(13))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's write went up (\(run.uploaded))")
        if readerFirst {
            c.sync(at: pt(13.5)); rig.p.a.sync(at: pt(14))
        } else {
            rig.p.a.sync(at: pt(13.5)); c.sync(at: pt(14))
        }
        q4rFourRoundsOfAllThree(rig, c, from: 15)
        q4rExpectKeptRemovedSameAndQuiet(rig, c, kept: ["delta", "echo", "alpha", "beta", "gamma"], removed: ["yankee"], "d2 readerFirst=\(readerFirst)")
    }

    @Test(arguments: [3, 4])
    func twoMacsAReaderThatUploadsSeveralTimesLeavesTheOtherMacsRemovalStanding(_ uploads: Int) throws {
        var r = try Sync3Rig("q4r-d8-\(uploads)")
        try r.aAdds("kone", edit: 10, sync: 10.2)
        r.p.b.sync(at: pt(10.4))
        try r.aAdds("ktwo", edit: 10.6, sync: 10.8)
        r.p.b.sync(at: pt(11))
        try #require(r.p.b.commands.contains("kone") && r.p.b.commands.contains("ktwo"), "setup: B took A#1 and A#2 (\(r.p.report))")
        r.snapshot("a2")
        for i in 0..<uploads {
            let m = 11.2 + 0.2 * Double(i)
            r.p.b.edit(at: pt(m)) { $0.customCommands.append(probeCommand("bee\(q4rItemName(i))")) }
            let run = r.p.b.sync(at: pt(m + 0.1))
            try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's upload \(i + 1)")
        }
        try r.restore("a2")
        r.p.a.edit(at: pt(12.5)) { $0.customCommands.removeAll { $0.name == "kone" } }
        let run = r.p.a.sync(at: pt(13))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's write (\(run.uploaded))")
        r.abab(from: 14); r.abab(from: 18)
        expectProbe(r.p.neither("kone"), "d8 uploads=\(uploads): kone, which A removed, stays removed (\(r.p.report))")
        r.expectBoth(["ktwo", "alpha", "beta", "gamma"] + (0..<uploads).map { "bee\(q4rItemName($0))" }, "d8 uploads=\(uploads)")
        r.expectQuiet(from: 30)
    }

    @Test func threeMacsWithReaderGapsFromSeed44EndQuietWithTheSameListsAndNothingLost() throws {
        try q4rSeededReaderGapRunEndsQuietWithTheSameListsAndNothingLost(seed: 44, steps: 20, finalRounds: 30)
    }
}
