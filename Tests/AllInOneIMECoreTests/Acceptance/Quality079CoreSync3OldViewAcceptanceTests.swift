import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync3OldViewAcceptanceTests {

    @Test func anOverwriteMadeOnAViewOneUploadBehindKeepsTheOtherMacsRemoval() throws {
        var r = try Sync3Rig("q079-sync3-reviewer")
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        try r.restore("one")
        try r.bRemoves("delta", edit: 15.5, sync: 16)
        try #require(!r.settingsText.contains("kilo"), "setup: B's write replaced A's upload #2, as in the race")
        r.abab(from: 17)
        expectProbe(r.p.neither("delta"), "delta is on neither Mac after A, B, A, B (\(r.p.report))")
        expectProbe(!r.settingsText.contains("delta"), "delta is not in settings.json")
        r.expectBoth(["kilo", "alpha", "beta", "gamma"], "(kilo was A's upload #2, B's write replaced it)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        r.expectQuiet(from: 21)
    }

    @Test func anOverwriteMadeOnAViewOneUploadBehindKeepsThisMacsOwnRemoval() throws {
        var r = try Sync3Rig("q079-sync3-own-removal")
        try r.deltaTakenByB()
        r.snapshot("one")
        r.p.a.edit(at: pt(14)) { $0.customCommands.removeAll { $0.name == "delta" } }
        let up = r.p.a.sync(at: pt(15))
        try #require(up.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its removal up (\(up.uploaded))")
        try r.restore("one")
        r.p.b.edit(at: pt(15.5)) { $0.customCommands.append(probeCommand("echo")) }
        let bRun = r.p.b.sync(at: pt(16))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put echo up (\(bRun.uploaded))")
        try #require(r.settingsText.contains("delta") && r.settingsText.contains("echo"), "setup: B's write holds delta and echo")
        r.abab(from: 17)
        expectProbe(r.p.neither("delta"), "delta (A's removal) is on neither Mac after A, B, A, B (\(r.p.report))")
        r.expectBoth(["echo", "alpha", "beta", "gamma"], "(B's addition and the start items)")
        expectProbe(!r.settingsText.contains("delta"), "delta is not in settings.json")
        r.expectQuiet(from: 21)
    }

    @Test func anOverwriteMadeTwoUploadsBehindKeepsTheRemovalAndBothLaterAdditions() throws {
        var r = try Sync3Rig("q079-sync3-deeper")
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        try r.aAdds("lima", edit: 16, sync: 17)
        try r.restore("one")
        try r.bRemoves("delta", edit: 17.5, sync: 18)
        r.abab(from: 19)
        r.abab(from: 23)
        expectProbe(r.p.neither("delta"), "delta is on neither Mac (\(r.p.report))")
        r.expectBoth(["kilo", "lima", "alpha", "beta", "gamma"], "(A's uploads #2 and #3, B never saw them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        r.expectQuiet(from: 27)
    }
}
