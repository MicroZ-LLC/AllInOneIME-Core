import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension SyncedListKey {
    static func empty(_ list: SyncedListKey) -> SyncedListKey {
        SyncedListKey(key: list.key, start: [], x: list.x, y: list.y, gone: list.gone, prepare: list.prepare, items: list.items,
                      add: list.add, remove: list.remove)
    }

    static let leftOutWhenEmpty: [SyncedListKey] = [empty(englishWords), empty(addedEnglishWords), empty(removedCandidates)]

    static let fourOutputLanguages = SyncedListKey(
        key: "outputLanguages", start: ["en", "zh", "ko", "de"], x: "ja", y: "fr", gone: "zh",
        prepare: outputLanguages.prepare, items: outputLanguages.items, add: outputLanguages.add, remove: outputLanguages.remove)
}

extension ProbeMac {
    var configText: String { (try? String(contentsOf: engine.configURL, encoding: .utf8)) ?? "<none>" }
}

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

enum LanguageSave: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case settingsFromAnEarlierCopy
    case settingsDuringTheRun

    var testDescription: String { rawValue }
}

@Suite(.serialized)
struct SyncListMergeRound4WritersAcceptanceTests {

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

    static func runs(after action: CommandAction) -> [String] { Set(action.runs).union(["notes"]).sorted() }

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

    @Test func aSettingsActionThatTouchesNoMarkKeepsTheRunsMarks() throws {
        let p = try Self.commandActionMeetsARun(.addWiki, "r4-action-wiki")
        let want = Self.runs(after: .addWiki)
        expectProbe(p.b.command("gh") != nil && p.b.runs == want, "gh awaits confirmation, wiki runs (runs: \(p.b.runs), want \(want))")
    }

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

    @Test(arguments: LanguageSave.allCases)
    func twoFifthOutputLanguagesNeverMakeSix(_ save: LanguageSave) throws {
        let list = SyncedListKey.fourOutputLanguages
        let p = SyncedPair(list, "r4-six-\(save)")
        try #require(p.items(p.a) == list.start && p.items(p.b) == list.start, "setup: four on both Macs: \(p.report)")
        let store = SettingsStore(configURL: p.b.engine.configURL)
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
