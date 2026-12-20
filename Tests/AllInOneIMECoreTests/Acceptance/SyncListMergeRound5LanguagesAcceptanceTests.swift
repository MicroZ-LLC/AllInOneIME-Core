import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct LanguageList: Sendable, CustomTestStringConvertible {
    let list: SyncedListKey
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

enum StaleLanguageEdit: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case adds
    case removes

    var testDescription: String { rawValue }

    func make(_ languages: LanguageList, on store: SettingsStore, start: [String]) {
        switch self {
        case .adds: languages.add(store, languages.list.x)
        case .removes: languages.remove(store, start[2])
        }
    }

    func held(in items: [String], _ languages: LanguageList, start: [String]) -> Bool {
        switch self {
        case .adds: items.contains(languages.list.x)
        case .removes: !items.contains(start[2])
        }
    }
}

@Suite(.serialized)
struct SyncListMergeRound5LanguagesAcceptanceTests {
    @Test(arguments: LanguageList.all, StaleLanguageEdit.allCases)
    func aWriteFromAnOlderCopyKeepsTheLanguageAnotherWriterPutFirst(_ languages: LanguageList, _ edit: StaleLanguageEdit) throws {
        let list = languages.list
        let old = list.config(with: list.start)
        let start = list.items(old)
        try #require(start.count == 3, "setup: three languages, \(start)")
        let url = try SyncListFile.make(old)
        var reordered = old
        languages.makeFirst(&reordered, start[1])
        try SyncListFile.write(reordered, from: old, to: url)
        try #require(list.items(try Config.load(from: url)).first == start[1], "setup: \(start[1]) first in the file")
        let copy = try SyncListFile.make(old)
        let shown = SettingsStore(configURL: copy)
        let read = try Config.load(from: copy)
        edit.make(languages, on: shown, start: start)
        try AIConfig.writing(shown.config, from: read, keys: AIConfig.changedKeys(read, shown.config), at: url)
        let now = list.items(try Config.load(from: url))
        expectProbe(now.first == start[1], "\(list.key), the save \(edit): \(start[1]), put first by the other writer, still first: \(now)")
        expectProbe(edit.held(in: now, languages, start: start), "\(list.key): the save's edit (\(edit)) is in the file: \(now)")
    }

    @Test(arguments: LanguageList.all, StaleLanguageEdit.allCases)
    func aStaleSettingsSaveKeepsTheLanguageAnotherMacPutFirst(_ languages: LanguageList, _ edit: StaleLanguageEdit) throws {
        let list = languages.list
        let p = SyncedPair(list, "r5-first-\(list.key)-\(edit)")
        let start = p.items(p.b)
        try #require(p.ready && start.count == 3 && p.items(p.a) == start, "setup: \(p.report)")
        let chosen = start[1]
        let store = SettingsStore(configURL: p.b.engine.configURL)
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
