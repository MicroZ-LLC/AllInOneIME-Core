import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync2MovedMacAcceptanceTests {
    private func text(_ p: SyncedPair) -> String { Quality079CoreSyncOverlapAcceptanceTests.settingsText(p) }

    private func prompt(_ name: String, _ mac: ProbeMac) -> String? { mac.config.customCommands.first { $0.name == name }?.prompt }

    private func markers(_ mac: ProbeMac) -> [String] { mac.state.entries.keys.filter { $0.hasSuffix("#before") }.sorted() }

    private func movedAfterUpload(_ name: String) throws -> SyncedPair {
        let p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        let up = p.a.sync(at: pt(11))
        try #require(up.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put delta up (\(up.uploaded))")
        p.b.sync(at: pt(12))
        try #require(p.b.commands.contains("delta"), "setup: B took delta (\(p.report))")
        p.a.sync(at: pt(13))
        try #require(!markers(p.a).isEmpty, "setup: A's marker still stands (\(markers(p.a)))")
        let oldID = p.a.state.macID
        p.a.engine.machineID = { "another-machine" }
        let move = p.a.sync(at: pt(13.5))
        try #require(move.newMachine && p.a.state.macID != oldID, "setup: A got a new Mac id (\(move.newMachine))")
        return p
    }

    private func quiet(_ p: SyncedPair) { p.b.sync(at: pt(13.8)) }

    @Test func aMovedMacKeepsTheOtherMacsRemovalOfWhatItUploaded() throws {
        let p = try movedAfterUpload("q079-sync2-moved-remove")
        quiet(p)
        p.b.edit(at: pt(14)) { $0.customCommands.removeAll { $0.name == "delta" } }
        let bRun = p.b.sync(at: pt(15))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its removal up (\(bRun.uploaded))")
        p.a.sync(at: pt(16)); p.b.sync(at: pt(17)); p.a.sync(at: pt(18)); p.b.sync(at: pt(19))
        expectProbe(p.neither("delta"), "delta is on neither Mac after A, B, A, B (\(p.report))")
        expectProbe(!text(p).contains("delta"), "delta is not in settings.json")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(p.both), "the rest of the list is intact (\(p.report))")
        let (a, b) = (p.a.sync(at: pt(20)), p.b.sync(at: pt(21)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }

    @Test func aMovedMacTakesTheOtherMacsEditMadeOnTopOfItsUpload() throws {
        let p = try movedAfterUpload("q079-sync2-moved-edit")
        quiet(p)
        p.b.edit(at: pt(14)) { c in if let i = c.customCommands.firstIndex(where: { $0.name == "alpha" }) { c.customCommands[i].prompt = "alpha by B" } }
        p.b.sync(at: pt(15))
        p.a.sync(at: pt(16)); p.b.sync(at: pt(17)); p.a.sync(at: pt(18))
        expectProbe(prompt("alpha", p.a) == "alpha by B" && prompt("alpha", p.b) == "alpha by B",
                    "B's edit on both Macs (A: \(prompt("alpha", p.a) ?? "-"), B: \(prompt("alpha", p.b) ?? "-"))")
        expectProbe(p.both("delta"), "delta stays on both Macs (\(p.report))")
        expectProbe(p.a.config.customCommands.filter { $0.name == "delta" }.count == 1 && p.b.config.customCommands.filter { $0.name == "delta" }.count == 1,
                    "delta is not duplicated (\(p.report))")
        expectProbe(p.a.commands == p.b.commands && ["alpha", "beta", "gamma"].allSatisfy(p.both), "the same list, nothing else lost (\(p.report))")
        expectProbe(markers(p.a).isEmpty, "A's marker is settled by B's entry made on top (\(markers(p.a)))")
        let (a, b) = (p.a.sync(at: pt(20)), p.b.sync(at: pt(21)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }

    @Test func aMovedMacStillGetsItsOverwrittenUploadBack() throws {
        let p = try movedAfterUpload("q079-sync2-moved-race")
        quiet(p)
        let fm = FileManager.default
        let folder = p.drive.appendingPathComponent("AllInOneIME"), before = p.world.root.appendingPathComponent("folder-before")
        try fm.copyItem(at: folder, to: before)
        p.a.edit(at: pt(20)) { $0.customCommands.append(probeCommand("kilo")) }
        p.b.edit(at: pt(20.5)) { $0.customCommands.append(probeCommand("lima")) }
        let aRun = p.a.sync(at: pt(21))
        try #require(aRun.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put kilo up (\(aRun.uploaded))")
        try fm.removeItem(at: folder)
        try fm.copyItem(at: before, to: folder)
        let bRun = p.b.sync(at: pt(21.5))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its list up (\(bRun.uploaded))")
        try #require(text(p).contains("lima") && !text(p).contains("kilo"), "setup: B's write replaced A's, as in the race")
        p.a.sync(at: pt(22)); p.b.sync(at: pt(23)); p.a.sync(at: pt(24)); p.b.sync(at: pt(25))
        for name in ["kilo", "lima", "delta"] {
            expectProbe(p.both(name), "\(name) on both Macs after A, B, A, B (\(p.report))")
            expectProbe(text(p).contains(name), "\(name) in settings.json")
        }
        expectProbe(p.a.commands == p.b.commands && ["alpha", "beta", "gamma"].allSatisfy(p.both), "the same list, nothing else lost (\(p.report))")
        let (a, b) = (p.a.sync(at: pt(26)), p.b.sync(at: pt(27)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }
}
