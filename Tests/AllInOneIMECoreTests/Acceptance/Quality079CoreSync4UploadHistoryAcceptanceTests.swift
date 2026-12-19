import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSync4UploadHistoryAcceptanceTests {
    private func keptStamps(_ mac: ProbeMac) -> [String] {
        (1...ICloudSync.keptUploadCount).compactMap { mac.state.entries[ICloudSync.uploadKey(ICloudSync.commandsKey, $0)] }
            .map { "\($0.stamp.by)@\($0.stamp.modified.timeIntervalSince1970)" }
    }

    private func expectDistinctHistory(_ r: Sync3Rig, _ what: String) {
        let stamps = keptStamps(r.p.a)
        expectProbe(Set(stamps).count == stamps.count, "\(what): A's kept uploads hold no two entries of one stamp (\(stamps))")
    }

    private func loseCommandsKeyInTheDrive(_ r: Sync3Rig) throws {
        let url = r.p.drive.appendingPathComponent("AllInOneIME").appendingPathComponent(ICloudSync.settingsFile)
        var settings = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], "setup: settings.json reads")
        try #require(settings[ICloudSync.commandsKey] != nil, "setup: settings.json holds the list before it is lost")
        settings[ICloudSync.commandsKey] = nil
        try JSONSerialization.data(withJSONObject: settings).write(to: url)
    }

    @Test func aRecordPutBackUpAfterTheFolderWentBackKeepsNoStampTwice() throws {
        var r = try Sync3Rig("q079-sync4-folder-back")
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        try r.restore("one")
        let run = r.p.a.sync(at: pt(17))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its unchanged list back up (\(run.uploaded))")
        expectDistinctHistory(r, "after the folder went back one upload and A put its list up again")
    }

    @Test func aRecordPutBackUpAfterICloudLostTheKeyKeepsNoStampTwice() throws {
        let r = try Sync3Rig("q079-sync4-key-lost")
        try r.deltaTakenByB()
        try r.aAdds("kilo", edit: 14, sync: 15)
        try loseCommandsKeyInTheDrive(r)
        let run = r.p.a.sync(at: pt(17))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its unchanged list back up (\(run.uploaded))")
        expectDistinctHistory(r, "after iCloud lost the key and A put its list up again")
    }

    @Test func aSecondReUploadOfTheSameRecordStillKeepsNoStampTwice() throws {
        var r = try Sync3Rig("q079-sync4-twice")
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        for minute in [17.0, 19.0] {
            try r.restore("one")
            let run = r.p.a.sync(at: pt(minute))
            try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run at \(minute) put its list up again (\(run.uploaded))")
        }
        expectDistinctHistory(r, "after two re-uploads of one record")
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
        expectDistinctHistory(r, "at the end")
        expectProbe(r.p.neither("delta"), "delta, which B removed on a view of A's first upload, is on neither Mac (\(r.p.report); A's kept uploads: \(keptStamps(r.p.a)))")
        r.expectBoth(["kilo", "lima", "mike", "alpha", "beta", "gamma"], "(A's uploads, B's write replaced them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        r.expectQuiet(from: 31)
    }

    @Test func theSameFourUploadsWithoutAReUploadKeepTheOtherMacsRemoval() throws {
        let r = try removalAfterFourUploads("q079-sync4-removal-control", reUploadLatest: false)
        expectDistinctHistory(r, "at the end")
        expectProbe(r.p.neither("delta"), "delta is on neither Mac (\(r.p.report); A's kept uploads: \(keptStamps(r.p.a)))")
        r.expectBoth(["kilo", "lima", "mike", "alpha", "beta", "gamma"], "(A's uploads, B's write replaced them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        r.expectQuiet(from: 31)
    }
}
