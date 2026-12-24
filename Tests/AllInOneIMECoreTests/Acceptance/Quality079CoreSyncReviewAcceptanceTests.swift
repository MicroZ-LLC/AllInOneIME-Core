import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct OverwrittenUpload {
    let p: SyncedPair
    let c: ProbeMac?

    init(_ name: String, third: Bool = false) throws {
        p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
        if third {
            let mac = ProbeMac("\(name)-C", in: p.world, drive: p.drive) { _ in }
            mac.sync(at: pt(6.5)); p.a.sync(at: pt(6.6)); p.b.sync(at: pt(6.7)); mac.sync(at: pt(6.8))
            try #require(["alpha", "beta", "gamma"].allSatisfy { mac.commands.contains($0) }, "setup: C joined (\(mac.commands))")
            c = mac
        } else {
            c = nil
        }
        let fm = FileManager.default
        let folder = p.drive.appendingPathComponent("AllInOneIME")
        let copy = p.world.root.appendingPathComponent("folder-before")
        try fm.copyItem(at: folder, to: copy)
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.edit(at: pt(10.5)) { $0.customCommands.append(probeCommand("epsilon")) }
        let aRun = p.a.sync(at: pt(11))
        try #require(aRun.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its list up (\(aRun.uploaded))")
        try fm.removeItem(at: folder)
        try fm.copyItem(at: copy, to: folder)
        let bRun = p.b.sync(at: pt(11.5))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its list up (\(bRun.uploaded))")
        let text = Self.settingsText(p)
        try #require(text.contains("epsilon") && !text.contains("delta"), "setup: B's write replaced A's, as in the race")
    }

    static func settingsText(_ p: SyncedPair) -> String { Quality079CoreSyncOverlapAcceptanceTests.settingsText(p) }

    func expectAllKept(_ names: [String], after what: String) {
        let text = Self.settingsText(p)
        for name in names {
            expectProbe(p.both(name) && c?.commands.contains(name) != false, "\(name) on every Mac \(what) (\(report))")
            expectProbe(text.contains(name), "\(name) in settings.json \(what)")
        }
    }

    var report: String { p.report + (c.map { ", C: \($0.commands)" } ?? "") }
}

@Suite(.serialized)
struct Quality079CoreSyncReviewAcceptanceTests {

    @Test func anOverwrittenUploadSurvivesOneMoreEditOnTopOfTheOverwritingEntry() throws {
        let r = try OverwrittenUpload("q079-review-a")
        r.p.b.edit(at: pt(11.7)) { $0.customCommands.append(probeCommand("zeta")) }
        r.p.b.sync(at: pt(11.7))
        r.p.a.sync(at: pt(12)); r.p.b.sync(at: pt(13)); r.p.a.sync(at: pt(14)); r.p.b.sync(at: pt(15))
        r.expectAllKept(["delta", "epsilon", "zeta"], after: "A, B, A, B")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same commands on both Macs (\(r.report))")
    }

    @Test func anOverwrittenUploadSurvivesAThirdMacsEditOnTopOfTheOverwritingEntry() throws {
        let r = try OverwrittenUpload("q079-review-a3", third: true)
        let c = try #require(r.c)
        c.sync(at: pt(11.6))
        c.edit(at: pt(11.7)) { $0.customCommands.append(probeCommand("zeta")) }
        c.sync(at: pt(11.7))
        for round in 0..<2 {
            let t = 12 + Double(3 * round)
            r.p.a.sync(at: pt(t)); r.p.b.sync(at: pt(t + 1)); c.sync(at: pt(t + 2))
        }
        r.expectAllKept(["delta", "epsilon", "zeta"], after: "A, B, C, A, B, C")
    }

    @Test func anOverwrittenUploadComesBackAfterTheMacTurnedSyncOffAndOn() throws {
        let r = try OverwrittenUpload("q079-review-c")
        RejoinRig.edit(r.p.a, at: 12) { $0.iCloudSync.enabled = false }
        RejoinRig.edit(r.p.a, at: 20) { $0.iCloudSync.enabled = true }
        r.p.settle(from: 22)
        r.expectAllKept(["delta", "epsilon"], after: "a rejoin")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "nothing else lost (\(r.report))")
    }
}

@Suite(.serialized)
struct Quality079CoreSyncReviewCategoryAcceptanceTests {
    private func rig(_ name: String) throws -> SyncedPair {
        try #require(ICloudSync.category(of: ICloudSync.commandsKey) == .jargon, "setup: the commands are in the jargon category")
        let p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
        RejoinRig.edit(p.a, at: 8) { $0.iCloudSync.jargon = false }
        try #require(p.a.state.paused.contains(.jargon), "setup: A's commands are paused: \(p.a.state.paused)")
        return p
    }

    private func prompts(_ p: SyncedPair) -> String { "A: \(RejoinRig.prompt("beta", p.a) ?? "-"), B: \(RejoinRig.prompt("beta", p.b) ?? "-")" }

    @Test func anEditMadeWhileACategoryWasOffIsAsOldAsItIs() throws {
        let p = try rig("q079-review-b1")
        RejoinRig.edit(p.a, at: 10, RejoinRig.set("beta", "edited on A while off"))
        RejoinRig.edit(p.b, at: 12, RejoinRig.set("beta", "edited on B later"))
        RejoinRig.edit(p.a, at: 20) { $0.iCloudSync.jargon = true }
        p.settle(from: 22)
        let (a, b) = (RejoinRig.prompt("beta", p.a), RejoinRig.prompt("beta", p.b))
        expectProbe(a == "edited on B later" && b == "edited on B later", "B's newer edit of beta (12) on both Macs (\(prompts(p)))")
    }

    @Test func aRemovalMadeWhileACategoryWasOffBeatsAnOlderEdit() throws {
        let p = try rig("q079-review-b2")
        RejoinRig.edit(p.b, at: 10, RejoinRig.set("beta", "edited on B before the removal"))
        RejoinRig.edit(p.a, at: 12) { $0.customCommands.removeAll { $0.name == "beta" } }
        RejoinRig.edit(p.a, at: 20) { $0.iCloudSync.jargon = true }
        p.settle(from: 22)
        expectProbe(p.neither("beta"), "beta, removed (12) after B's edit (10), is gone on both Macs (\(p.report))")
        expectProbe(p.both("alpha") && p.both("gamma"), "nothing else lost (\(p.report))")
    }
}
