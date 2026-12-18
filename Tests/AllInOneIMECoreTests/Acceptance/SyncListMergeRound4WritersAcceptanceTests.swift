import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 4 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of MicroZ-LLC/AllInOneIME-Core#11 at 83c8689, findings 1, 2 and 6: the writers of config.json. Written by an
// independent test author; the implementer may not edit them.
//
// Since this PR every writer of config.json applies a synced list as its difference (`AIConfig.merged` →
// `ICloudSync.listMerged`): what another writer put in the file meanwhile stays. Three ways that goes wrong:
//
// Finding 1, "a stale Settings save can let an unapproved synced command run" (`AIConfig.writing`). Settings reads the
// file to change a command awaiting confirmation (`SettingsStore.deleteCommand`, `saveCommand`, `allowCommand`: each
// reads first, `refresh`, then saves, on the main thread); a run writes between that read and the save (the app's sync
// queue writes config.json under `AIConfig.fileLock`, which the actions don't hold from their read to their save),
// bringing another Mac's command, marked (`unconfirmedCommands`, decision 26). The save merges the commands item by item
// (the run's command stays) but writes the marks whole (`unconfirmedCommands` is no synced list and no object: `merged`
// returns the save's marks), so the new command's mark goes and its program runs here, never approved. Before this PR
// the save put both keys back whole: the command went with its mark.
// Decided (the review's words): the command and confirmation changes are applied together, under the config lock, by
// the writer: a mark the save didn't take away (a program it didn't approve) stays, as any field another writer wrote
// meanwhile does (`AIConfig.writing`: "`old` is the config the writer last read or wrote"). The tests drive Settings' real
// actions with the run's write between the action's read and its save (`probeRunBetweenTheReadAndTheSave`), on the
// action's thread: a fix that only holds the lock in the actions doesn't make them pass; the save's writer must.
//
// Finding 2, "the first learned word can disappear when a local addition meets sync" (`ICloudSync.writeConfig`,
// `keepingChanges`). An empty `englishWords` (and `addedEnglishWords`, `removedCandidates`) is left out of config.json
// (`Config.encode`). A run reads the file without one, takes another Mac's first word, and a word is learned here before
// the run writes (`EnglishWords.learn`, under the lock, between the run's read and its write). The merge has no list to
// start from (`listMerged` returns nil for a missing `old`), so the run's word isn't written; the read-back still records
// iCloud's list as taken (`savedRecord`), so the next run takes its absence for this Mac's removal, and it is gone from
// every Mac.
// Decided (the review's words): a list left out of the file is an empty list in the writers' merges; a snapshot is
// recorded as taken only once it is in the file.
//
// Finding 6, "merging two valid output language lists can write an unsyncable list" (`AIConfig.writing`, and the run's
// `writeConfig`). Four output languages; sync brings a fifth (another Mac's) and Settings saves a different fifth from
// the four it read. The merge writes six; config.json keeps them (`Config.load` doesn't cap them), the next run puts all
// six up, and every other Mac refuses them (`ICloudSync.problem`: 1…5): the Macs never agree again.
// Decided (the review's words): the writer path keeps the limit, with the run's own policy for lists merged too long
// (`ICloudSyncEngine.run`: "the newer whole, as before"): Settings' save, the newer change, is the list written.
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`), round 3's (`ConfirmationPair`, `SaveMoment`,
// `ProbeMac.sync(at:saving:_:)`, `saveInSettings`). Settings is a `SettingsStore` on the Mac's config.json, as the window
// holds it. Nothing here touches iCloud, the user's config or the network.

extension SyncedListKey {
    /// `list` with no items to start with (`SyncedPair(_:_:stampedEdit: false)`: both Macs joined with it empty).
    static func empty(_ list: SyncedListKey) -> SyncedListKey {
        SyncedListKey(key: list.key, start: [], x: list.x, y: list.y, gone: list.gone, prepare: list.prepare, items: list.items,
                      add: list.add, remove: list.remove)
    }

    /// The lists config.json leaves out while they are empty (`Config.encode`).
    static let leftOutWhenEmpty: [SyncedListKey] = [empty(englishWords), empty(addedEnglishWords), empty(removedCandidates)]

    /// Four output languages, one short of the limit (`AIConfig.maxOutputLanguages`); A adds `ja`, Settings on B `fr`.
    static let fourOutputLanguages = SyncedListKey(
        key: "outputLanguages", start: ["en", "zh", "ko", "de"], x: "ja", y: "fr", gone: "zh",
        prepare: outputLanguages.prepare, items: outputLanguages.items, add: outputLanguages.add, remove: outputLanguages.remove)
}

extension ProbeMac {
    /// config.json's text.
    var configText: String { (try? String(contentsOf: engine.configURL, encoding: .utf8)) ?? "<none>" }
}

/// A Settings action on `store` (one that reads config.json, changes the store's config, then saves) with `run` (a sync
/// run that writes config.json) made between its read and its save, as the app's sync queue can while Settings acts on
/// the main thread: `run` goes, on the action's thread, when the action first changes the store's config
/// (`SettingsStore.observe`), before it saves. So the action's save is made from a copy older than the file (the run's
/// write in it): what is tested is that save's writer (`AIConfig.writing`), whatever lock the action takes. Whether the
/// run went between (else it went after the action: the action changed nothing).
@discardableResult
func probeRunBetweenTheReadAndTheSave(of action: (SettingsStore) -> Void, on store: SettingsStore, _ run: @escaping () -> Void) -> Bool {
    var fired = false
    let token = store.observe { change in
        guard change.contains(.config), !fired else { return }
        fired = true
        run()
    }
    action(store)
    token.cancel()
    if !fired { run() }
    return fired
}

/// How Settings' fifth output language meets the run's.
enum LanguageSave: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// Settings, open on the four it read before the run, adds `fr` after the run wrote `ja` (`SettingsStore.save`).
    case settingsFromAnEarlierCopy
    /// Settings adds `fr` on the file as it is, between the run's read and its write (`ICloudSync.writeConfig`).
    case settingsDuringTheRun

    var testDescription: String { rawValue }
}

@Suite(.serialized)
struct SyncListMergeRound4WritersAcceptanceTests {
    // MARK: - Finding 1: a run's write between a Settings action's read and its save, and the marks

    /// A adds `gh`, a program B never ran, and syncs; on B, Settings' `action` reads the file and changes `jira`; B's run
    /// brings `gh`, marked, and writes before the action saves; the action saves. B's run at `pt(11)`.
    static func commandActionMeetsARun(_ action: CommandAction, _ name: String) throws -> ConfirmationPair {
        let p = try ConfirmationPair(name)
        p.aChanges { $0.append(ConfirmationPair.command("gh", ConfirmationPair.gh)) }
        let store = SettingsStore(configURL: p.b.engine.configURL)
        let between = probeRunBetweenTheReadAndTheSave(of: { action.perform(on: $0) }, on: store) { p.b.sync(at: pt(11)) }
        probeTouch(p.b.engine.configURL, pt(11.5))
        try #require(between, "setup: B's run went between \(action)'s read and its save")
        try #require(store.saveError == nil && action.held(on: p.b), "setup: Settings' save is in B's file (\(p.b.commands))")
        return p
    }

    /// The `suggestions` commands that run on B after `action` (A changed nothing of B's `notes` here).
    static func runs(after action: CommandAction) -> [String] { Set(action.runs).union(["notes"]).sorted() }

    /// The review's case (Delete), and the other actions that take `jira`'s mark away (an edit, which confirms what it
    /// saves; Allow). Today the action's save writes its marks whole over the run's: `gh` loses its mark and runs on B.
    @Test(arguments: [CommandAction.deleteJira, .editJirasSummary, .editJirasProgram, .allowJira])
    func aCommandFromAnotherMacStillAwaitsConfirmationWhenItArrivesDuringASettingsAction(_ action: CommandAction) throws {
        let p = try Self.commandActionMeetsARun(action, "r4-action-\(action)")
        let who = "\(action), the run's write between its read and its save"
        let gh = try #require(p.b.command("gh"), "\(who): gh, which Settings never touched, is on B: \(p.b.commands)")
        let marks = p.b.config.unconfirmedCommands.map(\.name)
        expectProbe(p.b.config.awaitsConfirmation(gh), "\(who): gh, with a program B never approved, awaits confirmation on B (marks: \(marks))")
        let want = Self.runs(after: action)
        expectProbe(p.b.runs == want, "\(who): runs on B \(p.b.runs), want \(want) (gh never)")
        p.settle(from: 12)
        expectProbe(!p.b.runs.contains("gh") && p.b.runs == want, "\(who), after more runs: runs on B \(p.b.runs), want \(want)")
    }

    /// Must not change (passes today): an action that leaves the marks as they were (Settings adds B's own `wiki`) keeps
    /// the run's mark of `gh`, and `wiki` runs.
    @Test func aSettingsActionThatTouchesNoMarkKeepsTheRunsMarks() throws {
        let p = try Self.commandActionMeetsARun(.addWiki, "r4-action-wiki")
        let want = Self.runs(after: .addWiki)
        expectProbe(p.b.command("gh") != nil && p.b.runs == want, "gh awaits confirmation, wiki runs (runs: \(p.b.runs), want \(want))")
    }

    // MARK: - Finding 2: a list config.json leaves out while empty

    /// The review's case: neither Mac has an English word (none in config.json); A learns `Plontik` and syncs; B's run
    /// brings it while B learns `Grevzan` between the run's read and its write. Today the run doesn't write `Plontik`,
    /// records it as taken anyway, and B's next run removes it from iCloud: only `Grevzan` is left, on both Macs.
    @Test func aWordLearnedDuringTheRunThatBringsAnotherMacsFirstWordKeepsBoth() throws {
        let list = SyncedListKey.empty(.englishWords)
        let p = SyncedPair(list, "r4-firstWord", stampedEdit: false)
        try #require(p.items(p.a).isEmpty && p.items(p.b).isEmpty && !p.b.configText.contains("\"englishWords\""),
                     "setup: no English word on either Mac, none in B's config.json: \(p.report)")
        try EnglishWords.learn("Plontik", at: p.a.engine.configURL)
        probeTouch(p.a.engine.configURL, pt(10))
        p.a.sync(at: pt(10))
        let url = p.b.engine.configURL
        let run = try p.b.sync(at: pt(11), saving: { try EnglishWords.learn("Grevzan", at: url) }, .beforeTheRunsWrite)
        try #require(run.saved && p.has("Grevzan", on: p.b), "setup: B learned Grevzan during the run: \(p.report)")
        expectProbe(p.has("Plontik", on: p.b), "after B's run: A's Plontik is in B's file with B's Grevzan (\(p.report))")
        p.settle(from: 12)
        expectProbe(p.both("Plontik") && p.both("Grevzan"), "after more runs: both words on both Macs (\(p.report))")
    }

    /// The same for each list config.json leaves out while empty, with Settings' save during the run (the words offered,
    /// those added, the candidates removed): A's first item and B's both stay.
    @Test(arguments: SyncedListKey.leftOutWhenEmpty)
    func theFirstItemSavedDuringARunThatBringsAnotherMacsFirstItemKeepsBoth(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "r4-firstItem", stampedEdit: false)
        try #require(p.items(p.a).isEmpty && p.items(p.b).isEmpty && !p.b.configText.contains("\"\(list.key)\""),
                     "setup: \(list.key) empty on both Macs, not in B's config.json: \(p.report)")
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        let saved = try p.b.sync(at: pt(11), saving: { try p.b.saveInSettings { list.add(&$0, list.y) } }, .beforeTheRunsWrite).saved
        try #require(saved && p.has(list.y, on: p.b), "setup: Settings saved \(list.y) on B during the run: \(p.report)")
        expectProbe(p.has(list.x, on: p.b), "\(list.key), after B's run: A's \(list.x) is in B's file with \(list.y) (\(p.report))")
        p.settle(from: 12)
        expectProbe(p.both(list.x) && p.both(list.y), "\(list.key), after more runs: both items on both Macs (\(p.report))")
    }

    /// Must not change (passes today): with words in the list already, a word learned during the run that brings another
    /// Mac's word keeps both.
    @Test func aWordLearnedDuringARunKeepsBothWhenTheListIsntEmpty() throws {
        let p = SyncedPair(.englishWords, "r4-wordNotFirst")
        try #require(p.ready, "setup: \(p.report)")
        try EnglishWords.learn("Plontik", at: p.a.engine.configURL)
        probeTouch(p.a.engine.configURL, pt(10))
        p.a.sync(at: pt(10))
        let url = p.b.engine.configURL
        let run = try p.b.sync(at: pt(11), saving: { try EnglishWords.learn("Grevzan", at: url) }, .beforeTheRunsWrite)
        try #require(run.saved, "setup: \(p.report)")
        p.settle(from: 12)
        expectProbe(p.both("Plontik") && p.both("Grevzan"), "both words on both Macs (\(p.report))")
    }

    // MARK: - Finding 6: the output languages' limit on the writer path

    /// The review's case (Settings from an earlier copy), and the run's write over Settings' save during it: A adds `ja`
    /// (five) and syncs; B's file gets `ja` and Settings' `fr` from the four. Today B's file holds six, they go up, and A
    /// refuses them: the Macs never agree again.
    @Test(arguments: LanguageSave.allCases)
    func twoFifthOutputLanguagesNeverMakeSix(_ save: LanguageSave) throws {
        let list = SyncedListKey.fourOutputLanguages
        let p = SyncedPair(list, "r4-six-\(save)")
        try #require(p.items(p.a) == list.start && p.items(p.b) == list.start, "setup: four on both Macs: \(p.report)")
        let store = SettingsStore(configURL: p.b.engine.configURL)  // open on B: the four
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        switch save {
        case .settingsFromAnEarlierCopy:
            p.b.sync(at: pt(11))
            try #require(p.has(list.x, on: p.b), "setup: B's run brought ja: \(p.report)")
            store.addOutputLanguage(OutputLanguage(list.y))
            store.save()
            probeTouch(p.b.engine.configURL, pt(11.5))
        case .settingsDuringTheRun:
            let saved = try p.b.sync(at: pt(11), saving: { try p.b.saveInSettings { list.add(&$0, list.y) } }, .beforeTheRunsWrite).saved
            try #require(saved, "setup: Settings saved fr during B's run: \(p.report)")
        }
        let onB = p.items(p.b)
        expectProbe(onB.count <= AIConfig.maxOutputLanguages, "\(save): B's config.json holds \(onB.count) output languages, at most 5: \(onB)")
        expectProbe(onB.contains(list.y), "\(save): Settings' fr, the newer change, is on B: \(onB)")
        p.settle(from: 12)
        let reports = [p.a.sync(at: pt(20)), p.b.sync(at: pt(21))]
        let refused = reports.compactMap { $0.refused["outputLanguages"] }
        expectProbe(refused.isEmpty, "\(save): no Mac refuses the other's output languages (refused: \(refused); \(p.report))")
        expectProbe(p.items(p.a) == p.items(p.b) && p.items(p.a).count <= AIConfig.maxOutputLanguages && p.has(list.y, on: p.a),
                    "\(save): both Macs agree on at most five, fr among them (\(p.report))")
    }

    /// Must not change (passes today): within the limit, both Macs' languages are kept (three, A adds `ja`, Settings on
    /// B `fr` from the three it read).
    @Test func twoOutputLanguagesAddedWithinTheLimitAreBothKept() throws {
        let list = SyncedListKey.outputLanguages
        let p = SyncedPair(list, "r4-five")
        try #require(p.items(p.a) == list.start && p.items(p.b) == list.start, "setup: \(p.report)")
        let store = SettingsStore(configURL: p.b.engine.configURL)
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        store.addOutputLanguage(OutputLanguage(list.y))
        store.save()
        probeTouch(p.b.engine.configURL, pt(11.5))
        p.settle(from: 12)
        expectProbe(p.both(list.x) && p.both(list.y) && p.items(p.a) == p.items(p.b), "ja and fr on both Macs (\(p.report))")
    }
}
