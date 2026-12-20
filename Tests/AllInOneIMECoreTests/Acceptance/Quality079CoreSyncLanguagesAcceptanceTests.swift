import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSyncLanguagesAcceptanceTests {
    static let twoLanguages = SyncedListKey(
        key: "inputLanguages", start: ["zh", "fr"], x: "ko", y: "hi", gone: "fr",
        prepare: { $0.inputLanguages = [.chinese, .french]; $0.defaultInput = .chinese },
        items: { $0.inputLanguages.map(\.rawValue) },
        add: { $0.inputLanguages.append(Language(rawValue: $1)!) },
        remove: { c, l in c.inputLanguages.removeAll { $0.rawValue == l } })

    @Test func aStaleSettingsRemovalNeverEmptiesTheInputLanguages() throws {
        let p = SyncedPair(Self.twoLanguages, "q079-lang-settings")
        try #require(p.ready && p.items(p.a) == ["zh", "fr"] && p.items(p.b) == ["zh", "fr"], "setup: \(p.report)")
        let store = SettingsStore(configURL: p.b.engine.configURL)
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
