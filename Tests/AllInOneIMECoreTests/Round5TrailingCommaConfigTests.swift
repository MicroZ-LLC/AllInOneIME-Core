import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// The review of PR #21 (0.7.9/decoder-fuzz) at 953b5c7: "A trailing comma prevents config edits"
// (AIConfigFile.swift:135). Written by the test author for the implementer (AGENTS.md rules 11, 19 and 20).
//
// How it goes today: a config file whose top-level object ends in a comma (`{"typeOut":false,}`, as a hand edit
// leaves it) is read by the platform's JSON reader where that reader takes it (`trailingCommaIsRead`: Apple's
// Foundation on macOS and swift-foundation in Swift 6.4 on Linux both do), so the input method runs with it. Every change goes through `AIConfig.patchingFile`, whose
// scanner (`JSONFileText.scan`) after the comma takes the closing brace for the next key's start and returns nil: the
// change throws "can't be changed in place" and the setting stays as it was. The previous release wrote such a file
// whole; this PR removed that fallback.
//
// What these tests ask:
// - The patcher (`JSONFileText.patched`), byte-based and the same on every platform: a key set, changed, inserted and
//   removed in a top-level object with a trailing comma, every other member's text kept as it was. Its result is valid
//   JSON for this platform's reader whenever the input is (`OutsideJSON.object`), and the value the change asked for.
// - Through the file (`Config.change`, `AIConfig.patchingFile`): where the platform's reader reads the file (macOS),
//   each change is written; where it doesn't (a reader that refuses the comma), the file doesn't load and no
//   change writes it (left byte for byte as it was), as any file the loader can't read.

struct Round5TrailingCommaConfigTests {
    /// A config with a trailing comma after its last member, and a value no encoder writes (a large integer) whose text
    /// must stay as it is.
    static let text = [
        "{",
        #"  "typeOut" : false,"#,
        #"  "futureKey" : 12345678901234567890,"#,
        #"  "maxTokens" : 4000,"#,
        "}",
        "",
    ].joined(separator: "\n")

    /// The smallest case of the review.
    static let small = #"{"typeOut":false,}"#

    /// Whether this platform's JSON reader (the one the config loader and the patcher use) reads a trailing comma.
    static let trailingCommaIsRead: Bool = (try? OutsideJSON.object(with: Data(small.utf8))) is [String: Any]

    func file(_ text: String) throws -> URL {
        let folder = TestScratch.temporary("round5-trailing-comma-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        return url
    }

    /// `text` read as a JSON object by this platform's reader, nil when it isn't one.
    static func object(_ text: String) -> [String: Any]? {
        (try? OutsideJSON.object(with: Data(text.utf8))) as? [String: Any]
    }

    /// `text` with `object`'s values set for `keys`, through the patcher. Where this platform's reader reads `text`
    /// (macOS), the patcher takes it, and its result is read with `expected` the value of each key (nil: gone). Where it
    /// doesn't (the file never loads there), a result it gives is still read.
    func patch(_ text: String, _ object: [String: AIConfig.JSONValue], keys: Set<String>,
               expected: [String: AIConfig.JSONValue?], sourceLocation: SourceLocation = #_sourceLocation) -> String? {
        let patched = JSONFileText.patched(text, setting: object, keys: keys)
        let readable = Self.object(text) != nil
        if readable {
            #expect(patched != nil, "the patcher refused the trailing comma (keys \(keys.sorted()))", sourceLocation: sourceLocation)
        }
        guard let patched else { return nil }
        let read = Self.object(patched)
        #expect(read != nil, "the patched text isn't read: \(patched.debugDescription)", sourceLocation: sourceLocation)
        guard readable, let read else { return patched }
        for (key, value) in expected {
            #expect(read[key].flatMap { AIConfig.JSONValue($0) } == value, "\(key): \(patched.debugDescription)",
                    sourceLocation: sourceLocation)
        }
        return patched
    }

    // MARK: - The patcher, on every platform

    /// The review's case: `{"typeOut":false,}` changed (true), and a key inserted and one removed.
    @Test func thePatcherEditsTheSmallestCase() {
        _ = patch(Self.small, ["typeOut": .bool(true)], keys: ["typeOut"], expected: ["typeOut": .bool(true)])
        _ = patch(Self.small, ["typeOut": .bool(false), "maxTokens": .number(5000)], keys: ["maxTokens"],
                  expected: ["typeOut": .bool(false), "maxTokens": .number(5000)])
        _ = patch(Self.small, [:], keys: ["typeOut"], expected: ["typeOut": nil])
    }

    /// A value changed in place: every other member's text as it was.
    @Test func aValueIsChangedInPlace() {
        let patched = patch(Self.text, ["typeOut": .bool(true)], keys: ["typeOut"], expected: ["typeOut": .bool(true), "maxTokens": .number(4000)])
        #expect(patched?.contains(#""futureKey" : 12345678901234567890,"#) == true, "\(patched.debugDescription)")
        #expect(patched?.contains(#""maxTokens" : 4000"#) == true, "\(patched.debugDescription)")
    }

    /// A key the file doesn't have, inserted after the last member (the one before the trailing comma).
    @Test func aKeyIsInserted() {
        let patched = patch(Self.text, ["englishWords": .array([.string("frobnicate")])], keys: ["englishWords"],
                            expected: ["typeOut": .bool(false), "maxTokens": .number(4000),
                                       "englishWords": .array([.string("frobnicate")])])
        #expect(patched?.contains(#""futureKey" : 12345678901234567890,"#) == true, "\(patched.debugDescription)")
    }

