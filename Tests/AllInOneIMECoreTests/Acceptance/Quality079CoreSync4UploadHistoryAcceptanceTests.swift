import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync4UploadHistoryAcceptanceTests {
    private func loseCommandsKeyInTheDrive(_ r: Sync3Rig) throws {
        let url = r.p.drive.appendingPathComponent("AllInOneIME").appendingPathComponent(ICloudSync.settingsFile)
        var settings = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], "setup: settings.json reads")
        try #require(settings[ICloudSync.commandsKey] != nil, "setup: settings.json holds the list before it is lost")
        settings[ICloudSync.commandsKey] = nil
        try JSONSerialization.data(withJSONObject: settings).write(to: url)
    }

    private func expectKiloBackInICloud(_ r: Sync3Rig, _ what: String) {
        expectProbe(r.settingsText.contains("kilo") && r.p.a.commands.contains("kilo"), "\(what): kilo is in iCloud and on A (\(r.p.report))")
    }

    @Test func anAdditionGoesUpAgainAfterTheFolderWentBack() throws {
        var r = try Sync3Rig("q079-sync4-folder-back")
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        try r.restore("one")
        let run = r.p.a.sync(at: pt(17))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its unchanged list back up (\(run.uploaded))")
        expectKiloBackInICloud(r, "after the folder went back one upload")
    }

    @Test func aListGoesUpAgainAfterICloudLostItsKey() throws {
        let r = try Sync3Rig("q079-sync4-key-lost")
        try r.deltaTakenByB()
        try r.aAdds("kilo", edit: 14, sync: 15)
        try loseCommandsKeyInTheDrive(r)
        let run = r.p.a.sync(at: pt(17))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its unchanged list back up (\(run.uploaded))")
        expectKiloBackInICloud(r, "after iCloud lost the key")
    }

    @Test func anAdditionGoesUpEveryTimeTheFolderGoesBack() throws {
        var r = try Sync3Rig("q079-sync4-twice")
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        for minute in [17.0, 19.0] {
            try r.restore("one")
            let run = r.p.a.sync(at: pt(minute))
            try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run at \(minute) put its list up again (\(run.uploaded))")
        }
        expectKiloBackInICloud(r, "after the folder went back twice")
    }

    private func removalAfterFourUploads(_ name: String, reUploadLatest: Bool) throws -> Sync3Rig {
        var r = try Sync3Rig(name)
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        try r.aAdds("lima", edit: 16, sync: 17)
        r.snapshot("three")
        try r.aAdds("mike", edit: 18, sync: 19)
        if reUploadLatest {
            try r.restore("three")
            let run = r.p.a.sync(at: pt(20))
            try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its unchanged list back up (\(run.uploaded))")
        }
        try r.restore("one")
        try r.bRemoves("delta", edit: 21, sync: 22)
        r.abab(from: 23)
        r.abab(from: 27)
        return r
    }

    @Test func aReUploadDoesNotMakeTheOtherMacsRemovalComeBack() throws {
        let r = try removalAfterFourUploads("q079-sync4-removal", reUploadLatest: true)
        expectProbe(r.p.neither("delta"), "delta, which B removed on a view of A's first upload, is on neither Mac (\(r.p.report))")
        r.expectBoth(["kilo", "lima", "mike", "alpha", "beta", "gamma"], "(A's uploads, B's write replaced them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        r.expectQuiet(from: 31)
    }

    @Test func theSameFourUploadsWithoutAReUploadKeepTheOtherMacsRemoval() throws {
        let r = try removalAfterFourUploads("q079-sync4-removal-control", reUploadLatest: false)
        expectProbe(r.p.neither("delta"), "delta is on neither Mac (\(r.p.report))")
        r.expectBoth(["kilo", "lima", "mike", "alpha", "beta", "gamma"], "(A's uploads, B's write replaced them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        r.expectQuiet(from: 31)
    }
}
