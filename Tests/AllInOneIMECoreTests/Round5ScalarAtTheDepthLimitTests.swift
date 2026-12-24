import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Round5ScalarAtTheDepthLimitTests {
    enum Leaf: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case number = "0"
        case string = #""x""#
        case bool = "true"
        case null = "null"

        var testDescription: String { "a scalar leaf \(rawValue)" }
    }

    static func nested(_ containers: Int, objects: Bool = false, leaf: String) -> String {
        let (open, close) = objects ? (#"{"a":"#, "}") : ("[", "]")
        return String(repeating: open, count: containers) + leaf + String(repeating: close, count: containers)
    }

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

    @Test(arguments: [false, true])
    func bothReadersRefuseOneContainerMore(objects: Bool) {
        let deep = Self.nested(OutsideJSON.maximumDepth + 1, objects: objects, leaf: "0")
        #expect(Self.decoded(deep) == nil && Self.made(deep) == nil)
        let empty = objects ? Self.nested(OutsideJSON.maximumDepth, objects: true, leaf: "{}") : Self.nested(OutsideJSON.maximumDepth, leaf: "[]")
        #expect(Self.decoded(empty) == nil && Self.made(empty) == nil)
    }

    @Test(arguments: [false, true])
    func bothReadersTakeAnEmptyDeepestContainer(objects: Bool) {
        let text = objects ? Self.nested(OutsideJSON.maximumDepth - 1, objects: true, leaf: "{}") : Self.nested(OutsideJSON.maximumDepth - 1, leaf: "[]")
        #expect(Self.decoded(text) != nil && Self.decoded(text) == Self.made(text))
    }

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

    @Test func settingsOpensIt() throws {
        let url = try file(Self.config(OutsideJSON.maximumDepth - 3, leaf: "0"))
        let store = SettingsStore(configURL: url)
        #expect(store.loadError == nil, "\(store.loadError ?? "")")
        #expect(!store.config.typeOut && store.config.maxTokens == 4000)
    }

    @Test func oneLevelLessLoads() throws {
        let loaded = try Config.load(from: file(Self.config(OutsideJSON.maximumDepth - 4, leaf: "0")))
        #expect(!loaded.typeOut && loaded.maxTokens == 4000 && loaded.unreadCustomCommandNames == ["later"])
    }

    @Test func oneLevelMoreIsRefused() throws {
        let url = try file(Self.config(OutsideJSON.maximumDepth - 2, leaf: "0"))
        #expect(throws: (any Error).self) { try Config.load(from: url) }
    }
}
