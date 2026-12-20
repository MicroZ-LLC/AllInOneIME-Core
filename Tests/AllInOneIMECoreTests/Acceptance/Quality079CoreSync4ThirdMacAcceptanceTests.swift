import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync4ThirdMacAcceptanceTests {
    private func rig(_ name: String) throws -> (r: Sync3Rig, c: ProbeMac) {
        var r = try Sync3Rig(name)
        let c = ProbeMac("\(name)-C", in: r.p.world, drive: r.p.drive) { r.p.list.prepare(&$0) }
        c.sync(at: pt(7)); r.p.a.sync(at: pt(7.5)); r.p.b.sync(at: pt(8)); c.sync(at: pt(8.5))
        try #require(r.p.list.start.allSatisfy { c.commands.contains($0) }, "setup: C holds the start list (\(c.commands))")
        r.snapshot("zero")
        return (r, c)
    }

    private func bWritesOnTheViewBeforeEveryUpload(_ r: Sync3Rig, at minute: Double, _ change: (inout Config) -> Void) throws {
        try r.restore("zero")
        r.p.b.edit(at: pt(minute), change)
        let run = r.p.b.sync(at: pt(minute + 0.5))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its entry up (\(run.uploaded))")
    }

    private func scenario(_ name: String, bEdits: (inout Config) -> Void) throws -> (r: Sync3Rig, c: ProbeMac) {
        let (r, c) = try rig(name)
        try r.aAdds("delta", edit: 10, sync: 11)
        c.sync(at: pt(12))
        try #require(c.commands.contains("delta"), "setup: C took delta (\(c.commands))")
        try bWritesOnTheViewBeforeEveryUpload(r, at: 12.5, bEdits)
        return (r, c)
    }

    private func addsEcho(_ config: inout Config) {
        config.customCommands.append(probeCommand("echo"))
    }

    private func removes(_ item: String) -> (inout Config) -> Void {
        { $0.customCommands.removeAll { $0.name == item } }
    }

    private func rounds(_ r: Sync3Rig, _ c: ProbeMac, from minute: Double) {
        for i in 0..<3 {
            let m = minute + Double(3 * i)
            r.p.a.sync(at: pt(m)); r.p.b.sync(at: pt(m + 1)); c.sync(at: pt(m + 2))
        }
    }

    private func report(_ r: Sync3Rig, _ c: ProbeMac) -> String {
        "A: \(r.p.a.commands), B: \(r.p.b.commands), C: \(c.commands)"
    }

    private func expectAll(_ r: Sync3Rig, _ c: ProbeMac, kept: [String], removed: [String] = []) {
        let text = report(r, c)
        for item in kept {
            expectProbe(r.p.a.commands.contains(item) && r.p.b.commands.contains(item) && c.commands.contains(item), "\(item) on all three Macs (\(text))")
        }
        for item in removed {
            expectProbe(!r.p.a.commands.contains(item) && !r.p.b.commands.contains(item) && !c.commands.contains(item), "\(item) stays removed on all three Macs (\(text))")
        }
        expectProbe(r.p.a.commands == r.p.b.commands && r.p.b.commands == c.commands, "the same list on all three Macs (\(text))")
        let (a, b, cc) = (r.p.a.sync(at: pt(60)), r.p.b.sync(at: pt(61)), c.sync(at: pt(62)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty && cc.uploaded.isEmpty,
                    "terminated: one more run of each uploads nothing (A: \(a.uploaded), B: \(b.uploaded), C: \(cc.uploaded))")
    }

    @Test func bsRemovalOnTheOldViewStaysRemovedAndNothingIsLostWhenCEditsAfterTakingTheUpload() throws {
        let (r, c) = try scenario("q079-sync4-third-b-removes") { addsEcho(&$0); removes("beta")(&$0) }
        c.edit(at: pt(14)) { $0.customCommands.append(probeCommand("foxtrot")) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        withKnownIssue("a third Mac that took A's upload and edited the list reads B's older entry as a removal of it", isIntermittent: false) {
            expectAll(r, c, kept: ["delta", "echo", "foxtrot", "alpha", "gamma"], removed: ["beta"])
        }
    }

    @Test func csOwnRemovalStaysRemovedAndTheUploadIsKeptWhenCRemovesWhileAddingFoxtrot() throws {
        let (r, c) = try scenario("q079-sync4-third-c-removes", bEdits: addsEcho)
        c.edit(at: pt(14)) { $0.customCommands.append(probeCommand("foxtrot")); removes("gamma")(&$0) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        withKnownIssue("a third Mac that took A's upload and edited the list reads B's older entry as a removal of it", isIntermittent: false) {
            expectAll(r, c, kept: ["delta", "echo", "foxtrot", "alpha", "beta"], removed: ["gamma"])
        }
    }

    @Test func bothRemovalsStayRemovedAndTheUploadIsKeptWhenBAndCEachRemoveADifferentItem() throws {
        let (r, c) = try scenario("q079-sync4-third-both-remove") { addsEcho(&$0); removes("beta")(&$0) }
        c.edit(at: pt(14)) { $0.customCommands.append(probeCommand("foxtrot")); removes("gamma")(&$0) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        withKnownIssue("a third Mac that took A's upload and edited the list reads B's older entry as a removal of it", isIntermittent: false) {
            expectAll(r, c, kept: ["delta", "echo", "foxtrot", "alpha"], removed: ["beta", "gamma"])
        }
    }

    @Test func bothUploadsAreKeptWhenCTookTwoUploadsOfAAheadOfBsViewBeforeBoth() throws {
        let (r, c) = try rig("q079-sync4-third-two-uploads")
        try r.aAdds("delta", edit: 10, sync: 11)
        c.sync(at: pt(12))
        try r.aAdds("kilo", edit: 12.2, sync: 12.4)
        c.sync(at: pt(12.6))
        try #require(c.commands.contains("delta") && c.commands.contains("kilo"), "setup: C took both uploads (\(c.commands))")
        try bWritesOnTheViewBeforeEveryUpload(r, at: 12.8, addsEcho)
        c.edit(at: pt(14)) { $0.customCommands.append(probeCommand("foxtrot")) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        withKnownIssue("a third Mac that took A's upload and edited the list reads B's older entry as a removal of it", isIntermittent: false) {
            expectAll(r, c, kept: ["delta", "kilo", "echo", "foxtrot", "alpha", "beta", "gamma"])
        }
    }

    @Test func theSecondUploadIsKeptWhenBsViewHadTheFirstButCTookTheSecondToo() throws {
        let made = try rig("q079-sync4-third-second-ahead")
        var r = made.r
        let c = made.c
        try r.aAdds("delta", edit: 10, sync: 11)
        c.sync(at: pt(12))
        r.p.b.sync(at: pt(12.2))
        try #require(r.p.b.commands.contains("delta"), "setup: B took delta (\(r.p.b.commands))")
        r.snapshot("one")
        try r.aAdds("kilo", edit: 12.4, sync: 12.6)
        c.sync(at: pt(12.8))
        try #require(c.commands.contains("kilo"), "setup: C took kilo (\(c.commands))")
        try r.restore("one")
        r.p.b.edit(at: pt(13), addsEcho)
        let run = r.p.b.sync(at: pt(13.2))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its entry up (\(run.uploaded))")
        c.edit(at: pt(14)) { $0.customCommands.append(probeCommand("foxtrot")) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        withKnownIssue("a third Mac that took A's upload and edited the list reads B's older entry as a removal of it", isIntermittent: false) {
            expectAll(r, c, kept: ["delta", "kilo", "echo", "foxtrot", "alpha", "beta", "gamma"])
        }
    }

    @Test func aThirdMacThatOnlyReadsKeepsTheUploadWhenBAlsoRemovesAnItem() throws {
        let (r, c) = try scenario("q079-sync4-third-reads-b-removes") { addsEcho(&$0); removes("beta")(&$0) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        expectAll(r, c, kept: ["delta", "echo", "alpha", "gamma"], removed: ["beta"])
    }

    @Test func aThirdMacsEditOnTopOfBsEntryThatSawTheUploadKeepsEverything() throws {
        let (r, c) = try rig("q079-sync4-third-b-on-top")
        try r.aAdds("delta", edit: 10, sync: 11)
        c.sync(at: pt(12))
        r.p.b.sync(at: pt(12.2))
        try #require(r.p.b.commands.contains("delta"), "setup: B took delta (\(r.p.b.commands))")
        r.p.b.edit(at: pt(12.5), removes("beta"))
        r.p.b.edit(at: pt(12.6), addsEcho)
        let run = r.p.b.sync(at: pt(13))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its entry up (\(run.uploaded))")
        c.edit(at: pt(14)) { $0.customCommands.append(probeCommand("foxtrot")) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        expectAll(r, c, kept: ["delta", "echo", "foxtrot", "alpha", "gamma"], removed: ["beta"])
    }
}
