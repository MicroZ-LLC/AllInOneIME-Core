import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSyncItemTimesAcceptanceTests {
    static func prompt(_ name: String, _ mac: ProbeMac) -> String? {
        mac.config.customCommands.first { $0.name == name }?.prompt
    }

    static func settingsText(_ drive: URL) -> String {
        (try? String(contentsOf: drive.appendingPathComponent("AllInOneIME/settings.json"), encoding: .utf8)) ?? "<none>"
    }

    @Test func aMergeThatYieldsICloudsOwnListStillPublishesTheNewerItemTime() throws {
        let p = SyncedPair(.commands, "q079-item-times")
        try #require(p.ready, "setup: \(p.report)")
        let c = ProbeMac("q079-item-times-C", in: p.world, drive: p.drive) { $0.customCommands = ["alpha", "beta", "gamma"].map(probeCommand) }
        c.sync(at: pt(7)); p.a.sync(at: pt(7.5)); c.sync(at: pt(8)); p.b.sync(at: pt(8.5))
        try #require(Set(c.commands) == ["alpha", "beta", "gamma"], "setup: C joined (\(c.commands))")
        p.a.edit(at: pt(10)) { config in
            SyncListMergeItemAcceptanceTests.edit("alpha", "P")(&config)
            config.customCommands.append(probeCommand("delta"))
        }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(12), SyncListMergeItemAcceptanceTests.edit("alpha", "P"))
        c.edit(at: pt(11), SyncListMergeItemAcceptanceTests.edit("alpha", "Q"))
        p.b.sync(at: pt(12.5))
        try #require(p.has("delta", on: p.b) && Self.prompt("alpha", p.b) == "P", "setup: B's run took delta and keeps P (\(p.report))")
        c.sync(at: pt(13))
        for i in 0..<3 {
            let m = Double(14 + 3 * i)
            p.a.sync(at: pt(m)); p.b.sync(at: pt(m + 1)); c.sync(at: pt(m + 2))
        }
        let seen = [p.a, p.b, c].map { "\($0.name.suffix(1)): \(Self.prompt("alpha", $0) ?? "-")" }.joined(separator: ", ")
        expectProbe([p.a, p.b, c].allSatisfy { Self.prompt("alpha", $0) == "P" }, "alpha is P on every Mac, B's 12 the newest edit (\(seen))")
        expectProbe([p.a, p.b, c].allSatisfy { $0.commands.contains("delta") }, "A's unrelated delta on every Mac")
    }

    @Test func hiddenWordsAndTheirTimesStayOutOfSettingsWhileTheirSyncIsOff() throws {
        let w = ProbeWorld()
        let drive = w.drive("q079-privacy-off")
        let mac = ProbeMac("q079-privacy-off-A", in: w, drive: drive) {
            $0.customCommands = [probeCommand("alpha")]
            $0.redaction.customWords = ["Zeppelin"]
        }
        try #require(!mac.config.iCloudSync.hiddenWords, "setup: the hidden words' sync is off by default")
        mac.sync(at: pt(1))
        mac.edit(at: pt(2)) { $0.redaction.customWords.append("Quasar"); $0.customCommands.append(probeCommand("beta")) }
        mac.sync(at: pt(2))
        mac.edit(at: pt(3)) { $0.redaction.customWords.append("Nebula"); $0.customCommands.append(probeCommand("gamma")) }
        mac.sync(at: pt(3))
        let text = Self.settingsText(drive)
        try #require(text.contains("gamma") && text.contains("itemsModified"), "setup: settings.json was written, commands with their item times")
        for word in ["zeppelin", "quasar", "nebula"] {
            expectProbe(!text.lowercased().contains(word), "no hidden word (\(word)) in settings.json while the sync is off")
        }
        expectProbe(!text.contains(ICloudSync.hiddenWordsKey), "no entry for the hidden words while the sync is off")
    }

    @Test func hiddenWordsAndTheirTimesGoUpWhenTheirSyncIsOn() throws {
        let w = ProbeWorld()
        let drive = w.drive("q079-privacy-on")
        let mac = ProbeMac("q079-privacy-on-A", in: w, drive: drive) {
            $0.iCloudSync.hiddenWords = true
            $0.redaction.customWords = ["Zeppelin"]
        }
        mac.sync(at: pt(1))
        mac.edit(at: pt(2)) { $0.redaction.customWords.append("Quasar") }
        mac.sync(at: pt(2))
        mac.edit(at: pt(3)) { $0.redaction.customWords.append("Nebula") }
        mac.sync(at: pt(3))
        let text = Self.settingsText(drive)
        let settings = try ICloudSync.RemoteSettings.parse(Data(text.utf8))
        let entry = try #require(settings.entries[ICloudSync.hiddenWordsKey], "the hidden words' entry is in settings.json (\(text.prefix(300)))")
        expectProbe(entry.value?.strings?.sorted() == ["Nebula", "Quasar", "Zeppelin"], "the words are in the entry (\(entry.value?.strings ?? []))")
        let times = Set(entry.itemTimes?.keys ?? [:].keys)
        expectProbe(entry.itemTimes != nil && times.contains("quasar"), "itemsModified names the words changed earlier (\(times.sorted()))")
    }
}
