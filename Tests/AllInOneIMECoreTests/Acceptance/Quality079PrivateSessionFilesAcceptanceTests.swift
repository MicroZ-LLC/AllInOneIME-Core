#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079PrivateSessionFilesAcceptanceTests {
    static let key = "q079-FAKE-API-KEY-not-a-real-one"

    static let mcp = SessionMCP([.init(server: MCPServer(name: "docs", transport: .stdio(command: "/bin/echo", args: [],
                                                                                         env: ["TOKEN": key])),
                                       tools: ["search"])])

    static let userSettings = Data("""
    {"env": {"ANTHROPIC_API_KEY": "\(key)", "ANTHROPIC_BASE_URL": "https://gateway.example.com"},
     "hooks": {"Stop": []}, "permissions": {"allow": ["Bash"]}}
    """.utf8)

    static let shared = Data("a file of the user's, shared on purpose\n".utf8)

    enum CredentialFile: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case providerSettings, claudeMCP, kiroMCP
        var testDescription: String { rawValue }

        func url(in directory: URL) -> URL {
            switch self {
            case .providerSettings: directory.appendingPathComponent("provider-settings.json")
            case .claudeMCP: directory.appendingPathComponent(ClaudeSession.mcpFile)
            case .kiroMCP: directory.appendingPathComponent(".kiro/agents/\(ACPBackend.kiroMCPMode).json")
            }
        }

        var content: Data {
            switch self {
            case .providerSettings: ClaudeSession.providerSettings(userSettings) ?? Data()
            case .claudeMCP: Data((ClaudeCodeBackend().mcpFiles(mcp).first?.content ?? "").utf8)
            case .kiroMCP: Data((ACPBackend.kiro.mcpFiles(mcp).first?.content ?? "").utf8)
            }
        }

        func run(_ store: ClaudeSessionStore, user: URL) -> Bool {
            switch self {
            case .providerSettings: store.writeProviderSettings(from: user)?.standardizedFileURL == url(in: store.directory).standardizedFileURL
            case .claudeMCP: (try? store.writeMCP(ClaudeCodeBackend().mcpFiles(mcp))) != nil
            case .kiroMCP: (try? store.writeMCP(ACPBackend.kiro.mcpFiles(mcp))) != nil
            }
        }
    }

    struct Place {
        let root: URL, session: URL, user: URL, elsewhere: URL, target: URL

        init(_ name: String, make: Bool = true) throws {
            let files = FileManager.default
            let made = TestScratch.temporary("aio-q079-session-\(name)-\(UUID().uuidString)", isDirectory: true)
            try files.createDirectory(at: made, withIntermediateDirectories: true)
            root = realpath(made.path, nil).map { real in
                defer { free(real) }
                return URL(fileURLWithPath: String(cString: real), isDirectory: true)
            } ?? made
            session = root.appendingPathComponent("claude-session", isDirectory: true)
            elsewhere = root.appendingPathComponent("elsewhere", isDirectory: true)
            target = elsewhere.appendingPathComponent("shared.json")
            user = root.appendingPathComponent("dot-claude/settings.json")
            try files.createDirectory(at: user.deletingLastPathComponent(), withIntermediateDirectories: true)
            try userSettings.write(to: user)
            try files.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: elsewhere.path)
            try shared.write(to: target)
            try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
            if make { try files.createDirectory(at: session, withIntermediateDirectories: true) }
        }

        var store: ClaudeSessionStore { ClaudeSessionStore(directory: session, files: []) }

        func link(_ file: CredentialFile) throws -> URL {
            let url = file.url(in: session)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
            try #require(Self.isLink(url), "setup: no link at \(url.lastPathComponent)")
            return url
        }

        static func isLink(_ url: URL) -> Bool {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeSymbolicLink
        }

        static func isPlainFile(_ url: URL) -> Bool {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeRegular
        }

        func name(_ url: URL) -> String {
            let parts = url.pathComponents
            guard let at = parts.lastIndex(of: root.lastPathComponent) else { return url.path }
            return parts[(at + 1)...].joined(separator: "/")
        }

        func filesHoldingTheKey() -> [String: Int] {
            var found: [String: Int] = [:]
            let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
            while let url = walker?.nextObject() as? URL {
                guard Self.isPlainFile(url), let data = try? Data(contentsOf: url),
                      String(decoding: data, as: UTF8.self).contains(key) else { continue }
                found[name(url)] = mode(url) ?? -1
            }
            return found
        }

        func run(_ file: CredentialFile) -> (succeeded: Bool, newHolders: [String: Int]) {
            let before = filesHoldingTheKey()
            let succeeded = file.run(store, user: user)
            var after = filesHoldingTheKey().filter { before[$0.key] == nil }
            after[name(file.url(in: session))] = nil
            return (succeeded, after)
        }

        func expectReplacedNotFollowed(_ file: CredentialFile, at url: URL, run: (succeeded: Bool, newHolders: [String: Int]),
                                       targetHeld: Data, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(run.succeeded, "\(file): the write failed (the session gets no \(file))", sourceLocation: sourceLocation)
            #expect(!Self.isLink(url) && Self.isPlainFile(url),
                    "\(file): \(url.lastPathComponent) is still a link (to \(String(describing: try? FileManager.default.destinationOfSymbolicLink(atPath: url.path))))",
                    sourceLocation: sourceLocation)
            #expect(mode(url) == 0o600, "\(file): its file is \(octal(mode(url)))", sourceLocation: sourceLocation)
            #expect((try? Data(contentsOf: url)) == file.content, "\(file): its file doesn't hold what the writer writes",
                    sourceLocation: sourceLocation)
            #expect((try? Data(contentsOf: target)) == targetHeld, "\(file): the link's target was written: it now holds \(String(decoding: (try? Data(contentsOf: target)) ?? Data(), as: UTF8.self).prefix(80))",
                    sourceLocation: sourceLocation)
            #expect(mode(target) == 0o644, "\(file): the link's target's mode was changed to \(octal(mode(target)))",
                    sourceLocation: sourceLocation)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: elsewhere.path)) ?? []
            #expect(names == [target.lastPathComponent], "\(file): something was made in the target's folder: \(names)",
                    sourceLocation: sourceLocation)
            #expect(run.newHolders.isEmpty,
                    "\(file): the key is now in another file: \(run.newHolders.sorted { $0.key < $1.key }.map { "\($0.key) \(octal($0.value))" })",
                    sourceLocation: sourceLocation)
        }
    }

    static func mode(_ url: URL) -> Int? { (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }
    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }

    @Test(arguments: CredentialFile.allCases)
    func theWrittenContentHoldsTheKey(_ file: CredentialFile) {
        #expect(String(decoding: file.content, as: UTF8.self).contains(Self.key), "\(file) doesn't hold the key: the setup is wrong")
    }

    @Test(arguments: CredentialFile.allCases)
    func aLinkInPlaceOfACredentialFileIsReplacedNeverFollowed(_ file: CredentialFile) throws {
        let place = try Place("link-\(file.rawValue)")
        let url = try place.link(file)
        place.expectReplacedNotFollowed(file, at: url, run: place.run(file), targetHeld: Self.shared)
    }

    @Test(arguments: CredentialFile.allCases)
    func aLinkToAFileHoldingTheSameContentIsReplacedAndTheFileLeftAsItIs(_ file: CredentialFile) throws {
        let place = try Place("same-\(file.rawValue)")
        try file.content.write(to: place.target)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: place.target.path)
        let url = try place.link(file)
        place.expectReplacedNotFollowed(file, at: url, run: place.run(file), targetHeld: file.content)
    }

    @Test(arguments: CredentialFile.allCases)
    func aLinkToAFileInAFolderThatCantBeWrittenIsStillReplaced(_ file: CredentialFile) throws {
        let place = try Place("locked-\(file.rawValue)")
        let url = try place.link(file)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place.elsewhere.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: place.elsewhere.path) }
        let run = place.run(file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: place.elsewhere.path)
        place.expectReplacedNotFollowed(file, at: url, run: run, targetHeld: Self.shared)
    }

    enum Before: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case nothing
        case earlierSameContent
        case earlierOtherContent
        var testDescription: String { rawValue }
    }

    @Test(arguments: CredentialFile.allCases, Before.allCases)
    func aCredentialFileIsTheUsersOnlyInAFolderOfTheUsersOnly(_ file: CredentialFile, _ before: Before) throws {
        let place = try Place("folder-\(file.rawValue)-\(before.rawValue)", make: before != .nothing)
        let url = file.url(in: place.session)
        let folder = url.deletingLastPathComponent()
        if before != .nothing {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for made in Set([place.session, folder]) {
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: made.path)
            }
            try (before == .earlierSameContent ? file.content : Data(#"{"env": {"OLD": "1"}}"#.utf8)).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        }
        #expect(file.run(place.store, user: place.user), "\(file): the write failed")
        #expect((try? Data(contentsOf: url)) == file.content, "\(file): its file doesn't hold what the writer writes")
        #expect(Self.mode(url) == 0o600, "\(file) (\(before)): its file is \(Self.octal(Self.mode(url)))")
        #expect(Self.mode(folder) == 0o700, "\(file) (\(before)): its folder (\(folder.lastPathComponent)) is \(Self.octal(Self.mode(folder)))")
    }
}
#endif
