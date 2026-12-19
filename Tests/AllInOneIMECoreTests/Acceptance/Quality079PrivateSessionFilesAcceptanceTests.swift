// POSIX file modes and links only (see Quality079PrivateConfigFilesAcceptanceTests): Windows' private write gives a file
// an access list of the user alone and is a test of its own.
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// PR #17's independent review, finding "Symlinked session files can expose API keys" (Platform/PrivateFiles.swift:35):
/// the files the core GENERATES to hold a credential are written through a link in their place, into the file it points
/// to, with that file's mode. A link to a 0644 file in a folder other accounts can enter puts the user's keys in a 0644
/// temporary file there, then in a 0644 file.
///
/// The generated credential files (every one the core writes; the sources were read for them):
/// - provider-settings.json in the session's folder (`ClaudeSessionStore.writeProviderSettings`): the provider keys of
///   the user's Claude Code settings, `env` holding an API key or AWS keys, `apiKeyHelper`, …
/// - the MCP servers' file (`ClaudeSessionStore.writeMCP`): Claude Code's allinoneime-mcp.json and Kiro's
///   .kiro/agents/allinoneime-mcp.json, a server's `env` or headers holding a token.
/// - (Windows only, not here: `CredentialManagerSecretStore`'s sealed `<UUID>.secret` files, a new name each time.)
/// Not credentials, so not here: the session's id, `resumable`, `agent-session`, context.json (placeholder numbers and
/// answers' fingerprints), CLAUDE.md and the agents' instruction files.
///
/// The decided behaviour (PR #17, round 2): following a link is opt-in, for the user-managed config files only
/// (config.json, jargon.txt: Quality079ConfigLinksAcceptanceTests). A generated credential file is written owner-only,
/// a 0600 file in a 0700 folder, never through a link. Of the two safe outcomes for a link in its place (replace the
/// link with a file of its own; refuse the write) this suite takes the first, the safest that still works: a rename over
/// the link replaces the link itself and never opens the file it points to, and the session still gets its settings and
/// servers (a refused provider-settings write starts Claude Code without the user's provider: their questions could go to
/// another one). So, after the writer runs: the writer succeeded; its path is a plain file (not a link), 0600, holding
/// what the writer writes; the link's target is untouched (its content and its 0644 mode), nothing was ever made in its
/// folder; no file in the test's folder but the writer's own comes to hold the key; the file's folder is 0700.
struct Quality079PrivateSessionFilesAcceptanceTests {
    /// A key that stands for the user's (fake), in the provider settings' `env` and an MCP server's `env`.
    static let key = "q079-FAKE-API-KEY-not-a-real-one"

    static let mcp = SessionMCP([.init(server: MCPServer(name: "docs", transport: .stdio(command: "/bin/echo", args: [],
                                                                                         env: ["TOKEN": key])),
                                       tools: ["search"])])

    /// The user's Claude Code settings: a provider with a key, and settings the session doesn't get.
    static let userSettings = Data("""
    {"env": {"ANTHROPIC_API_KEY": "\(key)", "ANTHROPIC_BASE_URL": "https://gateway.example.com"},
     "hooks": {"Stop": []}, "permissions": {"allow": ["Bash"]}}
    """.utf8)

    /// A file of the user's outside the session's folder that a link may point to: shared on purpose (0644), not theirs
    /// to lose or have changed.
    static let shared = Data("a file of the user's, shared on purpose\n".utf8)

    /// A generated file that holds a credential, and its writer.
    enum CredentialFile: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case providerSettings, claudeMCP, kiroMCP
        var testDescription: String { rawValue }

        /// Where the writer writes it, in the session's folder `directory`.
        func url(in directory: URL) -> URL {
            switch self {
            case .providerSettings: directory.appendingPathComponent("provider-settings.json")
            case .claudeMCP: directory.appendingPathComponent(ClaudeSession.mcpFile)
            case .kiroMCP: directory.appendingPathComponent(".kiro/agents/\(ACPBackend.kiroMCPMode).json")
            }
        }

        /// What the writer writes into it.
        var content: Data {
            switch self {
            case .providerSettings: ClaudeSession.providerSettings(userSettings) ?? Data()
            case .claudeMCP: Data((ClaudeCodeBackend().mcpFiles(mcp).first?.content ?? "").utf8)
            case .kiroMCP: Data((ACPBackend.kiro.mcpFiles(mcp).first?.content ?? "").utf8)
            }
        }