    /// The last member (the one before the trailing comma) removed, and a member in the middle removed.
    @Test func membersAreRemoved() {
        let last = patch(Self.text, [:], keys: ["maxTokens"], expected: ["typeOut": .bool(false), "maxTokens": nil])
        #expect(last?.contains(#""futureKey" : 12345678901234567890"#) == true, "\(last.debugDescription)")
        let middle = patch(Self.text, [:], keys: ["futureKey"], expected: ["typeOut": .bool(false), "futureKey": nil, "maxTokens": .number(4000)])
        #expect(middle?.contains("12345678901234567890") == false, "\(middle.debugDescription)")
        _ = patch(Self.text, [:], keys: ["typeOut", "futureKey", "maxTokens"],
                  expected: ["typeOut": nil, "futureKey": nil, "maxTokens": nil])
    }

    /// Removing the last member and inserting a new one in the same change.
    @Test func theLastMemberIsReplacedByANewOne() {
        let patched = patch(Self.text, ["englishWords": .array([.string("frobnicate")])], keys: ["maxTokens", "englishWords"],
                            expected: ["typeOut": .bool(false), "maxTokens": nil,
                                       "englishWords": .array([.string("frobnicate")])])
        #expect(patched?.contains("frobnicate") == true, "\(patched.debugDescription)")
    }

    // MARK: - Through the file, as the platform's reader reads it

    /// A setting changed from the input menu (`Config.change`): written where the file loads (macOS); where the
    /// platform's reader refuses the comma, the file doesn't load and stays byte for byte as it was.
    @Test func aMenuChangeIsSaved() throws {
        let url = try file(Self.text)
        if Self.trailingCommaIsRead {
            #expect(try Config.load(from: url).maxTokens == 4000, "the control: the file loads")
            #expect(throws: Never.self, "the change wasn't saved") { try Config.change(at: url) { $0.typeOut = true } }
            #expect(try Config.load(from: url).typeOut)
            try Config.change(at: url) { $0.maxTokens = 5000 }
            #expect(try Config.load(from: url).maxTokens == 5000)
            let written = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            #expect(written.contains(#""futureKey" : 12345678901234567890"#), "\(written.debugDescription)")
        } else {
            #expect(throws: (any Error).self) { try Config.load(from: url) }
            #expect(throws: (any Error).self) { try Config.change(at: url) { $0.typeOut = true } }
            #expect(try Data(contentsOf: url) == Data(Self.text.utf8))
        }
    }

    /// The patch every change goes through (`AIConfig.patchingFile`): a key set, one inserted, one removed.
    @Test func theFilesPatchSetsInsertsAndRemoves() throws {
        let url = try file(Self.small)
        guard Self.trailingCommaIsRead else {
            #expect(throws: (any Error).self) { try AIConfig.patchingFile(at: url) { $0["typeOut"] = .bool(true) } }
            #expect(try Data(contentsOf: url) == Data(Self.small.utf8))
            return
        }
        #expect(throws: Never.self, "set") { try AIConfig.patchingFile(at: url) { $0["typeOut"] = .bool(true) } }
        #expect(throws: Never.self, "insert") { try AIConfig.patchingFile(at: url) { $0["futureFlag"] = .bool(true) } }
        #expect(throws: Never.self, "remove") { try AIConfig.patchingFile(at: url) { $0["typeOut"] = nil } }
        let read = Self.object(String(decoding: try Data(contentsOf: url), as: UTF8.self))
        #expect(read?["typeOut"] == nil && read?["futureFlag"] as? Bool == true, "\(String(describing: read))")
    }

    /// Settings saves a change (`SettingsStore.save`): no error where the file loads.
    @Test func settingsSavesIt() throws {
        let url = try file(Self.text)
        let store = SettingsStore(configURL: url)
        guard Self.trailingCommaIsRead else {
            #expect(store.loadError != nil)
            return
        }
        #expect(store.loadError == nil && store.canSave)
        store.config.typeOut = true
        store.save()
        #expect(store.saveError == nil && store.failedSaves == 0, "\(store.saveError ?? "")")
        #expect(try Config.load(from: url).typeOut)
    }

    // MARK: - Controls (pass today)

    /// The same text without the trailing comma is patched as before.
    @Test func withoutTheCommaItIsPatchedAsBefore() throws {
        let plain = Self.text.replacingOccurrences(of: "4000,\n}", with: "4000\n}")
        #expect(plain != Self.text)
        let url = try file(plain)
        try Config.change(at: url) { $0.typeOut = true }
        #expect(try Data(contentsOf: url) == Data(plain.replacingOccurrences(of: #""typeOut" : false"#, with: #""typeOut" : true"#).utf8))
    }

    /// Text that isn't a JSON object the patcher can read member by member is still refused: a comma with nothing
    /// before it, two commas, a comma before the first member.
    @Test(arguments: [#"{,}"#, #"{"typeOut":false,,}"#, #"{,"typeOut":false}"#])
    func malformedCommasAreStillRefused(_ text: String) {
        #expect(JSONFileText.patched(text, setting: ["typeOut": .bool(true)], keys: ["typeOut"]) == nil)
    }
}
