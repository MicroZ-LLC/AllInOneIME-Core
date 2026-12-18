import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// The review of the settings writers' round trip (PR #22 at 2f7657a; here merged with the decoder fuzz fixes, #21, at
// 2e5e855): each blocking finding as the smallest file and writer that show it, through the writer's public entry point,
// written by the test author for the implementer (AGENTS.md rules 11, 19 and 20). R1, R2, R3 and R5 fail today, each
// for the reason the review gives. R4 (a UTF-16 file can't be saved) is fixed by the merge of #21: its test passes and
// guards it. Each test has a config file of its own in a temporary folder.

struct ConfigWritersReviewTests {
    /// A config file of its own holding `data`.
    static func file(_ data: Data) throws -> URL {
        let folder = TestScratch.temporary("config-writers-review-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try data.write(to: url)
        return url
    }

    static func file(_ text: String) throws -> URL { try file(Data(text.utf8)) }

    /// The file's JSON as Foundation reads it.
    static func json(_ url: URL) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], "not a JSON object: \(shown(url))")
    }

    /// The file's custom commands, as the file has them.
    static func commands(_ url: URL) throws -> [[String: Any]] {
        try #require(json(url)["customCommands"] as? [[String: Any]], "no list of commands: \(shown(url))")
    }

    /// The file's text, for a failure's message.
    static func shown(_ url: URL) -> String {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } ?? "no file"
    }
}

extension ConfigWritersReviewTests {
    // MARK: - R1. Deleting a refused command deletes the working one of its name