        /// The writer run through its entry point, as a session's start runs it; whether it succeeded (the provider
        /// settings: their file given back for `--settings`; the MCP servers' file: no error).
        func run(_ store: ClaudeSessionStore, user: URL) -> Bool {
            switch self {
            case .providerSettings: store.writeProviderSettings(from: user)?.standardizedFileURL == url(in: store.directory).standardizedFileURL
            case .claudeMCP: (try? store.writeMCP(ClaudeCodeBackend().mcpFiles(mcp))) != nil
            case .kiroMCP: (try? store.writeMCP(ACPBackend.kiro.mcpFiles(mcp))) != nil
            }
        }
    }

    /// One test's folders: the session's (`session`, made when `make`), the user's Claude Code settings (`user`), and a
    /// folder others can enter (`elsewhere`, 0755) with a file of the user's in it (`target`, 0644, `shared`).
    struct Place {
        let root: URL, session: URL, user: URL, elsewhere: URL, target: URL

        init(_ name: String, make: Bool = true) throws {
            let files = FileManager.default
            let made = TestScratch.temporary("aio-q079-session-\(name)-\(UUID().uuidString)", isDirectory: true)
            try files.createDirectory(at: made, withIntermediateDirectories: true)
            // By its path with no link in it (the Mac's /var is one), as a walk of the folder gives its files.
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

        /// A link at `file`'s place in the session's folder, to `target` (its folder made as the writer would).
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

        /// `url`'s path in `root` ("claude-session/provider-settings.json").
        /// (By the root folder's name: a walk may give /var for /private/var, or the other way round.)
        func name(_ url: URL) -> String {
            let parts = url.pathComponents
            guard let at = parts.lastIndex(of: root.lastPathComponent) else { return url.path }
            return parts[(at + 1)...].joined(separator: "/")
        }

        /// Every plain file under `root` that holds the key (its path in `root`) and its mode; a link isn't followed.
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

        /// The writer run with a look at which files hold the key before and after: whether it succeeded, and the files
        /// that hold the key after it and didn't before, other than its own (none, in the safe outcome: the user's
        /// settings.json held it before, and so may the target).
        func run(_ file: CredentialFile) -> (succeeded: Bool, newHolders: [String: Int]) {
            let before = filesHoldingTheKey()
            let succeeded = file.run(store, user: user)
            var after = filesHoldingTheKey().filter { before[$0.key] == nil }
            after[name(file.url(in: session))] = nil
            return (succeeded, after)
        }

        /// The safe outcome of a writer run over a link at `url` (see the suite's comment), each part its own expectation.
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

    /// The writers' content holds the key (else the tests below prove nothing).
    @Test(arguments: CredentialFile.allCases)
    func theWrittenContentHoldsTheKey(_ file: CredentialFile) {
        // A control: passes today.
        #expect(String(decoding: file.content, as: UTF8.self).contains(Self.key), "\(file) doesn't hold the key: the setup is wrong")
    }

    // MARK: - A link in place of a credential file

    /// The finding's case: a link at the credential file's place, to a 0644 file in a 0755 folder, and new content to
    /// write. (Fails today: the write follows the link, the key lands in the target, 0644, by way of a 0644 temporary
    /// file in the target's folder; the link stays.)
    @Test(arguments: CredentialFile.allCases)
    func aLinkInPlaceOfACredentialFileIsReplacedNeverFollowed(_ file: CredentialFile) throws {
        let place = try Place("link-\(file.rawValue)")
        let url = try place.link(file)
        place.expectReplacedNotFollowed(file, at: url, run: place.run(file), targetHeld: Self.shared)
    }

    /// The link's target already holds exactly what the writer writes (an earlier run put it there through the link):
    /// the writer's "unchanged" branch. The link is replaced all the same; the target keeps its content and its mode: it
    /// isn't the core's file. (Fails today: the unchanged branch `chmod`s through the link, the target becomes 0600, the
    /// link stays.)
    @Test(arguments: CredentialFile.allCases)
    func aLinkToAFileHoldingTheSameContentIsReplacedAndTheFileLeftAsItIs(_ file: CredentialFile) throws {
        let place = try Place("same-\(file.rawValue)")
        try file.content.write(to: place.target)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: place.target.path)
        let url = try place.link(file)
        place.expectReplacedNotFollowed(file, at: url, run: place.run(file), targetHeld: file.content)
    }

    /// The target's folder can't be written (0555): a write that made its temporary file beside the target fails there;
    /// one that never touches the target's folder (the safe one) succeeds. What shows that nothing, not for a moment,
    /// was made in the target's folder. (Fails today: the write's temporary file is made in the target's folder, so it
    /// fails; the provider settings are nil, `writeMCP` throws.)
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

    // MARK: - The file's folder

    /// What is in the session's folder before the writer runs.
    enum Before: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// No session folder yet (a new user).
        case nothing
        /// An earlier version's folder (0755) and file (0644), holding what the writer writes now.
        case earlierSameContent
        /// The same with other content (the user changed their provider since).
        case earlierOtherContent
        var testDescription: String { rawValue }
    }

    /// Each credential file is 0600 in a 0700 folder after its writer runs: a folder the writer makes is made 0700, a
    /// wider one that is there is narrowed, and so is the file. (Fails today: the session's folder is made, and left, as
    /// `createDirectory` makes folders: 0755 under umask 022.)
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
