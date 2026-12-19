import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync fix round (reproductions), from the independent review of
// MicroZ-LLC/AllInOneIME-Core#11 at 02fc213: the finding "A merge discards newer item timestamps when the list contents
// match iCloud", and the privacy check of the per-item edit times (the maintainer decided they may go to the user's own
// iCloud; the test proves they go only with the category that carries the items). Written by an independent test author;
// the implementer may not edit them.
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`). Nothing here touches iCloud, the user's config or the network.

@Suite(.serialized)
struct Quality079CoreSyncItemTimesAcceptanceTests {
    static func prompt(_ name: String, _ mac: ProbeMac) -> String? {
        mac.config.customCommands.first { $0.name == name }?.prompt
    }

    static func settingsText(_ drive: URL) -> String {
        (try? String(contentsOf: drive.appendingPathComponent("AllInOneIME/settings.json"), encoding: .utf8)) ?? "<none>"
    }

    // MARK: - 3. A merge that yields iCloud's own list keeps the newer item time

    /// Three Macs hold alpha, beta, gamma. A sets alpha's prompt to P at 10 and adds delta (an unrelated addition), and
    /// puts both up; iCloud dates alpha at 10. B, which has not synced since, sets alpha's prompt to P too, at 12, and
    /// syncs: its merge is the list iCloud already holds (B's change is the same prompt), so `Plan.mergeList` takes
    /// iCloud's entry as it is and B's newer item time is discarded: iCloud still dates alpha at 10. C, which made a
    /// conflicting edit of alpha ("Q") at 11, syncs next: its 11 beats iCloud's 10, though the newest edit (B's, 12)
    /// said P. Expected: alpha is P on every Mac after more runs.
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

    // MARK: - 5. Per-item times go to iCloud only with the category that carries the items

    /// With "Hidden words and recent questions" off, settings.json holds no hidden word and no per-item time keyed by one,
    /// though the hidden words change on this Mac between two runs and the file is written meanwhile (a command goes
    /// up in each run). Passes today.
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

    /// The same two changes with the category on: the entry for the hidden words is there, with `itemsModified` naming the
    /// word changed earlier (the keys are the words, lower-cased). Passes today.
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
