import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync fix round (reproductions), from the independent review of
// MicroZ-LLC/AllInOneIME-Core#11 at 02fc213, finding "Concurrent removals can reset the input language to English".
// Written by an independent test author; the implementer may not edit them.
//
// `Config.load` turns an empty `inputLanguages` into English, so a merge of two removals that empties the list changes
// the user's input language. Expected: the list never ends up empty; the newer valid (nonempty) list is kept.
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`) and round 4's (a `SettingsStore` open on the Mac's config.json).

@Suite(.serialized)
struct Quality079CoreSyncLanguagesAcceptanceTests {
    /// Chinese and French enabled on both Macs, and nothing else (`prepare` sets exactly these two).
    static let twoLanguages = SyncedListKey(
        key: "inputLanguages", start: ["zh", "fr"], x: "ko", y: "hi", gone: "fr",
        prepare: { $0.inputLanguages = [.chinese, .french]; $0.defaultInput = .chinese },
        items: { $0.inputLanguages.map(\.rawValue) },
        add: { $0.inputLanguages.append(Language(rawValue: $1)!) },
        remove: { c, l in c.inputLanguages.removeAll { $0.rawValue == l } })

    /// The review's case through Settings: another Mac removes zh, A's sync run takes that into config.json ([fr]); a
    /// Settings window opened before it still shows [zh, fr] and removes fr, then saves (`SettingsStore.save`, which
    /// merges its change with what is on disk: `ICloudSync.writersList`). The merge of the two removals is empty and
    /// `Config.load` makes it English. Expected: never empty; the language the sync run left stays.
    @Test func aStaleSettingsRemovalNeverEmptiesTheInputLanguages() throws {
        let p = SyncedPair(Self.twoLanguages, "q079-lang-settings")
        try #require(p.ready && p.items(p.a) == ["zh", "fr"] && p.items(p.b) == ["zh", "fr"], "setup: \(p.report)")
        let store = SettingsStore(configURL: p.b.engine.configURL)  // open on B: zh and fr
        p.a.edit(at: pt(10)) { $0.inputLanguages.removeAll { $0 == .chinese } }
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        try #require(p.items(p.b) == ["fr"], "setup: B's run took A's removal of zh (\(p.report))")
        store.removeInputLanguage(.french)
        store.save()
        probeTouch(p.b.engine.configURL, pt(11.5))
        try #require(store.saveError == nil, "setup: Settings saved (\(store.saveError ?? ""))")
        let onDisk = p.items(p.b)
        expectProbe(onDisk != ["en"], "the input languages did not become English on B: \(onDisk)")
        expectProbe(!onDisk.isEmpty && onDisk.allSatisfy { ["zh", "fr"].contains($0) }, "B keeps one of its languages: \(onDisk)")
        p.settle(from: 12)
        expectProbe(p.items(p.a) == p.items(p.b), "the same languages on both Macs (\(p.report))")
        expectProbe(!p.items(p.a).contains("en") && !p.items(p.b).contains("en"), "never English by a merge of removals (\(p.report))")
    }

    /// The same through sync runs alone (passes today: `ICloudSync.problem` refuses an empty list in `applying`, and `run`
    /// then keeps the newer list whole, so the review's case is only the Settings writer above): A removes zh at 10 and B fr at 10.5, neither having synced; A's run, then B's
    /// merge the two removals. Expected: not empty, not English, the same on both Macs after more runs.
    @Test func twoMacsEachRemovingADifferentOfTwoLanguagesNeverEmptyTheList() throws {
        let p = SyncedPair(Self.twoLanguages, "q079-lang-sync")
        try #require(p.ready && p.items(p.a) == ["zh", "fr"] && p.items(p.b) == ["zh", "fr"], "setup: \(p.report)")
        p.a.edit(at: pt(10)) { $0.inputLanguages.removeAll { $0 == .chinese } }
        p.b.edit(at: pt(10.5)) { $0.inputLanguages.removeAll { $0 == .french } }
        p.a.sync(at: pt(11))
        p.b.sync(at: pt(12))
        p.settle(from: 13)
        expectProbe(!p.items(p.a).contains("en") && !p.items(p.b).contains("en"), "neither Mac is reset to English (\(p.report))")
        expectProbe(p.items(p.a).count == 1 && p.items(p.a) == p.items(p.b), "one language, the newer valid list (B's [zh]), on both Macs (\(p.report))")
    }
}
