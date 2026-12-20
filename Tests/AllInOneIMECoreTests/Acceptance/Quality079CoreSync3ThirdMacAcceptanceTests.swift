import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync3ThirdMacAcceptanceTests {
    private func rig(_ name: String) throws -> (r: Sync3Rig, c: ProbeMac) {
        var r = try Sync3Rig(name)
        let c = ProbeMac("\(name)-C", in: r.p.world, drive: r.p.drive) { r.p.list.prepare(&$0) }
        c.sync(at: pt(7)); r.p.a.sync(at: pt(7.5)); r.p.b.sync(at: pt(8)); c.sync(at: pt(8.5))
        try #require(r.p.list.start.allSatisfy { c.commands.contains($0) }, "setup: C holds the start list (\(c.commands))")
        r.snapshot("zero")
        return (r, c)
    }

    private func scenario(_ name: String) throws -> (r: Sync3Rig, c: ProbeMac) {
        let (r, c) = try rig(name)
        try r.aAdds("delta", edit: 10, sync: 11)
        c.sync(at: pt(12))
        try #require(c.commands.contains("delta"), "setup: C took delta (\(c.commands))")
        try r.restore("zero")
        r.p.b.edit(at: pt(12.5)) { $0.customCommands.append(probeCommand("echo")) }
        let run = r.p.b.sync(at: pt(13))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put echo up (\(run.uploaded))")
        return (r, c)
    }

    private func rounds(_ r: Sync3Rig, _ c: ProbeMac, from minute: Double) {
        for i in 0..<3 {
            let m = minute + Double(3 * i)
            r.p.a.sync(at: pt(m)); r.p.b.sync(at: pt(m + 1)); c.sync(at: pt(m + 2))
        }
    }

    private func expectAll(_ r: Sync3Rig, _ c: ProbeMac, _ items: [String]) {
        let report = "A: \(r.p.a.commands), B: \(r.p.b.commands), C: \(c.commands)"
        for item in items {
            expectProbe(r.p.a.commands.contains(item) && r.p.b.commands.contains(item) && c.commands.contains(item), "\(item) on all three Macs (\(report))")
        }
        expectProbe(r.p.a.commands == r.p.b.commands && r.p.b.commands == c.commands, "the same list on all three Macs (\(report))")
        let (a, b, cc) = (r.p.a.sync(at: pt(60)), r.p.b.sync(at: pt(61)), c.sync(at: pt(62)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty && cc.uploaded.isEmpty,
                    "terminated: one more run of each uploads nothing (A: \(a.uploaded), B: \(b.uploaded), C: \(cc.uploaded))")
    }

    @Test func aThirdMacsEditAfterTakingAnUploadDoesNotLoseItBecauseOfAnEntryMadeWithoutIt() throws {
        let (r, c) = try scenario("q079-sync3-third-edit")
        c.edit(at: pt(14)) { $0.customCommands.append(probeCommand("foxtrot")) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        withKnownIssue("a third Mac that took A's upload and edited the list reads B's older entry as a removal of it", isIntermittent: false) {
            expectAll(r, c, ["delta", "echo", "foxtrot", "alpha", "beta", "gamma"])
        }
    }

    @Test func aThirdMacThatOnlyReadsKeepsTheUploadToo() throws {
        let (r, c) = try scenario("q079-sync3-third-reads")
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        expectAll(r, c, ["delta", "echo", "alpha", "beta", "gamma"])
    }
}
