import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync2DroppedMergeAcceptanceTests {
    @Test func aDroppedReMergeThatWentUpAsAPutDoesNotLoseTheOverwrittenItem() throws {
        let p = SyncedPair(.commands, "q079-sync2-dropped")
        try #require(p.ready, "setup: \(p.report)")
        let fm = FileManager.default
        let folder = p.drive.appendingPathComponent("AllInOneIME")
        let copy0 = p.world.root.appendingPathComponent("folder-0"), copyA = p.world.root.appendingPathComponent("folder-A")
        func put(_ copy: URL) throws { try fm.removeItem(at: folder); try fm.copyItem(at: copy, to: folder) }
        try fm.copyItem(at: folder, to: copy0)
        let same = SyncListMergeItemAcceptanceTests.edit("alpha", "same edit")
        p.a.edit(at: pt(10)) { same(&$0); $0.customCommands.append(probeCommand("delta")) }
        p.b.edit(at: pt(10.5)) { same(&$0); $0.temperature = 0.7 }
        let aRun = p.a.sync(at: pt(11))
        try #require(aRun.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its list up (\(aRun.uploaded))")
        try fm.copyItem(at: folder, to: copyA)
        try put(copy0)
        let bRun = p.b.sync(at: pt(11.5))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its list up (\(bRun.uploaded))")
        let text = Quality079CoreSyncOverlapAcceptanceTests.settingsText(p)
        try #require(!text.contains("delta"), "setup: B's write replaced A's, as in the race")
        p.b.edit(at: pt(11.9), SyncListMergeItemAcceptanceTests.edit("alpha", "edited by B again"))
        var bInWindow: ICloudSyncEngine.Report?
        let went = p.a.sync(at: pt(12)) { bInWindow = p.b.sync(at: pt(12)) }
        try #require(went, "setup: A's run wrote config.json (it took B's temperature) and B's run went meanwhile")
        try #require(bInWindow?.uploaded.contains(ICloudSync.commandsKey) == true, "setup: B's run put its list up (\(bInWindow?.uploaded ?? []))")
        try #require(p.a.config.temperature == 0.7, "setup: A's run took B's temperature")
        p.a.sync(at: pt(13)); p.b.sync(at: pt(14)); p.a.sync(at: pt(15)); p.b.sync(at: pt(16))
        let settings = Quality079CoreSyncOverlapAcceptanceTests.settingsText(p)
        expectProbe(p.both("delta"), "A's delta on both Macs after A, B, A, B (\(p.report))")
        expectProbe(settings.contains("delta"), "delta in settings.json (\(settings.contains("delta")))")
        let (a, b) = (Quality079CoreSyncOverlapAcceptanceTests.prompt("alpha", p.a), Quality079CoreSyncOverlapAcceptanceTests.prompt("alpha", p.b))
        expectProbe(a == "edited by B again" && b == "edited by B again", "B's newer edit of alpha on both Macs (A: \(a ?? "-"), B: \(b ?? "-"))")
        expectProbe(p.a.commands == p.b.commands, "the same commands on both Macs (\(p.report))")
        expectProbe(["beta", "gamma"].allSatisfy(p.both), "nothing else lost (\(p.report))")
        let (ra, rb) = (p.a.sync(at: pt(17)), p.b.sync(at: pt(18)))
        expectProbe(ra.uploaded.isEmpty && rb.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(ra.uploaded), B: \(rb.uploaded))")
    }
}
