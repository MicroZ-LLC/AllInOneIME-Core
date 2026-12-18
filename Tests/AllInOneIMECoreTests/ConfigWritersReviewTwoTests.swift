import Foundation
import Testing
@testable import AllInOneIMECore

// The second review of the settings writers' round trip (PR #22 at f4ff144), written by the test author for the
// implementer (AGENTS.md: a bug is reproduced first, in a test of a separate agent's). `AIConfig.matched`
// (AIConfig+Writing.swift:115-126) pairs each item of the writer's copy of the commands with the file's first item of its
// name that has each of its fields with the same value (`has`: a subset of the file's item). `Config` writes the working
// commands first, then the refused, then the unread, and an entry is refused for a field the working command doesn't
// have ("icon" : 5, not a text): a working "alpha" has every field of its own in a refused "alpha" before it in the file,
// and is paired with that entry. A Delete of either, and a Save of the working one, then land on the other. The cases
// with the refused entry first fail today for that reason; those with the file in `Config`'s order, and the guards at the
// end, pass today and must keep passing. Each test has a config file of its own in a temporary folder
// (`ConfigWritersReviewTests.file`).

struct ConfigWritersReviewTwoTests {
    /// Two commands named "alpha" in config.json: a refused one (its `icon` a number), with every field of the working one
    /// beside it.
    enum Layout: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The reviewer's file: the refused entry first, the working one its name, type and prompt only (as `Config`
        /// writes it: the writer's copy of it, exactly).
        case refusedFirst = "the refused entry first"
        /// The same, each with a field this version doesn't know (the refused one's a number beyond 2^53): the working
        /// entry isn't the writer's copy of it exactly, and the refused one still has each field of that copy.
        case refusedFirstEachWithItsOwn = "the refused entry first, each with a field of its own"
        /// In the order `Config` writes them: the working command first.
        case workingFirst = "the working command first"

        var testDescription: String { rawValue }

        /// The refused entry, as the file has it.
        var refused: String {
            self == .refusedFirst ? #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "icon" : 5 }"#
                : #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "icon" : 5, "futureBig" : 9007199254740993 }"#
        }

        /// The working command, as the file has it.
        var working: String {
            self == .refusedFirst ? #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha" }"#
                : #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "the working one's" }"#
        }

        var text: String {
            #"{ "customCommands" : [ \#((self == .workingFirst ? [working, refused] : [refused, working]).joined(separator: ", ")) ] }"#
        }
    }

    /// Settings on a config file of its own holding `layout`: the working "alpha" read, the other refused for its icon.
    static func store(_ layout: Layout) throws -> (SettingsStore, URL, CustomCommand.Refused) {
        let url = try ConfigWritersReviewTests.file(layout.text)
        let store = SettingsStore(configURL: url)
        try #require(store.config.customCommands.map(\.name) == ["alpha"], "setup: the working alpha is read")
        try #require(store.config.refusedCustomCommands.count == 1, "setup: the other alpha is refused")
        let refused = store.config.refusedCustomCommands[0]
        try #require(refused.reason == .wrongKind(field: "icon", .text), "setup: refused for its icon, \(refused.reason)")
        return (store, url, refused)
    }

    /// The file's commands as Foundation reads them, each compared as a value (`NSDictionary`): whatever the order of
    /// its keys or the spaces between them.
    static func entries(_ url: URL) throws -> [NSDictionary] {
        try ConfigWritersReviewTests.commands(url).map { NSDictionary(dictionary: $0) }
    }

    /// One entry's text as Foundation reads it, with `changes` made to its fields.
    static func object(_ text: String, _ changes: [String: Any] = [:]) throws -> NSDictionary {
        var fields = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], "not a JSON object: \(text)")
        fields.merge(changes) { $1 }
        return NSDictionary(dictionary: fields)
    }

    static func shown(_ url: URL) -> String { ConfigWritersReviewTests.shown(url) }

    /// The prompt an edit gives the working command.
    static let edited = "do alpha briefly"

    /// A Save of the working "alpha".
    enum Edit: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Its prompt changed, through the store's Save of a command (`SettingsStore.saveCommand`). (The editors refuse
        /// the name a refused entry has, `CustomCommand.problem(among:unread:)`, so they reach this with a new name only.)
        case prompt = "its prompt changed"
        /// Settings → AI → AI commands' Save (`SettingsStore.saveAICommand`, the Mac's list's and the settings
        /// document's) with a new name and a new prompt: what the editors let through.
        case renamed = "renamed and its prompt changed in the AI commands list"

        var testDescription: String { rawValue }

        /// The name it has after.
        var name: String { self == .prompt ? "alpha" : "delta" }

        func run(_ store: SettingsStore) throws {
            switch self {
            case .prompt:
                let shown = try #require(store.config.customCommands.first { $0.name == "alpha" })
                var command = shown
                command.prompt = ConfigWritersReviewTwoTests.edited
                #expect(store.saveCommand(command, editing: "alpha", shown: shown))
            case .renamed:
                let row = try #require(store.config.aiCommandRows().first { $0.command?.name == "alpha" })
                #expect(store.saveAICommand(row, name: name, summary: "", prompt: ConfigWritersReviewTwoTests.edited) == nil)
            }
        }
    }
}

