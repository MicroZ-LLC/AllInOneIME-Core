#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079PrivateWritersAcceptanceTests {
    static var fm: FileManager { .default }
    var fm: FileManager { .default }

    enum Writer: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case config, configPatch, syncState, jargon, providerSettings, claudeMCP, kiroMCP
        case learned, questions, codingPack, suggestions, warmOrigins, statuses
        case clipboard, clipboardImage, clipboardThumbnail, currencyRates
        case draftManifest, draftScript, madeManifest, madeScript, madeIdea
        var testDescription: String { rawValue }

        var source: String {
            switch self {
            case .config: "AllInOneIMECore/Config.swift"
            case .configPatch: "AllInOneIMECore/AIConfig+FileJSON.swift"
            case .syncState: "AllInOneIMECore/ICloudSync.swift"
            case .jargon: "AllInOneIMECore/ICloudSyncEngine.swift"
            case .providerSettings: "AllInOneIMECore/ClaudeSession+UserSettings.swift"
            case .claudeMCP, .kiroMCP: "AllInOneIMECore/SessionMCP.swift"
            case .learned: "AllInOneIMECore/Learned.swift"
            case .questions: "AllInOneIMECore/QuestionHistory.swift"
            case .codingPack: "AllInOneIMECore/Suggestions/CodingPacks.swift"
            case .suggestions: "AllInOneIMECore/Suggestions/SuggestionsStore.swift"
            case .warmOrigins: "AllInOneIMECore/ConnectionWarmth.swift"
            case .statuses: "AllInOneIMECore/ScriptScheduling.swift"
            case .clipboard, .clipboardImage, .clipboardThumbnail: "AllInOneIMECore/Session/ClipboardStore.swift"
            case .draftManifest, .draftScript: "AllInOneIMECore/ScriptMaker/ScriptDraft.swift"
            case .madeManifest, .madeScript, .madeIdea: "AllInOneIMECore/ScriptMaker/MadeScripts.swift"
            case .currencyRates: "AllInOneIMECore/InlineAnswer/CurrencyRatesStore.swift"
            }
        }

        var userManaged: Bool { [.config, .configPatch, .jargon].contains(self) }

        var credential: Bool { [.providerSettings, .claudeMCP, .kiroMCP].contains(self) }

        func url(in folder: URL) -> URL {
            switch self {
            case .config, .configPatch: folder.appendingPathComponent("config.json")
            case .syncState: folder.appendingPathComponent("state.json")
            case .jargon: folder.appendingPathComponent("jargon.txt")
            case .providerSettings: folder.appendingPathComponent("provider-settings.json")
            case .claudeMCP: folder.appendingPathComponent(ClaudeSession.mcpFile)
            case .kiroMCP: folder.appendingPathComponent(".kiro/agents/\(ACPBackend.kiroMCPMode).json")
            case .learned: folder.appendingPathComponent("learned.json")
            case .questions: folder.appendingPathComponent("recent-questions.json")
            case .codingPack: folder.appendingPathComponent("python.json")
            case .suggestions: folder.appendingPathComponent(Writer.suggestionsKey.fileName)
            case .warmOrigins: folder.appendingPathComponent("warm-origins.json")
            case .statuses: folder.appendingPathComponent("script-statuses.json")
            case .clipboard: folder.appendingPathComponent("clipboard-history.json")
            case .clipboardImage: folder.appendingPathComponent("clipboard-history-images/\(Writer.copiedImageID).png")
            case .clipboardThumbnail: folder.appendingPathComponent("clipboard-history-images/\(Writer.copiedImageID)-small.png")
            case .draftManifest: folder.appendingPathComponent("plugin.json")
            case .draftScript: folder.appendingPathComponent("main.js")
            case .madeManifest: folder.appendingPathComponent("shout/plugin.json")
            case .madeScript: folder.appendingPathComponent("shout/main.js")
            case .madeIdea: folder.appendingPathComponent("shout/idea.json")
            case .currencyRates: folder.appendingPathComponent("currency-rates.json")
            }
        }

        var earlier: Data {
            switch self {
            case .config, .configPatch: Quality079ConfigWritersAcceptanceTests.userFile
            case .syncState: Data(#"{"macID" : "q079-earlier"}"#.utf8)
            case .jargon: Data("earlier: a list of the user's\n".utf8)
            case .providerSettings, .claudeMCP, .kiroMCP: Data(#"{"env": {"OLD": "1"}}"#.utf8)
            case .learned: Quality079StoresAcceptanceTests.learnedFile
            case .questions: Data(#"{"entries":[]}"#.utf8)
            case .codingPack: SuggestionsTests.pack(version: "0.9.0")
            case .suggestions: Data(#"{"items":[],"loadedAt":0}"#.utf8)
            case .warmOrigins: Data("{}".utf8)
            case .statuses: Data("{}".utf8)
            case .clipboard: Data(#"{"items":[{"text":"q079 earlier","copiedAt":0}]}"#.utf8)
            case .clipboardImage, .clipboardThumbnail: Data("an earlier image".utf8)
            case .draftManifest, .madeManifest: Quality079MadeScript.earlierManifest
            case .draftScript, .madeScript: Quality079MadeScript.earlierScript
            case .madeIdea: Quality079MadeScript.earlierIdea
            case .currencyRates: Data(#"{"perDollar":{"USD":1},"fetchedAt":0}"#.utf8)
            }
        }

        static let suggestionsKey = CompletionSourceKey(plugin: "github", source: "issues")

        func run(in folder: URL, scratch: URL) throws {
            let url = url(in: folder)
            switch self {
            case .config:
                var config = Config.default
                config.typeOut = true
                try config.write(to: url)
            case .configPatch:
                _ = try Config.change(at: url) { $0.typeOut = true }
            case .syncState:
                var state = ICloudSync.State()
                state.macID = "q079-now"
                try state.write(to: url)
            case .jargon:
                let world = ProbeWorld()
                let drive = world.drive("q079-writers-jargon")
                let other = ProbeMac("q079-wB", in: world, drive: drive)
                other.jargon("bandwidth: time and attention\n", at: pt(0))
                other.sync(at: pt(1))
                let mac = ProbeMac("q079-wA", in: world, drive: drive) { $0.jargonFile = url.path }
                mac.sync(at: pt(2))
                withExtendedLifetime(world) {}
            case .providerSettings:
                let user = scratch.appendingPathComponent("settings.json")
                try Quality079PrivateSessionFilesAcceptanceTests.userSettings.write(to: user)
                guard ClaudeSessionStore(directory: folder, files: []).writeProviderSettings(from: user) != nil else {
                    throw CocoaError(.fileWriteUnknown)
                }
            case .claudeMCP:
                try ClaudeSessionStore(directory: folder, files: []).writeMCP(ClaudeCodeBackend().mcpFiles(Quality079PrivateSessionFilesAcceptanceTests.mcp))
            case .kiroMCP:
                try ClaudeSessionStore(directory: folder, files: []).writeMCP(ACPBackend.kiro.mcpFiles(Quality079PrivateSessionFilesAcceptanceTests.mcp))
            case .learned:
                let store = LearnedStore(file: url, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
                store.conversationTyped("q079-writers", in: .english)
                guard store.flush() else { throw CocoaError(.fileWriteUnknown) }
            case .questions:
                try QuestionHistory(entries: [QuestionHistory.Entry(question: "q079 question", answer: "an answer",
                                                                    date: Date(timeIntervalSince1970: 1_800_000_000))]).write(to: url)
            case .codingPack:
                try CodingPackStore(directory: folder).keep(SuggestionsTests.pack(), language: "python")
            case .suggestions:
                var source = SuggestionsStore.Source()
                source.list = CompletionItems([CompletionItem(match: "#1", title: "Issue 1")])
                source.loadedAt = Date()
                SuggestionsStore.write(source, of: Self.suggestionsKey, in: folder)
                SuggestionsStore.disk.sync {}
            case .warmOrigins:
                WarmOrigins(file: url).remember("https://q079.example.com")
            case .statuses:
                StatusFile(url: url).write(["mail": StatusSchedule.Kept(text: "3 unread", at: Date(timeIntervalSince1970: 1_800_000_000))])
            case .clipboard, .clipboardImage, .clipboardThumbnail:
                try copy(into: ClipboardStore(url: Writer.clipboard.url(in: folder)))
            case .draftManifest, .draftScript:
                try Quality079MadeScript.draft().write(to: folder)
            case .madeManifest, .madeScript, .madeIdea:
                try Quality079MadeScript.completeEarlier(in: folder)
                try Quality079MadeScript.change(in: folder)
            case .currencyRates:
                try Writer.downloadRates(to: url)
            }
        }

        static func downloadRates(to url: URL) throws {
            let now = Date(timeIntervalSince1970: 1_800_000_000), arrived = DispatchSemaphore(value: 0)
            let store = CurrencyRatesStore(file: url, now: { now }, download: {
                CurrencyRates(perDollar: ["USD": 1, "CNY": 6.7], fetchedAt: now)
            })
            store.wanted { arrived.signal() }
            guard arrived.wait(timeout: .now() + 30) == .success else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    @Test func theClipboardWritersRunTheStoresOwnFiles() throws {
        let place = try Self.place("clipboard")
        try Writer.clipboard.run(in: place.folder, scratch: place.scratch)
        try Writer.clipboardImage.run(in: place.folder, scratch: place.scratch)
        let images = Writer.clipboardImage.url(in: place.folder).deletingLastPathComponent()
        let made = Set(try [place.folder, images].flatMap { try fm.contentsOfDirectory(atPath: $0.path) })
        let named = [Writer.clipboard, .clipboardImage, .clipboardThumbnail].map { $0.url(in: place.folder).lastPathComponent }
        #expect(made == Set(named + [images.lastPathComponent]), "the store's files aren't the ones the table checks: \(made.sorted())")
    }

    static func mode(_ url: URL) -> Int? { (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }
    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }
    static func type(_ url: URL) -> FileAttributeType? { (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType }

    static func place(_ name: String) throws -> (root: URL, folder: URL, scratch: URL, elsewhere: URL) {
        let root = TestScratch.temporary("aio-q079-writers-\(name)-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("folder", isDirectory: true)
        let scratch = root.appendingPathComponent("scratch", isDirectory: true)
        let elsewhere = root.appendingPathComponent("elsewhere", isDirectory: true)
        for made in [folder, scratch, elsewhere] { try fm.createDirectory(at: made, withIntermediateDirectories: true) }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: elsewhere.path)
        return (root, folder, scratch, elsewhere)
    }

    @Test(arguments: Writer.allCases)
    func eachPrivateWriterLeavesItsFileTheUsersOnly(_ writer: Writer) throws {
        let place = try Self.place("mode-\(writer.rawValue)")
        let url = writer.url(in: place.folder)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writer.earlier.write(to: url)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try writer.run(in: place.folder, scratch: place.scratch)
        let now = try? Data(contentsOf: url)
        #expect(now != nil && now != writer.earlier, "\(writer): its change isn't on disk")
        #expect(Self.type(url) == .typeRegular, "\(writer): \(url.lastPathComponent) isn't a plain file")
        #expect(Self.mode(url) == 0o600, "\(writer): the 0644 file is \(Self.octal(Self.mode(url))) after it")
    }

    @Test(arguments: Writer.allCases.filter { !$0.userManaged && !$0.credential })
    func aLinkInPlaceOfAGeneratedPrivateFileIsReplacedNotFollowed(_ writer: Writer) throws {
        let place = try Self.place("link-\(writer.rawValue)")
        let url = writer.url(in: place.folder)
        let target = place.elsewhere.appendingPathComponent("target-" + url.lastPathComponent)
        try writer.earlier.write(to: target)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: url, withDestinationURL: target)
        try writer.run(in: place.folder, scratch: place.scratch)
        #expect(Self.type(url) == .typeRegular,
                "\(writer): \(url.lastPathComponent) is \(String(describing: Self.type(url))) (a link to \(String(describing: try? fm.destinationOfSymbolicLink(atPath: url.path))))")
        #expect(Self.mode(url) == 0o600, "\(writer): its file is \(Self.octal(Self.mode(url)))")
        let now = try? Data(contentsOf: url)
        #expect(now != nil && now != writer.earlier, "\(writer): its change isn't in its file")
        #expect((try? Data(contentsOf: target)) == writer.earlier, "\(writer): the link's target was written")
        #expect(Self.mode(target) == 0o644, "\(writer): the link's target is now \(Self.octal(Self.mode(target)))")
        let names = (try? fm.contentsOfDirectory(atPath: place.elsewhere.path)) ?? []
        #expect(names == [target.lastPathComponent], "\(writer): something was made in the target's folder: \(names)")
    }

    static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources", isDirectory: true)

    static func isThePrivateWrite(_ path: String) -> Bool {
        path == "AllInOneIMECore/Platform/FileOps.swift"
            || (path.hasPrefix("AllInOneIMECore/Platform/PrivateFiles") && path.hasSuffix(".swift"))
    }

    static let windowsOnlyWriters: Set = ["AllInOneIMECore/Platform/Windows/CredentialManagerSecretStore.swift"]

    static func sourceLines() throws -> [(path: String, number: Int, text: String)] {
        var lines: [(String, Int, String)] = []
        let walker = fm.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let url = walker?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let path = url.path.replacingOccurrences(of: sources.path + "/", with: "")
            let text = try String(contentsOf: url, encoding: .utf8)
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//") else { continue }
                lines.append((path, index + 1, code))
            }
        }
        return lines
    }

    static func privateWriteNames(_ lines: [(path: String, number: Int, text: String)]) throws -> Set<String> {
        let declaration = try NSRegularExpression(pattern: #"\bfunc\s+(write\w*)\s*[<(]"#)
        var names: Set<String> = []
        for line in lines where isThePrivateWrite(line.path) {
            let range = NSRange(line.text.startIndex..., in: line.text)
            for match in declaration.matches(in: line.text, range: range) {
                guard let name = Range(match.range(at: 1), in: line.text).map({ String(line.text[$0]) }),
                      !name.hasSuffix("Error") else { continue }
                names.insert(name)
            }
        }
        return names
    }

    @Test func everyCallerOfThePrivateWriteIsAWriterOfTheTable() throws {
        let lines = try Self.sourceLines()
        try #require(lines.count > 10_000, "setup: Sources/ not found at \(Self.sources.path)")
        let names = try Self.privateWriteNames(lines)
        try #require(names.contains("writePrivate"), "setup: the private write's names weren't found: \(names.sorted())")
        let call = try NSRegularExpression(pattern: #"\b(?:"# + names.sorted().joined(separator: "|") + #")\s*\("#)
        let callers = Set(lines.filter { line in
            !Self.isThePrivateWrite(line.path) && !line.text.contains("func ")
                && call.firstMatch(in: line.text, range: NSRange(line.text.startIndex..., in: line.text)) != nil
        }.map(\.path))
        try #require(callers.count >= 5, "setup: the scan found almost no caller (\(callers.sorted())): its pattern is wrong")
        let known = Set(Writer.allCases.map(\.source)).union(Self.windowsOnlyWriters)
        #expect(callers.subtracting(known).isEmpty,
                "callers of the private write that no writer of the table runs: \(callers.subtracting(known).sorted())")
    }

    struct Allowed {
        let path: String, fragment: String, why: String
    }

    static let allowed: [Allowed] = [
        .init(path: "AllInOneIMECore/Settings/SettingsStore.swift", fragment: "config.write(to: configURL)", why: "Config.write: private"),
        .init(path: "AllInOneIMECore/AIConfig.swift", fragment: "config.write(to: url)", why: "Config.write: private"),
        .init(path: "AllInOneIMECore/ICloudSync+WriteConfig.swift", fragment: "config.write(to: url)", why: "Config.write: private"),
        .init(path: "AllInOneIMECore/EnglishWords.swift", fragment: "config.write(to: url)", why: "Config.write: private"),
        .init(path: "AllInOneIMECore/ICloudSyncEngine.swift", fragment: "state.write(to: stateURL)", why: "ICloudSync.State.write: private"),
        .init(path: "AllInOneIMECore/ICloudSyncEngine+Lists.swift", fragment: "state.write(to: stateURL)", why: "ICloudSync.State.write: private"),
        .init(path: "AllInOneIMECore/ICloudSyncEngine.swift", fragment: "ICloudSync.State().write(to: stateURL)", why: "ICloudSync.State.write: private"),
        .init(path: "AllInOneIMECore/ScriptMaker/MadeScripts.swift", fragment: "draft.write(to: temporary)", why: "ScriptDraft.write: private"),
        .init(path: "AllInOneIMECore/ScriptMaker/ScriptMaker+Live.swift", fragment: "draft.write(to: folder)", why: "ScriptDraft.write: private"),
        .init(path: "AllInOneIMECore/ICloudSyncEngine+Questions.swift", fragment: "write(to: mark, options: .atomic)", why: "a date: when the questions were forgotten"),
        .init(path: "AllInOneIMECore/QuestionHistory.swift", fragment: "write(to: setAsideMark(of: url)", why: "a date: a questions file set aside"),
        .init(path: "AllInOneIMECore/LanguagePackAutoUpdate.swift", fragment: "encode(record).write(to: file", why: "the packs' update record: versions, dates"),
        .init(path: "AllInOneIMECore/Update.swift", fragment: "encoder.encode(self).write(to: url", why: "the update check's state: versions, dates"),
        .init(path: "AllInOneIMECore/ExtensionSources.swift", fragment: "encode(statuses).write(to: file", why: "the extension sources' statuses: URLs, commits"),
        .init(path: "AllInOneIMECore/TemperatureSupport.swift", fragment: "data.write(to: file, options: .atomic)", why: "models that refused a temperature: names"),
        .init(path: "AllInOneIMECore/ConversationLock.swift", fragment: "O_RDWR | O_CREAT | O_CLOEXEC, 0o600", why: "a conversation's lock: empty, 0600"),
        .init(path: "AllInOneIMECore/ClaudeSession.swift", fragment: "Data(file.content.utf8).write(to: url, options: .atomic)",
              why: "the agents' instructions (CLAUDE.md, AGENTS.md, Kiro's agents, agy's hooks and gate): the app's text"),
        .init(path: "AllInOneIMECore/ClaudeSession.swift", fragment: "write(to: memoryFile", why: "context.json: placeholder numbers, answers' SHA-256"),
        .init(path: "AllInOneIMECore/ClaudeSession.swift", fragment: "write(to: idFile", why: "the session's id"),
        .init(path: "AllInOneIMECore/ClaudeSession.swift", fragment: "Data().write(to: resumableFile)", why: "an empty mark"),
        .init(path: "AllInOneIMECore/ClaudeSession.swift", fragment: "write(to: agentSessionFile", why: "the agent's id of the session"),
        .init(path: "AllInOneIMECore/ICloudSyncFolder.swift", fragment: "try data.write(to: file, options: .atomic)", why: "a synced file in iCloud Drive's folder"),
        .init(path: "AllInOneIMECore/ICloudSyncFolder.swift", fragment: "installation(text, syncDir:", why: "Rime's installation.yaml"),
        .init(path: "AllInOneIMECore/ICloudSyncFolder.swift", fragment: "kept.joined(separator:", why: "Rime's installation.yaml"),
        .init(path: "AllInOneIMECore/PersonalDictionary.swift", fragment: "data.write(to: change.url", why: "Rime's user dictionary, librime reads it"),
        .init(path: "AllInOneIMECore/PersonalDictionary.swift", fragment: "data.write(to: changes[index].url", why: "Rime's user dictionary put back"),
        .init(path: "AllInOneIMECore/PinyinScheme.swift", fragment: "schemaListPatch(wanted)", why: "Rime's default.custom.yaml: schemas"),
        .init(path: "AllInOneIMERime/RimeStartTrail.swift", fragment: "createFile(atPath: url.path", why: "librime's start trail"),
        .init(path: "AllInOneIMERime/RimeStartTrail.swift", fragment: "O_CREAT | O_TRUNC | O_APPEND", why: "librime's start trail"),
        .init(path: "AllInOneIMERime/RimeUserFolder.swift", fragment: "copyItem(at: sharedPatch", why: "Rime's shared files copied"),
        .init(path: "AllInOneIMERime/RimeUserFolder.swift", fragment: "write(to: record, options: .atomic)", why: "the record of Rime's copies"),
        .init(path: "AllInOneIMERime/RimeUserFolder.swift", fragment: "Data(contentsOf: source).write(to: destination", why: "Rime's shared files copied"),
        .init(path: "AllInOneIMECore/LuaStandIn.swift", fragment: "text.write(to: file, options: .withoutOverwriting)", why: "a pack's Lua stand-in"),
        .init(path: "AllInOneIMECore/LanguagePack.swift", fragment: "copyItem(at: source, to: temporary)", why: "a language pack installed"),
        .init(path: "AllInOneIMECore/LanguagePack.swift", fragment: "encode(manifest).write(to:", why: "a language pack installed"),
        .init(path: "AllInOneIMECore/LanguagePack.swift", fragment: "encode(record).write(to: temporary", why: "a language pack installed"),
        .init(path: "AllInOneIMECore/LanguagePackLibrary.swift", fragment: "createFile(atPath: destination.path", why: "a pack's download"),
        .init(path: "AllInOneIMECore/LanguagePackLibrary.swift", fragment: "FileHandle(forWritingTo: destination)", why: "a pack's download"),
        .init(path: "AllInOneIMECore/PluginLibrary.swift", fragment: "data.write(to: temporary.appendingPathComponent(file))", why: "a plugin installed"),
        .init(path: "AllInOneIMECore/PluginLibrary.swift", fragment: "encode(record).write(to: temporary", why: "a plugin installed"),
        .init(path: "AllInOneIMECore/MarkdownNotes.swift", fragment: "data.write(to: file, options: .withoutOverwriting)", why: "a note saved into the user's folder (a vault)"),
        .init(path: "AllInOneIMECLI/CLI.swift", fragment: "data.write(to: URL(fileURLWithPath: path))", why: "the command line's output, to the user's path"),
        .init(path: "AllInOneIMECore/Platform/Windows/WindowsProcessLauncher.swift", fragment: "CreateFileW(", why: "the NUL device"),
        .init(path: "AllInOneIMEWire/WireServer.swift", fragment: "Data(config.utf8).write(to: url)", why: "test mode's settings, a temporary folder"),
    ]

    @Test func everyOtherWriteOfAFileInSourcesIsKnownNotToBePrivate() throws {
        let lines = try Self.sourceLines()
        try #require(lines.count > 10_000, "setup: Sources/ not found at \(Self.sources.path)")
        let pattern = try NSRegularExpression(pattern:
            #"\.write\(to:|\.write\(toFile:|createFile\(atPath:|FileHandle\(forWriting|FileHandle\(forUpdating|O_CREAT|\bfopen\(|CreateFileW\(|copyItem\("#)
        let writes = lines.filter { line in
            !Self.isThePrivateWrite(line.path)
                && pattern.firstMatch(in: line.text, range: NSRange(line.text.startIndex..., in: line.text)) != nil
        }
        try #require(writes.count > 20, "setup: the scan found almost no write (\(writes.count)): its pattern is wrong")
        let unknown = writes.filter { line in !Self.allowed.contains { $0.path == line.path && line.text.contains($0.fragment) } }
        #expect(unknown.isEmpty, """
            writes of a file that bypass the private write and aren't known to be safe (through `writePrivate`, or onto \
            `allowed` with why): \(unknown.map { "\($0.path):\($0.number): \($0.text)" }.joined(separator: "\n"))
            """)
    }
}

extension Quality079PrivateWritersAcceptanceTests.Writer {
    static let copiedImage = Data("q079 copied image".utf8)
    static let copiedImageID = "bc525dce8c6d52c425f64fc92d4834745bda91c0af73619a554383df843b34c3"

    func copy(into store: ClipboardStore) throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        store.load(limit: 20)
        let recorded: Bool
        if self == .clipboard {
            recorded = store.record("q079 copied", at: date, limit: 20)
        } else {
            let image = ClipboardStore.CopiedImage(png: Self.copiedImage, thumbnail: Data("q079 thumbnail".utf8), width: 4, height: 3)
            recorded = store.record(image, at: date, limit: 20, generation: store.generation)
        }
        store.waitForWrites()
        guard recorded else { throw CocoaError(.fileWriteUnknown) }
    }
}
#endif
