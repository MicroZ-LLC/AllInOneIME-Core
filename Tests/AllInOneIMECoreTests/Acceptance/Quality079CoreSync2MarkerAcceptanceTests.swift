import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync2MarkerAcceptanceTests {

    @Test func anOverwrittenUploadComesBackAfterTheCategoryWasSwitchedOffAlone() throws {
        let r = try OverwrittenUpload("q079-sync2-category")
        RejoinRig.edit(r.p.a, at: 12) { $0.iCloudSync.jargon = false }
        try #require(r.p.a.state.paused.contains(.jargon), "setup: A's commands are paused: \(r.p.a.state.paused)")
        r.p.a.sync(at: pt(14))
        RejoinRig.edit(r.p.a, at: 20) { $0.iCloudSync.jargon = true }
        r.p.settle(from: 22)
        r.expectAllKept(["delta", "epsilon"], after: "the category was switched off and on")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "nothing else lost (\(r.report))")
        let (a, b) = (r.p.a.sync(at: pt(40)), r.p.b.sync(at: pt(41)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }

    private func markers(_ mac: ProbeMac) -> [String] { mac.state.entries.keys.filter { $0.hasSuffix("#before") }.sorted() }

    private func stateSize(_ mac: ProbeMac) -> Int { (try? Data(contentsOf: mac.engine.stateURL).count) ?? 0 }

    private func prompt(_ name: String, _ mac: ProbeMac) -> String? { mac.config.customCommands.first { $0.name == name }?.prompt }

    @Test func aSingleMacsListEditsTerminateAndKeepOneBoundedMarker() throws {
        let p = SyncedPair(.commands, "q079-sync2-single")
        try #require(p.ready, "setup: \(p.report)")
        var minute = 10.0
        func step(_ change: @escaping (inout Config) -> Void) {
            p.a.edit(at: pt(minute), change)
            p.a.sync(at: pt(minute + 0.5))
            p.b.sync(at: pt(minute + 0.9))
            minute += 2
        }
        step { $0.customCommands.append(probeCommand("kilo")) }
        step { $0.customCommands.append(probeCommand("lima")) }
        step { c in if let i = c.customCommands.firstIndex(where: { $0.name == "kilo" }) { c.customCommands[i].prompt = "kilo edited" } }
        step { $0.customCommands.removeAll { $0.name == "lima" } }
        step { $0.customCommands.append(probeCommand("mike")) }
        step { $0.customCommands.removeAll { $0.name == "beta" } }
        var noChange: [[String]] = [], counts: [Int] = [], keys: [[String]] = [], sizes: [Int] = []
        for i in 0..<20 {
            step { c in if let j = c.customCommands.firstIndex(where: { $0.name == "alpha" }) { c.customCommands[j].prompt = String(format: "v%02d", i) } }
            let idle = p.a.sync(at: pt(minute + 0.5)); minute += 2
            noChange.append(idle.uploaded)
            counts.append(markers(p.a).count)
            keys.append(p.a.state.entries.keys.sorted())
            sizes.append(stateSize(p.a))
        }
        expectProbe(noChange.allSatisfy(\.isEmpty), "(a) a run with no change uploads nothing (\(noChange.filter { !$0.isEmpty }))")
        expectProbe(counts.allSatisfy { $0 <= 1 }, "(b) at most one #before marker in A's record (\(counts))")
        expectProbe(keys[7...].allSatisfy { $0 == keys[7] }, "(b) A's record has no other growth: same keys from the 8th cycle (\(keys.last ?? []))")
        expectProbe(Double(sizes[19]) <= Double(sizes[7]) * 1.1, "(b) A's record does not keep growing: \(sizes[7]) bytes at cycle 8, \(sizes[19]) at cycle 20")
        let expected = ["alpha", "gamma", "kilo", "mike"]
        let text = Quality079CoreSyncOverlapAcceptanceTests.settingsText(p)
        expectProbe(p.a.commands == expected && p.b.commands == expected, "(c) the list is as A made it on both Macs (\(p.report))")
        expectProbe(expected.allSatisfy(text.contains), "(c) settings.json holds A's list")
        expectProbe(prompt("kilo", p.a) == "kilo edited" && prompt("kilo", p.b) == "kilo edited", "(c) A's edit of kilo kept on both Macs")
        p.b.edit(at: pt(minute)) { c in if let j = c.customCommands.firstIndex(where: { $0.name == "gamma" }) { c.customCommands[j].prompt = "gamma by B" } }
        p.b.sync(at: pt(minute + 0.5))
        p.a.sync(at: pt(minute + 1))
        expectProbe(prompt("gamma", p.a) == "gamma by B", "(d) B's edit is on A (\(prompt("gamma", p.a) ?? "-"))")
        expectProbe(p.neither("beta"), "(d) A's removal of beta does not come back (\(p.report))")
        expectProbe(markers(p.a).isEmpty, "(d) A's marker is gone, settled by B's entry made on top (\(markers(p.a)))")
        let (a, b) = (p.a.sync(at: pt(minute + 2)), p.b.sync(at: pt(minute + 3)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }
}
