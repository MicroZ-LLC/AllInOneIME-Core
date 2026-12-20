import Foundation
import Testing
@testable import AllInOneIMECore

struct ConfigWritersReviewTwoTests {
    enum Layout: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case refusedFirst = "the refused entry first"
        case refusedFirstEachWithItsOwn = "the refused entry first, each with a field of its own"
        case workingFirst = "the working command first"

        var testDescription: String { rawValue }

        var refused: String {
            self == .refusedFirst ? #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "icon" : 5 }"#
                : #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "icon" : 5, "futureBig" : 9007199254740993 }"#
        }

        var working: String {
            self == .refusedFirst ? #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha" }"#
                : #"{ "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "the working one's" }"#
        }

        var text: String {
            #"{ "customCommands" : [ \#((self == .workingFirst ? [working, refused] : [refused, working]).joined(separator: ", ")) ] }"#
        }
    }

    static func store(_ layout: Layout) throws -> (SettingsStore, URL, CustomCommand.Refused) {
        let url = try ConfigWritersReviewTests.file(layout.text)
        let store = SettingsStore(configURL: url)
        try #require(store.config.customCommands.map(\.name) == ["alpha"], "setup: the working alpha is read")
        try #require(store.config.refusedCustomCommands.count == 1, "setup: the other alpha is refused")
        let refused = store.config.refusedCustomCommands[0]
        try #require(refused.reason == .wrongKind(field: "icon", .text), "setup: refused for its icon, \(refused.reason)")
        return (store, url, refused)
    }

    static func entries(_ url: URL) throws -> [NSDictionary] {
        try ConfigWritersReviewTests.commands(url).map { NSDictionary(dictionary: $0) }
    }

    static func object(_ text: String, _ changes: [String: Any] = [:]) throws -> NSDictionary {
        var fields = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], "not a JSON object: \(text)")
        fields.merge(changes) { $1 }
        return NSDictionary(dictionary: fields)
    }

    static func shown(_ url: URL) -> String { ConfigWritersReviewTests.shown(url) }

    static let edited = "do alpha briefly"

    enum Edit: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case prompt = "its prompt changed"
        case renamed = "renamed and its prompt changed in the AI commands list"

        var testDescription: String { rawValue }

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
