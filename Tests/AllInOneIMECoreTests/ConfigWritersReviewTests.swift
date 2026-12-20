import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ConfigWritersReviewTests {
    static func file(_ data: Data) throws -> URL {
        let folder = TestScratch.temporary("config-writers-review-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try data.write(to: url)
        return url
    }

    static func file(_ text: String) throws -> URL { try file(Data(text.utf8)) }

    static func json(_ url: URL) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], "not a JSON object: \(shown(url))")
    }

    static func commands(_ url: URL) throws -> [[String: Any]] {
        try #require(json(url)["customCommands"] as? [[String: Any]], "no list of commands: \(shown(url))")
    }

    static func shown(_ url: URL) -> String {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } ?? "no file"
    }
}

extension ConfigWritersReviewTests {

    static let refusedFirst = #"""
    { "customCommands" : [
        { "name" : "alpha", "type" : "prompt", "prompt" : 42, "futureField" : "the refused one's" },
        { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "the working one's" }
    ] }
    """#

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

    static let alphaOnly = #"""
    { "customCommands" : [
        { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "futureField" : "alpha's own", "futureBig" : 9007199254740993 }
    ] }
    """#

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

    @Test(arguments: Merging.allCases, [ConfigUTF16Tests.Encoding.littleEndianWithBOM, .bigEndian])
    func aUTF16ConfigIsSavedByEachMergingWriter(_ writer: Merging, _ encoding: ConfigUTF16Tests.Encoding) throws {
        let url = try Self.file(encoding.bytes(Self.utf16Text))
        let store = SettingsStore(configURL: url)
        try #require(store.loadError == nil && store.canSave, "setup: the loader reads UTF-16")
        writer.run(store)
        #expect(store.saveError == nil && store.failedSaves == 0, "\(store.saveError ?? "")")
        let twin = try Self.file(Self.utf16Text)
        writer.run(SettingsStore(configURL: twin))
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

    static let precise = ["9007199254740993.25", "-9007199254740993.25", "3.14159265358979323846"]

    static var preciseFields: String {
        precise.indices.map { #""futurePrecise\#($0)" : \#(precise[$0])"# }.joined(separator: ", ")
    }

    static func number(_ key: String, in text: String) -> Decimal? {
        guard let range = text.range(of: "\"\(key)\"") else { return nil }
        let token = text[range.upperBound...].drop { $0 == ":" || $0.isWhitespace }.prefix { "+-.0123456789eE".contains($0) }
        return Decimal(string: String(token))
    }

    static func roundedNumbers(_ url: URL) -> [String] {
        let text = shown(url)
        return precise.indices.compactMap { i in
            number("futurePrecise\(i)", in: text) == Decimal(string: precise[i]) ? nil : "futurePrecise\(i): \(precise[i])"
        }
    }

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
