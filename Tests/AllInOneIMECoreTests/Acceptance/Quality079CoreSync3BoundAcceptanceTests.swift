import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync3BoundAcceptanceTests {
    private func stateSize(_ mac: ProbeMac) -> Int { (try? Data(contentsOf: mac.engine.stateURL).count) ?? 0 }

    private func item(_ i: Int) -> String { "item" + String(UnicodeScalar(UInt8(97 + i))) }

    @Test func sixUploadsReplacedByAnOlderViewLoseNothingAndLeaveNoExtraKeys() throws {
        var r = try Sync3Rig("q079-sync3-beyond")
        try r.deltaTakenByB()
        r.snapshot("one")
        let items = ["moda", "modb", "modc", "modd", "mode", "modf"]
        var extra: [[String]] = []
        for (i, item) in items.enumerated() {
            try r.aAdds(item, edit: 14 + Double(2 * i), sync: 15 + Double(2 * i))
            extra.append(r.hashKeys(r.p.a))
        }
        expectProbe(extra.allSatisfy(\.isEmpty), "A's state has no # key after any upload (\(extra))")
        try r.restore("one")
        try r.bRemoves("delta", edit: 27, sync: 28)
        r.abab(from: 29)
        r.abab(from: 33)
        r.expectBoth(items + ["alpha", "beta", "gamma"], "(A's six uploads, B's write replaced them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        expectProbe(r.hashKeys(r.p.a).isEmpty, "A's state has no # key at the end (\(r.hashKeys(r.p.a)))")
        expectProbe(r.p.neither("delta"), "delta, which B removed, stays removed (\(r.p.report))")
        r.expectQuiet(from: 37)
    }

    @Test func aMacWhoseUploadsTheOtherOnlyReadsKeepsABoundedState() throws {
        let r = try Sync3Rig("q079-sync3-reading-b")
        try r.aAdds("itema", edit: 10, sync: 11)
        r.p.b.sync(at: pt(12))
        var sizes: [Int] = [], extra: [[String]] = [], idle: [[String]] = []
        for i in 1...24 {
            let m = 12 + Double(4 * i)
            let old = item(i - 1), new = item(i)
            r.p.a.edit(at: pt(m)) { c in
                c.customCommands.removeAll { $0.name == old }
                c.customCommands.append(probeCommand(new))
            }
            let up = r.p.a.sync(at: pt(m + 1))
            try #require(up.uploaded.contains(ICloudSync.commandsKey), "setup: upload \(i) went up (\(up.uploaded))")
            r.p.b.sync(at: pt(m + 2))
            idle.append(r.p.a.sync(at: pt(m + 3)).uploaded)
            sizes.append(stateSize(r.p.a)); extra.append(r.hashKeys(r.p.a))
        }
        expectProbe(idle.allSatisfy(\.isEmpty), "a run with no change uploads nothing (\(idle.filter { !$0.isEmpty }))")
        expectProbe(sizes[23] <= sizes[17] + 6 * 80 + 64,
                    "A's state.json: \(sizes[17]) bytes after upload 18, \(sizes[23]) after upload 24 (six removal records, slack 64)")
        expectProbe(extra.allSatisfy(\.isEmpty), "A's state has no # key (\(extra))")
        r.abab(from: 130)
        expectProbe(r.p.a.commands == r.p.b.commands && r.p.b.commands.contains(item(24)) && !r.p.b.commands.contains(item(23)),
                    "B holds A's last list (\(r.p.report))")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "the start items kept (\(r.p.report))")
        r.expectQuiet(from: 135)
    }
}
