import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync3BoundAcceptanceTests {
    private func stateSize(_ mac: ProbeMac) -> Int { (try? Data(contentsOf: mac.engine.stateURL).count) ?? 0 }

    private func item(_ i: Int) -> String { "item" + String(UnicodeScalar(UInt8(97 + i))) }

    @Test func uploadsBeyondTheKeptHistoryLoseNothingAndKeepTheStateBounded() throws {
        var r = try Sync3Rig("q079-sync3-beyond")
        try r.deltaTakenByB()
        r.snapshot("one")
        let items = ["moda", "modb", "modc", "modd", "mode", "modf"]
        var kept: [Int] = []
        for (i, item) in items.enumerated() {
            try r.aAdds(item, edit: 14 + Double(2 * i), sync: 15 + Double(2 * i))
            kept.append(r.bookkeeping(r.p.a).count)
        }
        expectProbe(kept.allSatisfy { $0 <= 8 }, "A keeps at most 8 #... keys for the list after each upload (\(kept): \(r.bookkeeping(r.p.a)))")
        try r.restore("one")
        try r.bRemoves("delta", edit: 27, sync: 28)
        r.abab(from: 29)
        r.abab(from: 33)
        r.expectBoth(items + ["alpha", "beta", "gamma"], "(A's six uploads, B's write replaced them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        expectProbe(r.bookkeeping(r.p.a).count <= 8, "A keeps at most 8 #... keys at the end (\(r.bookkeeping(r.p.a)))")
        print("sync3 beyond the bound: delta is \(r.p.neither("delta") ? "gone on both Macs" : "back (\(r.p.report))")")
        r.expectQuiet(from: 37)
    }

    @Test func aMacWhoseUploadsTheOtherOnlyReadsKeepsABoundedState() throws {
        let r = try Sync3Rig("q079-sync3-reading-b")
        try r.aAdds("itema", edit: 10, sync: 11)
        r.p.b.sync(at: pt(12))
        var sizes: [Int] = [], kept: [Int] = [], idle: [[String]] = []
        for i in 1...12 {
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
            sizes.append(stateSize(r.p.a)); kept.append(r.bookkeeping(r.p.a).count)
        }
        expectProbe(idle.allSatisfy(\.isEmpty), "a run with no change uploads nothing (\(idle.filter { !$0.isEmpty }))")
        expectProbe(sizes[11] <= sizes[5] + 64, "A's state.json: \(sizes[5]) bytes after upload 6, \(sizes[11]) after upload 12 (slack 64)")
        expectProbe(kept.allSatisfy { $0 <= 8 }, "A keeps at most 8 #... keys for the list (\(kept))")
        r.abab(from: 80)
        expectProbe(r.p.a.commands == r.p.b.commands && r.p.b.commands.contains(item(12)) && !r.p.b.commands.contains(item(11)),
                    "B holds A's last list (\(r.p.report))")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "the start items kept (\(r.p.report))")
        r.expectQuiet(from: 85)
    }
}