    /// A refused command ("alpha" whose `prompt` is a number) before a working one of the same name. `Config` writes the
    /// working one first (`customCommands`, then `refusedCustomCommands`), the file has them the other way round.
    static let refusedFirst = #"""
    { "customCommands" : [
        { "name" : "alpha", "type" : "prompt", "prompt" : 42, "futureField" : "the refused one's" },
        { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "the working one's" }
    ] }
    """#

    /// R1. Settings → Custom Commands' Delete of the refused "alpha" (`SettingsStore.deleteRefusedCommand`, as
    /// `SettingsService` calls it): the refused entry goes; the working "alpha" stays, read again, with the field this
    /// version doesn't know. (Fails today: `AIConfig.mergedItems`, AIConfig+Writing.swift:95-102, pairs the writer's
    /// first "alpha", the working command, with the file's first "alpha", the refused entry, and finds nothing changed
    /// in it: the file keeps the refused entry and loses the working command.)
    @Test func deletingARefusedCommandKeepsTheWorkingOneOfItsName() throws {
        let url = try Self.file(Self.refusedFirst)
        let store = SettingsStore(configURL: url)
        try #require(store.config.customCommands.map(\.name) == ["alpha"], "setup: the working alpha is read")
        let refused = try #require(store.config.refusedCustomCommands.first, "setup: the other alpha is refused")
        store.deleteRefusedCommand(refused)
        #expect(store.saveError == nil, "\(store.saveError ?? "")")
        let reread = try Config.load(from: url)
        #expect(reread.refusedCustomCommands.isEmpty, "the refused entry is still in the file:\n\(Self.shown(url))")
        #expect(reread.customCommands.map(\.name) == ["alpha"] && reread.customCommands.first?.prompt == "do alpha",
                "the working alpha is gone from the file:\n\(Self.shown(url))")
        #expect(try Self.commands(url).map { $0["futureField"] as? String } == ["the working one's"], "\(Self.shown(url))")
        #expect(store.config.customCommands.map(\.name) == ["alpha"] && store.config.refusedCustomCommands.isEmpty,
                "Settings shows the file as the delete left it")
    }
}

extension ConfigWritersReviewTests {
    // MARK: - R2. A sync replacement inherits the fields of an unrelated command

    /// "alpha", with fields this version doesn't know (a later version's, or another app's).
    static let alphaOnly = #"""
    { "customCommands" : [
        { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "alpha's own", "futureBig" : 9007199254740993 }
    ] }
    """#

    /// R2. A sync run brings another Mac's list, on which "alpha" was deleted and "beta" made: "beta" in place of "alpha"
    /// (`ICloudSync.writeConfig`, as `ICloudSyncEngine` writes the file). "beta" is written as it came: none of
    /// "alpha"'s fields this version doesn't know. (Fails today: `AIConfig.mergedItems`, AIConfig+Writing.swift:97-99,
    /// takes "beta" for "alpha" renamed where it was, and merges it over "alpha"'s item in the file, whose futureField and
    /// futureBig it keeps.)
    @Test func aSyncReplacementDoesNotInheritAnUnrelatedCommandsFields() throws {
        let url = try Self.file(Self.alphaOnly)
        let local = try Config.load(from: url)
        var synced = local
        synced.customCommands = [CustomCommand(name: "beta", type: .prompt, prompt: "do beta")]
        let written = try ICloudSync.writeConfig(synced, readAs: local, keys: ["customCommands"], at: url)
        #expect(written == ["customCommands"])
        let items = try Self.commands(url)
        #expect(items.map { $0["name"] as? String } == ["beta"], "\(Self.shown(url))")
        #expect(items.first?["futureField"] == nil && items.first?["futureBig"] == nil,
                "beta has alpha's fields:\n\(Self.shown(url))")
        #expect(try Config.load(from: url).customCommands == synced.customCommands)
    }

    /// What the fix must keep (passes today): a command renamed in Settings (`SettingsStore.saveCommand`, the editor's
    /// Save) is the same command, and keeps the fields this version doesn't know; another left as it was keeps its own.
    @Test func aCommandRenamedInSettingsKeepsItsFields() throws {
        let url = try Self.file(#"""
        { "customCommands" : [
            { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "alpha's own", "futureBig" : 9007199254740993 },
            { "name" : "beta", "type" : "prompt", "prompt" : "do beta", "futureField" : "beta's own" }
        ] }
        """#)
        let store = SettingsStore(configURL: url)
        let shown = try #require(store.config.customCommands.first { $0.name == "alpha" })
        var renamed = shown
        renamed.name = "delta"
        #expect(store.saveCommand(renamed, editing: "alpha", shown: shown))
        let items = try Self.commands(url)
        #expect(items.map { $0["name"] as? String } == ["delta", "beta"], "\(Self.shown(url))")
        #expect(items.map { $0["futureField"] as? String } == ["alpha's own", "beta's own"], "\(Self.shown(url))")
        #expect(Self.shown(url).contains("9007199254740993"), "\(Self.shown(url))")
    }
}

extension ConfigWritersReviewTests {
    // MARK: - R3. An app's profile comes back after Remove

    /// R3. Settings' Remove of an app whose bundle id the file has in two spellings, each setting something (a file
    /// edited by hand, or merged from two Macs): the app has no profile after, read again, and no spelling of its id is
    /// left in the file; another app's stays. `addedMeanwhile`: the second spelling was written into the file after
    /// Settings read it (by hand, by sync), so Settings never saw it. (Fails today: the file reads as one spelling,
    /// "com.example.Alpha" (`AppProfile.decodeAll`: of those that set something, the first in sorted order), or as the
    /// one Settings read; Remove, SettingsStore+Apps.swift:15, takes the spellings to remove whole from that snapshot,
    /// and `merged` leaves a key neither the old config nor the new one has: "com.example.alpha" stays in the file and,
    /// read again, is the app's profile: typing out comes back on.)
    @Test(arguments: [false, true])
    func removeTakesEverySpellingOfTheAppsID(addedMeanwhile: Bool) throws {
        let alpha = #""com.example.Alpha" : { "noAI" : true },"#
        let other = #""com.example.alpha" : { "typeOut" : true, "futureField" : "the other spelling's" },"#
        let beta = #""com.example.beta" : { "typeOut" : true }"#
        let url = try Self.file(#"{ "appProfiles" : { \#(alpha) \#(addedMeanwhile ? "" : other) \#(beta) } }"#)
        let store = SettingsStore(configURL: url)
        try #require(store.config.profile(for: "com.example.alpha")?.noAI == true, "setup: Settings reads com.example.Alpha's")
        if addedMeanwhile {
            try Data(#"{ "appProfiles" : { \#(alpha) \#(other) \#(beta) } }"#.utf8).write(to: url)
        }
        store.removeProfile("com.example.alpha")
        #expect(store.saveError == nil, "\(store.saveError ?? "")")
        #expect(try Config.load(from: url).profile(for: "com.example.alpha") == nil, "the app has a profile again:\n\(Self.shown(url))")
        let left = try #require(Self.json(url)["appProfiles"] as? [String: Any], "\(Self.shown(url))")
        #expect(left.keys.filter { $0.lowercased() == "com.example.alpha" }.isEmpty, "\(Self.shown(url))")
        #expect((left["com.example.beta"] as? [String: Any])?["typeOut"] as? Bool == true)
        #expect(store.config.profile(for: "com.example.alpha") == nil, "Settings shows the app's profile again")
    }
}

extension ConfigWritersReviewTests {
    // MARK: - R4. A UTF-16 config loads but can't be saved

    /// The writers of this PR that merge into what the file has, each from Settings: a redaction switch (`merged`, field
    /// by field), a command deleted (`mergedItems`), an app Removed (`wholly`).
    enum Merging: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case redactionSwitch = "a redaction switch"
        case commandDeleted = "a command deleted"
        case appRemoved = "an app Removed"

        var testDescription: String { rawValue }

        func run(_ store: SettingsStore) {
            switch self {
            case .redactionSwitch:
                store.config.redaction.phones = true
                store.save()
            case .commandDeleted: store.deleteCommand(named: "beta")
            case .appRemoved: store.removeProfile("com.example.alpha")
            }
        }
    }

    /// A config file a Windows user saved (CR LF), with what this version doesn't know beside what each writer changes:
    /// an integer beyond 2^53 and one beyond 64 bits, text beyond the BMP (a surrogate pair in UTF-16).
    static let utf16Text = [
        "{",
        #"  "redaction" : { "enabled" : true, "phones" : false, "futureBig" : 9007199254740993 },"#,
        #"  "customCommands" : ["#,
        #"    { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "中文 🙂" },"#,
        #"    { "name" : "beta", "type" : "prompt", "prompt" : "do beta" }"#,
        "  ],",
        #"  "appProfiles" : { "com.example.alpha" : { "noAI" : true, "futureField" : "x" }, "com.example.beta" : { "typeOut" : true } },"#,
        #"  "futureKey" : 12345678901234567890"#,
        "}",
        "",
    ].joined(separator: "\r\n")

    /// R4. Each of those writers on that file saved as UTF-16 (with a mark, and without one in the other byte order):
    /// saved, no error, and the file is byte for byte what the same save makes of the same text saved as UTF-8 (in place,
    /// as UTF-8: ConfigUTF16Tests). (Passes since the merge of #21 at 2e5e855: `AIConfig.patchingFile` decodes the text
    /// with `JSONFileText.text(of:)`. At 2f7657a it read the bytes as UTF-8, AIConfig+FileJSON.swift:170, found no object
    /// to patch, and threw "can't be changed in place": Settings said "Couldn't save" and put the switch back.)
    @Test(arguments: Merging.allCases, [ConfigUTF16Tests.Encoding.littleEndianWithBOM, .bigEndian])
    func aUTF16ConfigIsSavedByEachMergingWriter(_ writer: Merging, _ encoding: ConfigUTF16Tests.Encoding) throws {
        let url = try Self.file(encoding.bytes(Self.utf16Text))
        let store = SettingsStore(configURL: url)
        try #require(store.loadError == nil && store.canSave, "setup: the loader reads UTF-16")
        writer.run(store)
        #expect(store.saveError == nil && store.failedSaves == 0, "\(store.saveError ?? "")")
        let twin = try Self.file(Self.utf16Text)
        writer.run(SettingsStore(configURL: twin))
        // Escaped: a UTF-16 file left as it was has NULs.
        let text = Self.shown(url)
        #expect(try Data(contentsOf: url) == Data(contentsOf: twin), "\(text.debugDescription)\n--- as UTF-8:\n\(Self.shown(twin))")
        #expect(text.contains("9007199254740993") && text.contains("12345678901234567890") && text.contains("中文 🙂"), "\(text.debugDescription)")
        let config = try Config.load(from: url)
        switch writer {
        case .redactionSwitch: #expect(config.redaction.phones)
        case .commandDeleted: #expect(config.customCommands.map(\.name) == ["alpha"])
        case .appRemoved: #expect(config.profile(for: "com.example.alpha") == nil && config.profile(for: "com.example.beta") != nil)
        }
    }
}

extension ConfigWritersReviewTests {
    // MARK: - R5. A precise decimal beside a field rewritten is rounded

    /// Numbers a later version (or another app) wrote, that a Double doesn't hold: a decimal beyond 2^53, either sign, and
    /// one with more digits than a Double keeps.
    static let precise = ["9007199254740993.25", "-9007199254740993.25", "3.14159265358979323846"]

    /// `precise` as fields "futurePrecise0" … of an object.
    static var preciseFields: String {
        precise.indices.map { #""futurePrecise\#($0)" : \#(precise[$0])"# }.joined(separator: ", ")
    }

    /// The number written for `key` in `text` (its first occurrence), as a Decimal: its value exactly, whatever its
    /// spelling (2.50 or 2.5, 9.00719925474099325e15). Nil when the key or a number isn't there.
    static func number(_ key: String, in text: String) -> Decimal? {
        guard let range = text.range(of: "\"\(key)\"") else { return nil }
        let token = text[range.upperBound...].drop { $0 == ":" || $0.isWhitespace }.prefix { "+-.0123456789eE".contains($0) }
        return Decimal(string: String(token))
    }

    /// Each of `precise` in `url`'s text with its value; what's wrong otherwise.
    static func roundedNumbers(_ url: URL) -> [String] {
        let text = shown(url)
        return precise.indices.compactMap { i in
            number("futurePrecise\(i)", in: text) == Decimal(string: precise[i]) ? nil : "futurePrecise\(i): \(precise[i])"
        }
    }

    /// R5. A redaction switch saved in Settings: the redaction object is rewritten, and each precise decimal of a field
    /// this version doesn't know in it keeps its value. (Fails today: `FileJSON` keeps the text of a whole number only,
    /// AIConfig+FileJSON.swift:57-59; a decimal is written back from its Double: 9007199254740993.25 as
    /// 9.007199254740994e+15, 3.14159265358979323846 as 3.141592653589793.)
    @Test func aPreciseDecimalBesideASwitchSavedKeepsItsValue() throws {
        try #require(Self.number("n", in: #"{ "n" : 9.00719925474099325e+15 }"#) == Decimal(string: "9007199254740993.25"),
                     "setup: the reader takes a number in any spelling")
        let url = try Self.file(#"{ "redaction" : { "enabled" : true, "phones" : false, \#(Self.preciseFields) } }"#)
        let store = SettingsStore(configURL: url)
        store.config.redaction.phones = true
        store.save()
        #expect(store.saveError == nil, "\(store.saveError ?? "")")
        #expect(try Config.load(from: url).redaction.phones, "setup: the switch isn't saved")
        #expect(Self.roundedNumbers(url).isEmpty, "rounded: \(Self.roundedNumbers(url))\n\(Self.shown(url))")
    }

    /// The same in a list rewritten (`mergedItems`, `FileJSON.written`'s pairs): a command renamed in Settings, and the
    /// precise decimals of the command beside it, which it left as it was, keep their values.
    @Test func aPreciseDecimalInACommandBesideOneRenamedKeepsItsValue() throws {
        let url = try Self.file(#"""
        { "customCommands" : [
            { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", \#(Self.preciseFields) },
            { "name" : "beta", "type" : "prompt", "prompt" : "do beta" }
        ] }
        """#)
        let store = SettingsStore(configURL: url)
        let shown = try #require(store.config.customCommands.first { $0.name == "beta" })
        var renamed = shown
        renamed.name = "delta"
        #expect(store.saveCommand(renamed, editing: "beta", shown: shown))
        #expect(try Self.commands(url).map { $0["name"] as? String } == ["alpha", "delta"], "setup: the rename isn't saved")
        #expect(Self.roundedNumbers(url).isEmpty, "rounded: \(Self.roundedNumbers(url))\n\(Self.shown(url))")
    }
}