extension ConfigWritersReviewTwoTests {
    // MARK: - A working command whose fields a refused entry before it has

    /// (1) Settings → Custom Commands' Delete of the refused "alpha" (`SettingsStore.deleteRefusedCommand`, as
    /// `SettingsService` calls it for the item "refused:0"): the file has the working "alpha" alone, as it had it.
    /// (Fails today with the refused entry first: `matched` pairs the writer's working "alpha", left as it was, with the
    /// refused entry, which has each of its fields, so that entry is written for it; the refused one deleted was paired
    /// with the working entry: the file keeps the refused entry alone, and the working command is gone.)
    @Test(arguments: Layout.allCases)
    func deletingTheRefusedEntryKeepsTheWorkingCommand(_ layout: Layout) throws {
        let (store, url, refused) = try Self.store(layout)
        store.deleteRefusedCommand(refused)
        #expect(store.saveError == nil, "\(store.saveError ?? "")")
        #expect(try Self.entries(url) == [Self.object(layout.working)], "not the working alpha alone:\n\(Self.shown(url))")
        let reread = try Config.load(from: url)
        #expect(reread.refusedCustomCommands.isEmpty && reread.customCommands.map(\.prompt) == ["do alpha"], "\(Self.shown(url))")
        #expect(store.config.refusedCustomCommands.isEmpty && store.config.customCommands.map(\.name) == ["alpha"],
                "Settings shows the file as the delete left it")
    }

    /// (2) The Delete of the working "alpha" (`SettingsStore.deleteCommand(named:)`, the Commands page's and the AI
    /// commands list's): the file has the refused entry alone, as it had it. (Fails today with the refused entry first:
    /// the refused one, left as it was, is paired with the working entry and written as it: the file keeps the working
    /// command, and the refused entry is gone.)
    @Test(arguments: Layout.allCases)
    func deletingTheWorkingCommandKeepsTheRefusedEntry(_ layout: Layout) throws {
        let (store, url, refused) = try Self.store(layout)
        store.deleteCommand(named: "alpha")
        #expect(store.saveError == nil, "\(store.saveError ?? "")")
        #expect(try Self.entries(url) == [Self.object(layout.refused)], "not the refused entry alone:\n\(Self.shown(url))")
        let reread = try Config.load(from: url)
        #expect(reread.customCommands.isEmpty && reread.refusedCustomCommands == [refused], "\(Self.shown(url))")
        if layout.refused.contains("futureBig") {
            #expect(Self.shown(url).contains("9007199254740993"), "not the refused entry's number as the file wrote it:\n\(Self.shown(url))")
        }
    }

    /// (3) A Save of the working "alpha" (`Edit`): the working entry has the new prompt (and name), with its field this
    /// version doesn't know; the refused entry is as the file had it, each field and value, its number's digits too.
    /// (Fails today with the refused entry first: the working command's change is merged over the refused entry, which
    /// then has the new prompt (and name) and is still refused for its icon; the working entry is written as the refused
    /// one left as it was, so it keeps "do alpha" (and "alpha"): the edit is lost.)
    @Test(arguments: Layout.allCases, Edit.allCases)
    func savingTheWorkingCommandChangesItAlone(_ layout: Layout, _ edit: Edit) throws {
        let (store, url, refused) = try Self.store(layout)
        try edit.run(store)
        #expect(store.saveError == nil, "\(store.saveError ?? "")")
        let entries = try Self.entries(url)
        let (working, left) = try (Self.object(layout.working, ["name": edit.name, "prompt": Self.edited]), Self.object(layout.refused))
        #expect(entries.count == 2 && entries.contains(working), "the working entry isn't the edited one:\n\(Self.shown(url))")
        #expect(entries.contains(left), "the refused entry was changed:\n\(Self.shown(url))")
        let reread = try Config.load(from: url)
        #expect(reread.customCommands.map(\.name) == [edit.name] && reread.customCommands.first?.prompt == Self.edited,
                "the edit is lost:\n\(Self.shown(url))")
        #expect(reread.refusedCustomCommands == [refused], "\(Self.shown(url))")
        if layout.refused.contains("futureBig") {
            #expect(Self.shown(url).contains("9007199254740993"), "not the refused entry's number as the file wrote it:\n\(Self.shown(url))")
        }
    }
}

