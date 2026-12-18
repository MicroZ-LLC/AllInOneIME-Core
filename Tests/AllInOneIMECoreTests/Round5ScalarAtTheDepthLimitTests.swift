import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// The review of PR #21 (0.7.9/decoder-fuzz) at 953b5c7: "A scalar at the allowed depth can make the entire config
// unreadable" (AIConfig+JSONValue.swift:62). Written by the test author for the implementer (AGENTS.md rules 11, 19
// and 20).
//
// How it goes today: the depth limit counts containers (`OutsideJSON.maximumDepth`, 64: "a value at the top level is
// at depth 1"), and the preflight (`OutsideJSON.isShallow`) and the reader of Foundation objects
// (`AIConfig.JSONValue.init?(_ any:)`) both take 64 nested containers whatever their innermost values are. The
// `Decodable` reader (`JSONValue.init(from:)`) checks `OutsideJSON.checkDepth(of:)` before every value, a scalar too:
// a scalar inside the 64th container has a coding path of 64 entries and throws "nested deeper than 64 levels". In a
// config's custom command of a type this version doesn't know (a later version's, kept as it is:
// `Config.unreadCustomCommands`), `CustomCommand.Entry` takes that error as the entry's (its `try?` of the JSON value
// fails, so it rethrows the command's error), and the whole `customCommands` decode, so the whole config load, fails:
// the user's other settings are lost to the input method and Settings until the file is edited by hand.
//
// What these tests ask: both readers take the same values, by the same container count: 64 nested containers with a
// scalar (any of the JSON scalars) inside the innermost are read; 65 aren't. A config with such an entry loads, its
// other settings as the file has them, the entry kept as a later version's.

struct Round5ScalarAtTheDepthLimitTests {
    /// The JSON scalars that can sit inside the innermost container.
    enum Leaf: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case number = "0"
        case string = #""x""#
        case bool = "true"
        case null = "null"

        var testDescription: String { "a scalar leaf \(rawValue)" }
    }

    /// `containers` arrays (or objects, each under the key "a") nested, `leaf` inside the innermost.
    static func nested(_ containers: Int, objects: Bool = false, leaf: String) -> String {
        let (open, close) = objects ? (#"{"a":"#, "}") : ("[", "]")
        return String(repeating: open, count: containers) + leaf + String(repeating: close, count: containers)
    }

    /// A config whose customCommands hold one entry of a later version's (an unknown `type`, a `name`), with a field
    /// nested `levels` below the entry: the file nests `levels + 3` containers (the top object, the array, the entry).
    static func config(_ levels: Int, objects: Bool = false, leaf: String) -> String {
        #"{"typeOut":false,"maxTokens":4000,"customCommands":[{"type":"future-kind","name":"later","deep":"#
            + nested(levels, objects: objects, leaf: leaf) + "}]}"
    }

    static func decoded(_ text: String) -> AIConfig.JSONValue? {
        try? OutsideJSON.decode(AIConfig.JSONValue.self, from: Data(text.utf8))
    }

    static func made(_ text: String) -> AIConfig.JSONValue? {
        (try? OutsideJSON.object(with: Data(text.utf8), options: .fragmentsAllowed)).flatMap { AIConfig.JSONValue($0) }
    }

    func file(_ text: String) throws -> URL {
        let folder = TestScratch.temporary("round5-scalar-depth-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        return url
    }

    // MARK: - The readers agree

    /// 64 nested containers with a scalar inside: the preflight and the Foundation-object reader take it (passes
    /// today), and so does the `Decodable` reader, to the same value. (Fails today: `JSONValue.init(from:)` throws.)
    @Test(arguments: Leaf.allCases, [false, true])
    func bothReadersTakeAScalarInsideTheDeepestContainer(_ leaf: Leaf, objects: Bool) {
        let text = Self.nested(OutsideJSON.maximumDepth, objects: objects, leaf: leaf.rawValue)
        #expect(OutsideJSON.isShallow(Data(text.utf8)), "the control: the preflight takes it")
        let made = Self.made(text)
        #expect(made != nil, "the control: the Foundation-object reader takes it")
        let decoded = Self.decoded(text)
        #expect(decoded != nil, "JSONValue.init(from:) refuses \(OutsideJSON.maximumDepth) containers with \(leaf.rawValue) inside")
        #expect(decoded == made)
    }

    /// 65 containers: refused by both, with a scalar inside or none (passes today).
    @Test(arguments: [false, true])
    func bothReadersRefuseOneContainerMore(objects: Bool) {
        let deep = Self.nested(OutsideJSON.maximumDepth + 1, objects: objects, leaf: "0")
        #expect(Self.decoded(deep) == nil && Self.made(deep) == nil)
        let empty = objects ? Self.nested(OutsideJSON.maximumDepth, objects: true, leaf: "{}") : Self.nested(OutsideJSON.maximumDepth, leaf: "[]")
        #expect(Self.decoded(empty) == nil && Self.made(empty) == nil)
    }

    /// 64 containers, the innermost empty (passes today): both read it.
    @Test(arguments: [false, true])
    func bothReadersTakeAnEmptyDeepestContainer(objects: Bool) {
        let text = objects ? Self.nested(OutsideJSON.maximumDepth - 1, objects: true, leaf: "{}") : Self.nested(OutsideJSON.maximumDepth - 1, leaf: "[]")
        #expect(Self.decoded(text) != nil && Self.decoded(text) == Self.made(text))
    }

    // MARK: - The config loads

    /// The finding: a later version's custom command holding a field nested to the limit, a scalar inside: the config
    /// loads, its other settings as the file has them, the entry kept to be written back.
    @Test(arguments: Leaf.allCases, [false, true])
    func aDeepUnknownCommandDoesntAbortTheLoad(_ leaf: Leaf, objects: Bool) throws {
        let text = Self.config(OutsideJSON.maximumDepth - 3, objects: objects, leaf: leaf.rawValue)
        #expect(OutsideJSON.isShallow(Data(text.utf8)), "the control: the file is within the limit")
        let url = try file(text)
        var loaded: Config?
        #expect(throws: Never.self, "the whole config is unreadable") { loaded = try Config.load(from: url) }
        #expect(loaded?.typeOut == false && loaded?.maxTokens == 4000)
        #expect(loaded?.unreadCustomCommandNames == ["later"], "\(String(describing: loaded?.unreadCustomCommandNames))")
    }

    /// Settings opens it (`SettingsStore`): no load error, the settings the file has.
    @Test func settingsOpensIt() throws {
        let url = try file(Self.config(OutsideJSON.maximumDepth - 3, leaf: "0"))
        let store = SettingsStore(configURL: url)
        #expect(store.loadError == nil, "\(store.loadError ?? "")")
        #expect(!store.config.typeOut && store.config.maxTokens == 4000)
    }

    // MARK: - Controls (pass today)

    /// One level less (63 containers, a scalar inside): loads.
    @Test func oneLevelLessLoads() throws {
        let loaded = try Config.load(from: file(Self.config(OutsideJSON.maximumDepth - 4, leaf: "0")))
        #expect(!loaded.typeOut && loaded.maxTokens == 4000 && loaded.unreadCustomCommandNames == ["later"])
    }

    /// One level more (65 containers): the file is refused whole as invalid JSON, as before.
    @Test func oneLevelMoreIsRefused() throws {
        let url = try file(Self.config(OutsideJSON.maximumDepth - 2, leaf: "0"))
        #expect(throws: (any Error).self) { try Config.load(from: url) }
    }
}
