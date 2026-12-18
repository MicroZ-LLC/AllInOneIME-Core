import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 5 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of MicroZ-LLC/AllInOneIME-Core#11 at c0e2a1d, finding "a stale Settings save can undo a synced default-language
// change". Written by an independent test author; the implementer may not edit them.
//
// The first input language is the default (`defaultInput`), the first output language the one in use
// (`outputLanguage`): a writer of config.json sets them from the list it writes (`AIConfig.following`). Settings, open
// on the languages it read ([en, zh, fr], English the default), saves after a sync run put another Mac's choice in the
// file ([zh, en, fr], Chinese the default): its list adds (or removes) one language. `AIConfig.merged` →
// `ICloudSync.listMerged` with `wholeOnReorder` takes a file that holds the copy's items in another order for a reorder
// nobody made (meant for a command this version can't read, which the config puts last when it writes) and writes the
// save's list whole: English is the default again, and goes up to every Mac as this Mac's change.
//
// Decided (the review's words): the shortcut is kept to the normalization it was meant for; a writer that only adds or
// removes languages keeps the order the file has, the one first in it first.
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`, `SyncListFile`) and round 4's (a `SettingsStore` open on the Mac's
// config.json, as the window holds it). Nothing here touches iCloud, the user's config or the network.

/// A language list whose first is the one used: what Settings does to it, and how another Mac makes one first.
struct LanguageList: Sendable, CustomTestStringConvertible {
    let list: SyncedListKey
    /// `code` first (the default input, or the output language in use), as Settings' "make default" does.
    let makeFirst: @Sendable (inout Config, _ code: String) -> Void
    let add: @Sendable (SettingsStore, _ code: String) -> Void
    let remove: @Sendable (SettingsStore, _ code: String) -> Void

    var testDescription: String { list.key }

    static let input = LanguageList(
        list: .inputLanguages,
        makeFirst: { c, code in c.setOrder([Language(rawValue: code)!] + c.inputLanguages.filter { $0.rawValue != code }) },
        add: { $0.addInputLanguage(Language(rawValue: $1)!) }, remove: { $0.removeInputLanguage(Language(rawValue: $1)!) })
    static let output = LanguageList(
        list: .outputLanguages,
        makeFirst: { c, code in c.setOrder([OutputLanguage(code)] + c.outputLanguages.filter { $0.code != code }) },
        add: { $0.addOutputLanguage(OutputLanguage($1)) }, remove: { $0.removeOutputLanguage(OutputLanguage($1)) })

    static let all = [input, output]
}

/// What the stale save changes in the list.
enum StaleLanguageEdit: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// Adds the list's `x` (the input languages' `ko`, the output languages' `ja`).
    case adds
    /// Removes the list's last language (neither the one first before nor the one made first).
    case removes

    var testDescription: String { rawValue }

    /// The edit as Settings makes it on `store`, the list being `start`.
    func make(_ languages: LanguageList, on store: SettingsStore, start: [String]) {
        switch self {
        case .adds: languages.add(store, languages.list.x)
        case .removes: languages.remove(store, start[2])
        }
    }

    /// Whether `items` hold the edit.
    func held(in items: [String], _ languages: LanguageList, start: [String]) -> Bool {
        switch self {
        case .adds: items.contains(languages.list.x)
        case .removes: !items.contains(start[2])
        }
    }
}

@Suite(.serialized)
struct SyncListMergeRound5LanguagesAcceptanceTests {
    /// The review's case, through the writer alone: config.json holds [en, zh, fr] (inputs; outputs [en, zh, ko]),
    /// another writer puts the second first, then a save from the copy read before it adds (or removes) one language.
    /// Today the save's list is written whole and the first language is the copy's again.
    @Test(arguments: LanguageList.all, StaleLanguageEdit.allCases)
    func aWriteFromAnOlderCopyKeepsTheLanguageAnotherWriterPutFirst(_ languages: LanguageList, _ edit: StaleLanguageEdit) throws {
        let list = languages.list
        let old = list.config(with: list.start)
        let start = list.items(old)
        try #require(start.count == 3, "setup: three languages, \(start)")
        let url = try SyncListFile.make(old)
        var reordered = old
        languages.makeFirst(&reordered, start[1])
        try SyncListFile.write(reordered, from: old, to: url)  // a sync run
        try #require(list.items(try Config.load(from: url)).first == start[1], "setup: \(start[1]) first in the file")
        // What Settings showed (the file before the other writer's write), edited as Settings edits it, saved into the file.
        let copy = try SyncListFile.make(old)
        let shown = SettingsStore(configURL: copy)
        let read = try Config.load(from: copy)
        edit.make(languages, on: shown, start: start)
        try AIConfig.writing(shown.config, from: read, keys: AIConfig.changedKeys(read, shown.config), at: url)
        let now = list.items(try Config.load(from: url))
        expectProbe(now.first == start[1], "\(list.key), the save \(edit): \(start[1]), put first by the other writer, still first: \(now)")
        expectProbe(edit.held(in: now, languages, start: start), "\(list.key): the save's edit (\(edit)) is in the file: \(now)")
    }

    /// The review's case on two Macs: A makes the second language the first (the default input, or the output language
    /// in use) and syncs at 10; Settings is open on B; B's run at 11 brings A's choice; Settings, from what it showed,
    /// adds (or removes) one language and saves. Today B's first language is the old one again, and after more runs on
    /// both Macs.
    @Test(arguments: LanguageList.all, StaleLanguageEdit.allCases)
    func aStaleSettingsSaveKeepsTheLanguageAnotherMacPutFirst(_ languages: LanguageList, _ edit: StaleLanguageEdit) throws {
        let list = languages.list
        let p = SyncedPair(list, "r5-first-\(list.key)-\(edit)")
        let start = p.items(p.b)
        try #require(p.ready && start.count == 3 && p.items(p.a) == start, "setup: \(p.report)")
        let chosen = start[1]
        let store = SettingsStore(configURL: p.b.engine.configURL)  // open on B: `start`, its first the first
        p.a.edit(at: pt(10)) { languages.makeFirst(&$0, chosen) }
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        try #require(p.items(p.b).first == chosen, "setup: B's run brought A's \(chosen) first: \(p.report)")
        edit.make(languages, on: store, start: start)
        store.save()
        probeTouch(p.b.engine.configURL, pt(11.5))
        try #require(store.saveError == nil, "setup: Settings saved (\(store.saveError ?? ""))")
        let who = "\(list.key), A put \(chosen) first, Settings on B \(edit) from what it showed"
        expectProbe(p.items(p.b).first == chosen, "\(who): \(chosen) still first on B (\(p.report))")
        expectProbe(edit.held(in: p.items(p.b), languages, start: start), "\(who): Settings' edit on B (\(p.report))")
        p.settle(from: 12)
        expectProbe(p.items(p.a).first == chosen && p.items(p.b).first == chosen, "\(who), after more runs: \(chosen) first on both Macs (\(p.report))")
        expectProbe(edit.held(in: p.items(p.a), languages, start: start) && edit.held(in: p.items(p.b), languages, start: start),
                    "\(who), after more runs: Settings' edit on both Macs (\(p.report))")
    }
}