extension ConfigWritersReviewTwoTests {
    // MARK: - What the fix must keep (each passes today)

    /// A working command's fields this version doesn't know stay through a Save of it (`Edit`: its prompt changed, or
    /// renamed in the AI commands list), with no refused entry about; another command left as it was keeps its own.
    @Test(arguments: Edit.allCases)
    func aSavedCommandKeepsItsOwnFields(_ edit: Edit) throws {
        let alpha = #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "alpha's own", "futureBig" : 9007199254740993 }"#
        let beta = #"{ "name" : "beta", "type" : "prompt", "prompt" : "do beta", "futureField" : "beta's own" }"#
        let url = try ConfigWritersReviewTests.file(#"{ "customCommands" : [ \#(alpha), \#(beta) ] }"#)
        let store = SettingsStore(configURL: url)
        try edit.run(store)
        #expect(store.saveError == nil, "\(store.saveError ?? "")")
        #expect(try Self.entries(url) == [Self.object(alpha, ["name": edit.name, "prompt": Self.edited]), Self.object(beta)],
                "\(Self.shown(url))")
        #expect(Self.shown(url).contains("9007199254740993"), "alpha's number rounded:\n\(Self.shown(url))")
    }

    /// Of two working commands of one name (a config edited by hand), each with a field of its own, the one a Delete or a
    /// Save was opened on (`shown`) is the one deleted or changed, wherever it is; the other stays as the file had it.
    @Test(arguments: [0, 1])
    func ofTwoCommandsOfOneNameTheOneShownIsTheOneDeletedOrSaved(_ index: Int) throws {
        let both = [#"{ "name" : "alpha", "type" : "prompt", "prompt" : "the first", "futureField" : "the first's" }"#,
                    #"{ "name" : "alpha", "type" : "prompt", "prompt" : "the second", "futureField" : "the second's" }"#]
        let text = #"{ "customCommands" : [ \#(both.joined(separator: ", ")) ] }"#

        let deleted = try ConfigWritersReviewTests.file(text)
        var store = SettingsStore(configURL: deleted)
        try #require(store.config.customCommands.map(\.prompt) == ["the first", "the second"], "setup: both are read")
        store.deleteCommand(named: "alpha", shown: store.config.customCommands[index])
        #expect(store.saveError == nil, "\(store.saveError ?? "")")
        #expect(try Self.entries(deleted) == [Self.object(both[1 - index])], "\(Self.shown(deleted))")

        let saved = try ConfigWritersReviewTests.file(text)
        store = SettingsStore(configURL: saved)
        try #require(store.config.customCommands.count == 2, "setup: both are read")
        let shown = store.config.customCommands[index]
        var command = shown
        command.prompt = Self.edited
        #expect(store.saveCommand(command, editing: "alpha", shown: shown))
        var expected = try both.map { try Self.object($0) }
        expected[index] = try Self.object(both[index], ["prompt": Self.edited])
        #expect(try Self.entries(saved) == expected, "\(Self.shown(saved))")
    }
}
