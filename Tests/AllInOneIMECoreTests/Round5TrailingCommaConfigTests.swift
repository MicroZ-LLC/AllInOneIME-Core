import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Round5TrailingCommaConfigTests {
    static let text = [
        "{",
        #"  "typeOut" : false,"#,
        #"  "futureKey" : 12345678901234567890,"#,
        #"  "maxTokens" : 4000,"#,
        "}",
        "",
    ].joined(separator: "\n")

    static let small = #"{"typeOut":false,}"#

    static let trailingCommaIsRead: Bool = (try? OutsideJSON.object(with: Data(small.utf8))) is [String: Any]

    func file(_ text: String) throws -> URL {
        let folder = TestScratch.temporary("round5-trailing-comma-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        return url
    }

    static func object(_ text: String) -> [String: Any]? {
        (try? OutsideJSON.object(with: Data(text.utf8))) as? [String: Any]
    }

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

    @Test func thePatcherEditsTheSmallestCase() {
        _ = patch(Self.small, ["typeOut": .bool(true)], keys: ["typeOut"], expected: ["typeOut": .bool(true)])
        _ = patch(Self.small, ["typeOut": .bool(false), "maxTokens": .number(5000)], keys: ["maxTokens"],
                  expected: ["typeOut": .bool(false), "maxTokens": .number(5000)])
        _ = patch(Self.small, [:], keys: ["typeOut"], expected: ["typeOut": nil])
    }

    @Test func aValueIsChangedInPlace() {
        let patched = patch(Self.text, ["typeOut": .bool(true)], keys: ["typeOut"], expected: ["typeOut": .bool(true), "maxTokens": .number(4000)])
        #expect(patched?.contains(#""futureKey" : 12345678901234567890,"#) == true, "\(patched.debugDescription)")
        #expect(patched?.contains(#""maxTokens" : 4000"#) == true, "\(patched.debugDescription)")
    }

    @Test func aKeyIsInserted() {
        let patched = patch(Self.text, ["englishWords": .array([.string("frobnicate")])], keys: ["englishWords"],
                            expected: ["typeOut": .bool(false), "maxTokens": .number(4000),
                                       "englishWords": .array([.string("frobnicate")])])
        #expect(patched?.contains(#""futureKey" : 12345678901234567890,"#) == true, "\(patched.debugDescription)")
    }

    @Test func membersAreRemoved() {
        let last = patch(Self.text, [:], keys: ["maxTokens"], expected: ["typeOut": .bool(false), "maxTokens": nil])
        #expect(last?.contains(#""futureKey" : 12345678901234567890"#) == true, "\(last.debugDescription)")
        let middle = patch(Self.text, [:], keys: ["futureKey"], expected: ["typeOut": .bool(false), "futureKey": nil, "maxTokens": .number(4000)])
        #expect(middle?.contains("12345678901234567890") == false, "\(middle.debugDescription)")
        _ = patch(Self.text, [:], keys: ["typeOut", "futureKey", "maxTokens"],
                  expected: ["typeOut": nil, "futureKey": nil, "maxTokens": nil])
    }

    @Test func theLastMemberIsReplacedByANewOne() {
        let patched = patch(Self.text, ["englishWords": .array([.string("frobnicate")])], keys: ["maxTokens", "englishWords"],
                            expected: ["typeOut": .bool(false), "maxTokens": nil,
                                       "englishWords": .array([.string("frobnicate")])])
        #expect(patched?.contains("frobnicate") == true, "\(patched.debugDescription)")
    }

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

    @Test func withoutTheCommaItIsPatchedAsBefore() throws {
        let plain = Self.text.replacingOccurrences(of: "4000,\n}", with: "4000\n}")
        #expect(plain != Self.text)
        let url = try file(plain)
        try Config.change(at: url) { $0.typeOut = true }
        #expect(try Data(contentsOf: url) == Data(plain.replacingOccurrences(of: #""typeOut" : false"#, with: #""typeOut" : true"#).utf8))
    }

    @Test(arguments: [#"{,}"#, #"{"typeOut":false,,}"#, #"{,"typeOut":false}"#])
    func malformedCommasAreStillRefused(_ text: String) {
        #expect(JSONFileText.patched(text, setting: ["typeOut": .bool(true)], keys: ["typeOut"]) == nil)
    }
}
