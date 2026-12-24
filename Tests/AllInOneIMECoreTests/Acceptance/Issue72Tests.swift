import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Issue72Tests {
    static let textEdit = "com.apple.TextEdit"

    enum Breakage: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case doubledComma
        case quotedSwitch
        var testDescription: String { rawValue }

        func broken(_ data: Data) throws -> Data {
            switch self {
            case .doubledComma:
                let text = try #require(String(data: data, encoding: .utf8))
                let comma = try #require(text.firstIndex(of: ","))
                return Data((text[...comma] + "," + text[text.index(after: comma)...]).utf8)
            case .quotedSwitch:
                var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
                object["learnsEnglishWords"] = (object["learnsEnglishWords"] as? Bool ?? true) ? "true" : "false"
                return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
            }
        }

        func fixed(_ data: Data) throws -> Data {
            switch self {
            case .doubledComma:
                let text = try #require(String(data: data, encoding: .utf8))
                return Data(text.replacingOccurrences(of: ",,", with: ",").utf8)
            case .quotedSwitch:
                var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
                object["learnsEnglishWords"] = (object["learnsEnglishWords"] as? String) == "true"
                return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
            }
        }
    }

    enum Keeps: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case learningOff
        case hiddenWord
        case noAIApp
        var testDescription: String { rawValue }

        func apply(to config: inout Config) {
            switch self {
            case .learningOff: config.learnsEnglishWords = false
            case .hiddenWord: config.redaction.customWords = ["kubectl"]
            case .noAIApp: config.appProfiles[Issue72Tests.textEdit] = AppProfile(noAI: true)
            }
        }
    }

    final class File: @unchecked Sendable {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("issue72-\(UUID().uuidString)")
        var url: URL { folder.appendingPathComponent("config.json") }
        let writer = EnglishWords.Writer()

        init(_ config: Config) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try config.write(to: url)
            #expect(try Config.load(from: url) == config, "the user's settings read back")
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func breakIt(_ breakage: Breakage) throws {
            try breakage.broken(Data(contentsOf: url)).write(to: url)
            #expect(throws: (any Error).self, "\(breakage) doesn't parse") { try Config.load(from: self.url) }
        }

        func fix(_ breakage: Breakage) throws {
            try breakage.fixed(Data(contentsOf: url)).write(to: url)
            #expect((try? Config.load(from: url)) != nil, "\(breakage) fixed parses")
        }

        var parsed: Config? { try? Config.load(from: url) }

        func services(store: AutocompleteStore = AutocompleteStore()) -> SessionServices {
            let (url, writer) = (url, writer)
            var services = SessionServices(loadSettings: { (try? Config.load(from: url)) ?? .default })
            services.suggestions.settingsValid = { (try? Config.load(from: url)) != nil }
            services.levelOne = { .engine(FakeEngine()) }
            services.englishDictionary = { EnglishDictionary(["hello", "world", "it", "ok"]) }
            services.learnEnglishWord = { writer.learn($0, at: url) }
            services.removeCandidate = { writer.remove($0, at: url) }
            services.unwrittenRemovals = { writer.unwrittenRemovals(at: url) }
            services.autocomplete = store
            return services
        }
    }

    static var userSettings: Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        return config
    }

    func focusTextEdit(_ services: SessionServices) -> FakeHost {
        let host = FakeHost(services: services)
        host.app = Self.textEdit
        host.focus()
        return host
    }

    func typeInEnglish(_ text: String, _ host: FakeHost) {
        if host.composer.inputLanguage != .english {
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
        }
        #expect(host.composer.inputLanguage == .english)
        for character in text {
            host.press(character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character)))
        }
    }

    @Test(arguments: Breakage.allCases, Keeps.allCases)
    func aWordTypedWhileTheFileDoesntParseIsntWrittenAgainstTheUsersSettings(_ breakage: Breakage, _ keeps: Keeps) async throws {
        try await withInterfaceLanguage("en") {
            var config = Self.userSettings
            keeps.apply(to: &config)
            let file = try File(config)
            let services = file.services()
            let host = focusTextEdit(services)

            try file.breakIt(breakage)
            host.focus()
            typeInEnglish("kubectl kubectl ok", host)
            file.writer.flush()
            #expect(file.parsed == nil, "still broken")

            try file.fix(breakage)
            host.focus()
            file.writer.retry()
            file.writer.flush()
            let words = try #require(file.parsed).englishWords
            #expect(!words.contains("kubectl"),
                    "config.json says \(keeps) (\(breakage) broke it for a while), and kubectl typed in TextEdit meanwhile was written into englishWords: \(words)")
        }
    }

    @Test(arguments: Breakage.allCases)
    func aWordTypedWhileTheFileDoesntParseIsWrittenOnceTheFileAllowsIt(_ breakage: Breakage) async throws {
        try await withInterfaceLanguage("en") {
            let config = Self.userSettings
            let file = try File(config)
            let host = focusTextEdit(file.services())

            try file.breakIt(breakage)
            host.focus()
            typeInEnglish("kubectl kubectl ok", host)
            file.writer.flush()
            #expect(file.parsed == nil, "still broken")

            try file.fix(breakage)
            host.focus()
            file.writer.retry()
            file.writer.flush()
            let words = try #require(file.parsed).englishWords
            #expect(words == ["kubectl"], "\(words)")
        }
    }

    @Test(arguments: Breakage.allCases)
    func autocompleteIsntResetByAFileThatDoesntParse(_ breakage: Breakage) async throws {
        try await withInterfaceLanguage("en") {
            var config = Self.userSettings
            config.autocompleteOnHere()
            config.learnsEnglishWords = false
            config.provider = .anthropic
            let file = try File(config)
            let store = AutocompleteStore()
            store.learn { learning in
                for _ in 0..<Autocomplete.Learning.window { _ = learning.record(false, in: Self.textEdit) }
            }
            let host = focusTextEdit(file.services(store: store))
            #expect(store.stopped(in: Self.textEdit) && store.metrics.turnedOn == 0, "stopped in TextEdit, the switch seen on")

            try file.breakIt(breakage)
            host.focus()
            try file.fix(breakage)
            host.focus()
            #expect(store.stopped(in: Self.textEdit),
                    "autocomplete was on in config.json all along (\(breakage) broke it for a while), and TextEdit started over: \(store.learning.apps)")
            #expect(store.metrics.turnedOn == 0 && store.metrics.turnedOffWithinADay == 0,
                    "a switch counted that the user never turned: on \(store.metrics.turnedOn), off within a day \(store.metrics.turnedOffWithinADay)")
        }
    }
}
