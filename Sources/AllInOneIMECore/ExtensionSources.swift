import Crypto
import Foundation

public struct ExtensionSource: Codable, Hashable, Sendable {
    public var url: String
    public var path: String?
    public var branch: String?
    public var pin: String?
    public var autoCheck: Bool
    public var authHint: String?
    public var trustUpdates: Bool

    public init(
        url: String, path: String? = nil, branch: String? = nil, pin: String? = nil, autoCheck: Bool = true,
        authHint: String? = nil, trustUpdates: Bool = false
    ) {
        self.url = url
        self.path = path
        self.branch = branch
        self.pin = pin
        self.autoCheck = autoCheck
        self.authHint = authHint
        self.trustUpdates = trustUpdates
    }

    private enum CodingKeys: String, CodingKey { case url, path, branch, pin, autoCheck, authHint, trustUpdates }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = try c.decode(String.self, forKey: .url)
        func text(_ key: CodingKeys) -> String? {
            (try? c.decodeIfPresent(String.self, forKey: key)).flatMap { $0 }.flatMap { $0.isEmpty ? nil : $0 }
        }
        path = text(.path)
        branch = text(.branch)
        pin = text(.pin)
        autoCheck = (try? c.decodeIfPresent(Bool.self, forKey: .autoCheck)).flatMap { $0 } ?? true
        authHint = text(.authHint)
        trustUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .trustUpdates)).flatMap { $0 } ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(url, forKey: .url)
        try c.encodeIfPresent(path, forKey: .path)
        try c.encodeIfPresent(branch, forKey: .branch)
        try c.encode(pin, forKey: .pin)
        try c.encode(autoCheck, forKey: .autoCheck)
        try c.encodeIfPresent(authHint, forKey: .authHint)
        if trustUpdates { try c.encode(true, forKey: .trustUpdates) }
    }

    static func decodeAll<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, forKey key: Key) -> [ExtensionSource] {
        let sources = (try? c.decodeIfPresent([Lenient].self, forKey: key)).flatMap { $0 }?.compactMap(\.source) ?? []
        var seen = Set<String>()
        return sources.filter { seen.insert($0.url).inserted }
    }

    private struct Lenient: Decodable {
        var source: ExtensionSource?
        init(from decoder: Decoder) throws { source = try? ExtensionSource(from: decoder) }
    }

    public var repositoryName: String { ExtensionSources.repositoryName(url) }
}

public struct ExtensionSourceCommit: Codable, Equatable, Hashable, Sendable {
    public var sha: String
    public var author: String
    public var date: Date?
    public var subject: String

    public init(sha: String, author: String, date: Date?, subject: String) {
        self.sha = sha
        self.author = author
        self.date = date
        self.subject = subject
    }

    public var shortSHA: String { String(sha.prefix(7)) }
}

public struct ExtensionSourceStatus: Codable, Equatable, Sendable {
    public var url: String
    public var trusted: Bool
    public var branch: String?
    public var commit: String?
    public var commitDate: Date?
    public var checked: Date?
    public var error: String?
    public var updates: [ExtensionSourceCommit]
    public var remote: String?
    public var fastForward: Bool

    public init(
        url: String, trusted: Bool = false, branch: String? = nil, commit: String? = nil, commitDate: Date? = nil,
        checked: Date? = nil, error: String? = nil, updates: [ExtensionSourceCommit] = [], remote: String? = nil,
        fastForward: Bool = true
    ) {
        self.url = url
        self.trusted = trusted
        self.branch = branch
        self.commit = commit
        self.commitDate = commitDate
        self.checked = checked
        self.error = error
        self.updates = updates
        self.remote = remote
        self.fastForward = fastForward
    }

    public var shortCommit: String? { commit.map { String($0.prefix(7)) } }

    public static func load(from file: URL) -> [String: ExtensionSourceStatus] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        guard let object = try? OutsideJSON.object(with: data) as? [String: Any] else {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let aside = file.deletingLastPathComponent()
                .appendingPathComponent(file.lastPathComponent + ".bad-" + formatter.string(from: Platform.current.clock.now))
            try? FileManager.default.moveItem(at: file, to: aside)
            return [:]
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var statuses: [String: ExtensionSourceStatus] = [:]
        for (url, entry) in object {
            guard JSONSerialization.isValidJSONObject(entry), let entryData = try? JSONSerialization.data(withJSONObject: entry),
                let status = try? decoder.decode(ExtensionSourceStatus.self, from: entryData)
            else { continue }
            statuses[url] = status
        }
        return statuses
    }

    public static func save(_ statuses: [String: ExtensionSourceStatus], to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(statuses).write(to: file, options: .atomic)
    }
}

public enum ExtensionSourceError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case notHTTPS
    case gitNotInstalled
    case git(String)
    case timedOut(TimeInterval)
    case noBundle(String?)
    case severalBundles([String])
    case alreadyAdded
    case notAdded
    case notTrusted
    case notFastForward
    case invalidRef(String)
    case credentialsInURL
    case outsideClone(String)
    case folderTaken(folder: String, by: String)

    public var errorDescription: String? {
        switch self {
        case let .invalidURL(url): return "Not a Git address (ssh://, git@host:, https:// or file://): \(url)"
        case .notHTTPS: return "Plain http:// isn't used: use https:// or ssh"
        case .gitNotInstalled: return "git needs the Command Line Tools: run xcode-select --install in Terminal"
        case let .git(message): return message
        case let .timedOut(seconds): return "git didn't finish within \(Int(seconds)) seconds"
        case let .noBundle(path): return path.map { "\($0) has no extension.json" } ?? "The repository has no extension.json"
        case let .severalBundles(paths):
            return "Several bundles: pick one of " + paths.map { $0.isEmpty ? "(root)" : $0 }.joined(separator: ", ")
        case .alreadyAdded: return "This source is already added"
        case .notAdded: return "No such source is added"
        case .notTrusted: return "Not reviewed and enabled yet"
        case .notFastForward: return "The repository's history changed (a force push): re-clone it, and review it again"
        case let .invalidRef(ref): return "Not a branch, tag or commit name: \(ref)"
        case .credentialsInURL:
            return "Don't put a user name, password or token in the address: git's credential helper keeps them (git help credential)"
        case let .outsideClone(path): return "\(path) leads out of the repository"
        case let .folderTaken(folder, other):
            return "Its folder, \(folder), is already another source's (\(other)): remove that source first"
        }
    }
}

public struct GitResult: Equatable, Sendable {
    public var status: Int32
    public var output: String
    public var errors: String

    public init(status: Int32, output: String = "", errors: String = "") {
        self.status = status
        self.output = output
        self.errors = errors
    }
}

public protocol GitRunning: Sendable {
    func run(_ arguments: [String], in directory: URL?) async throws -> GitResult
}

public enum ExtensionSources {
    public static var directory: URL {
        CorePaths.dataDir.appendingPathComponent("Sources", isDirectory: true)
    }
    public static let statusFileName = "sources.json"
    public static let timeout: TimeInterval = 60
    public static let firstCheckDelay: TimeInterval = 30
    public static let checkInterval: TimeInterval = 24 * 3600
    public static let fetchDepth = 100
    public static let noHooks = ["-c", "core.hooksPath=/dev/null"]

    public static func validate(_ text: String) throws -> String {
        let url = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = url.lowercased()
        if lower.hasPrefix("http://") { throw ExtensionSourceError.notHTTPS }
        guard !url.isEmpty, !url.hasPrefix("-"),
            !url.contains(where: { $0.isWhitespace || $0.isNewline || $0.asciiValue.map { $0 < 32 } == true })
        else {
            throw ExtensionSourceError.invalidURL(url)
        }
        if lower.hasPrefix("ssh://") || lower.hasPrefix("https://") {
            guard let parsed = URL(string: url), let host = parsed.host, !host.isEmpty, parsed.path.count > 1 else {
                throw ExtensionSourceError.invalidURL(url)
            }
            if lower.hasPrefix("https://"), parsed.user != nil || parsed.password != nil { throw ExtensionSourceError.credentialsInURL }
            return url
        }
        if lower.hasPrefix("file://") {
            guard let parsed = URL(string: url), parsed.isFileURL, parsed.path.count > 1 else { throw ExtensionSourceError.invalidURL(url) }
            return url
        }
        if !lower.contains("://"), let at = url.firstIndex(of: "@"), at > url.startIndex,
            let colon = url[at...].firstIndex(of: ":"), url.index(after: at) < colon, url.index(after: colon) < url.endIndex,
            !url[url.index(after: colon)...].hasPrefix("/"),
            url[..<colon].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-@".contains($0)) })
        {
            return url
        }
        throw ExtensionSourceError.invalidURL(url)
    }

    public static func repositoryName(_ url: String) -> String {
        var path = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = path.lastIndex(of: ":"), !path.contains("://") { path = String(path[path.index(after: colon)...]) }
        while path.hasSuffix("/") { path.removeLast() }
        var name = path.split(separator: "/").last.map(String.init) ?? path
        if name.lowercased().hasSuffix(".git") { name.removeLast(4) }
        return name
    }

    public static func folderName(for url: String) -> String {
        let cleaned = String(
            repositoryName(url).map { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) ? $0 : "-" }
                .drop { $0 == "." || $0 == "-" }.prefix(40))
        let hash = SHA256.hash(data: Data(url.trimmingCharacters(in: .whitespacesAndNewlines).utf8)).prefix(4)
            .map { String(format: "%02x", $0) }.joined()
        return (cleaned.isEmpty ? "source" : cleaned) + "-" + hash
    }

    public static func cloneFolder(for url: String, root: URL = directory) -> URL {
        root.appendingPathComponent(folderName(for: url), isDirectory: true)
    }

    public static func sharingFolder(with url: String, in config: Config) -> ExtensionSource? {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = folderName(for: url).lowercased()
        return config.extensionSources.first {
            $0.url.trimmingCharacters(in: .whitespacesAndNewlines) != url && folderName(for: $0.url).lowercased() == name
        }
    }

    public static func checkFolder(for url: String, in config: Config) throws {
        guard let other = sharingFolder(with: url, in: config) else { return }
        throw ExtensionSourceError.folderTaken(folder: folderName(for: url), by: other.url)
    }

    public static func bundleFolder(for source: ExtensionSource, root: URL = directory) -> URL {
        let clone = cloneFolder(for: source.url, root: root)
        let path = source.path ?? ""
        let parts = CorePaths.components(path).filter { $0 != "." }
        if path.contains("\0") || parts.contains(where: CorePaths.climbs) {
            return clone.appendingPathComponent(invalidBundleFolder, isDirectory: true)
        }
        return parts.isEmpty ? clone : clone.appendingPathComponent(parts.joined(separator: "/"), isDirectory: true)
    }

    static let invalidBundleFolder = ".invalid-bundle-path"

    public static func leavesClone(_ source: ExtensionSource, root: URL = directory) -> Bool {
        let clone = cloneFolder(for: source.url, root: root)
        let bundle = bundleFolder(for: source, root: root)
        if bundle == clone.appendingPathComponent(invalidBundleFolder, isDirectory: true) { return true }
        return !isWithin(comparable(bundle.path), comparable(clone.path))
    }

    public static func sameFolder(_ path: String, _ other: String) -> Bool {
        comparable(path) == comparable(other) || asWritten(path) == asWritten(other)
    }

    public static func isIn(_ path: String, root: URL) -> Bool {
        isWithin(comparable(path), comparable(root.path)) || isWithin(asWritten(path), asWritten(root.path))
    }

    static func isWithin(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    public static func comparable(_ path: String) -> String {
        normalized(((path as NSString).expandingTildeInPath as NSString).standardizingPath, resolvingLinks: true)
    }

    public static func asWritten(_ path: String) -> String {
        normalized(URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path, resolvingLinks: false)
    }

    private static func normalized(_ standardized: String, resolvingLinks: Bool) -> String {
        var path = standardized
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        var existing = path, rest: [String] = []
        while existing.count > 1, !FileManager.default.fileExists(atPath: existing) {
            let parent = (existing as NSString).deletingLastPathComponent
            guard parent != existing else { break }
            rest.insert((existing as NSString).lastPathComponent, at: 0)
            existing = parent
        }
        #if os(Windows)
        if resolvingLinks { existing = URL(fileURLWithPath: existing).resolvingSymlinksInPath().path }
        let unsaid = false
        #else
        if resolvingLinks, let real = realpath(existing, nil) {
            existing = String(cString: real)
            free(real)
        }
        let unsaid = true
        #endif
        let resolved = rest.reduce(existing) { ($0 as NSString).appendingPathComponent($1) }
        let caseSensitive =
            (try? URL(fileURLWithPath: existing).resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?
            .volumeSupportsCaseSensitiveNames ?? unsaid
        return caseSensitive ? resolved : resolved.lowercased()
    }

    public static func loadPath(for source: ExtensionSource, root: URL = directory) -> String {
        ExtensionStore.abbreviated(bundleFolder(for: source, root: root).path)
    }

    public static func gitEnvironment(
        base: [String: String], login: [String: String] = [:],
        sshCommand: String? = nil
    ) -> [String: String] {
        var env = base
        for key in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES"] {
            env[key] = nil
        }
        if let agent = login["SSH_AUTH_SOCK"], !agent.isEmpty { env["SSH_AUTH_SOCK"] = agent }
        if env["GIT_SSH_COMMAND"]?.isEmpty != false, let own = login["GIT_SSH_COMMAND"], !own.isEmpty { env["GIT_SSH_COMMAND"] = own }
        if env["HOME"]?.isEmpty != false { env["HOME"] = NSHomeDirectory() }
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["SSH_ASKPASS_REQUIRE"] = "never"
        env["GIT_ALLOW_PROTOCOL"] = "ssh:https:file"
        return env
    }

    public static func isPlausibleRef(_ ref: String) -> Bool {
        guard !ref.isEmpty, ref.count <= 255, !ref.hasPrefix("-"), !ref.hasPrefix("/"), !ref.hasSuffix("/"), !ref.hasPrefix("."),
            !ref.hasSuffix("."), !ref.hasSuffix(".lock"), !ref.contains(".."), !ref.contains("@{"), !ref.contains("//"), ref != "@"
        else { return false }
        return ref.unicodeScalars.allSatisfy { scalar in
            scalar.value > 32 && scalar.value != 127 && !"~^:?*[\\".unicodeScalars.contains(scalar)
        }
    }

    public static func cloneArguments(url: String, branch: String?, into folder: URL) -> [String] {
        noHooks + ["clone", "--depth", "1", "--single-branch", "--no-tags"] + (branch.map { ["--branch", $0] } ?? [])
            + ["--", url, folder.path]
    }

    public static func fetchArguments(_ ref: String, depth: Int) -> [String] {
        noHooks + ["fetch", "--depth", String(depth), "--no-tags", "--end-of-options", "origin", ref]
    }

    public static func logArguments(_ range: String, limit: Int = 100) -> [String] {
        noHooks + ["log", "-n", String(limit), "--format=%H%x1f%an%x1f%aI%x1f%s", "--end-of-options", range]
    }

    public static func parseLog(_ output: String) -> [ExtensionSourceCommit] {
        let iso = ISO8601DateFormatter()
        return output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 4, fields[0].count >= 7, fields[0].allSatisfy(\.isHexDigit) else { return nil }
            return ExtensionSourceCommit(
                sha: fields[0], author: fields[1], date: iso.date(from: fields[2]),
                subject: fields[3...].joined(separator: "\u{1F}"))
        }
    }

    public static func gitMessage(_ result: GitResult) -> String {
        let text = result.errors.isEmpty ? result.output : result.errors
        let boilerplate: Set<String> = ["please make sure you have the correct access rights", "and the repository exists."]
        let progress = [
            "cloning into", "remote: enumerating", "remote: counting", "remote: compressing", "remote: total",
            "receiving objects", "resolving deltas", "unpacking objects",
        ]
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { line in
            let lower = line.lowercased()
            return line.contains(where: \.isLetter) && !lower.hasPrefix("hint:") && !boilerplate.contains(lower)
                && !progress.contains { lower.hasPrefix($0) }
        }
        func isCause(_ line: String) -> Bool {
            let lower = line.lowercased()
            return lower.hasPrefix("fatal:") || lower.hasPrefix("error:") || lower.hasPrefix("remote:") || lower.contains("denied")
                || lower.contains("failed") || lower.contains("could not") || lower.contains("not found")
        }
        var kept = lines
        if kept.count > maxMessageLines {
            let causes = Array(lines.enumerated().filter { isCause($0.element) }.suffix(maxMessageLines))
            let room = maxMessageLines - causes.count
            let others = room > 0 ? Array(lines.enumerated().filter { !isCause($0.element) }.suffix(room)) : []
            kept = (causes + others).sorted { $0.offset < $1.offset }.map(\.element)
        }
        let message = kept.map { $0.count > 300 ? String($0.prefix(299)) + "…" : $0 }.joined(separator: "\n")
        return message.isEmpty ? "git failed (exit status \(result.status))" : message
    }

    public static let maxMessageLines = 8

    public static func bundleFolders(in clone: URL, depth: Int = 4) -> [String] {
        let fm = FileManager.default
        var found: [String] = []
        func visit(_ folder: URL, _ relative: String, _ level: Int) {
            if fm.fileExists(atPath: folder.appendingPathComponent(ExtensionBundle.manifestName).path) { found.append(relative) }
            guard level < depth, let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return }
            for name in names.sorted() where !name.hasPrefix(".") && name != "node_modules" {
                let child = folder.appendingPathComponent(name)
                var isFolder: ObjCBool = false
                guard (try? child.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true,
                    fm.fileExists(atPath: child.path, isDirectory: &isFolder), isFolder.boolValue
                else { continue }
                visit(child, relative.isEmpty ? name : relative + "/" + name, level + 1)
            }
        }
        visit(clone, "", 0)
        return found
    }

    public static func resolveBundlePath(_ path: String?, in clone: URL) throws -> String {
        if let path, !path.isEmpty {
            let parts = CorePaths.components(path).filter { $0 != "." }
            let cleaned = parts.joined(separator: "/")
            guard !path.contains("\0"), !parts.contains(where: CorePaths.climbs),
                FileManager.default.fileExists(
                    atPath: clone.appendingPathComponent(cleaned).appendingPathComponent(ExtensionBundle.manifestName).path)
            else { throw ExtensionSourceError.noBundle(path) }
            guard isInside(clone.appendingPathComponent(cleaned), clone) else { throw ExtensionSourceError.outsideClone(cleaned) }
            return cleaned
        }
        let found = bundleFolders(in: clone)
        switch found.count {
        case 0: throw ExtensionSourceError.noBundle(nil)
        case 1: return found[0]
        default: throw ExtensionSourceError.severalBundles(found)
        }
    }

    public static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let base = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return path == base || path.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }

    public static func shouldCheck(_ source: ExtensionSource, status: ExtensionSourceStatus?, automatic: Bool) -> Bool {
        guard source.pin == nil, let status, status.trusted, status.url == source.url else { return false }
        return !automatic || source.autoCheck
    }

    public static func isTrusted(_ source: ExtensionSource, _ status: ExtensionSourceStatus?) -> Bool {
        status?.trusted == true && status?.url == source.url
    }

    public static func enable(_ source: ExtensionSource, in config: inout Config, root: URL = directory) {
        if let index = config.extensionSources.firstIndex(where: { $0.url == source.url }) {
            var source = source
            let had = config.extensionSources[index]
            source.authHint = source.authHint ?? had.authHint
            source.autoCheck = had.autoCheck
            source.trustUpdates = had.trustUpdates
            config.extensionSources[index] = source
        } else {
            config.extensionSources.append(source)
        }
        if !isEnabled(source, in: config, root: root) { config.extensionFolders.append(loadPath(for: source, root: root)) }
    }

    public static func remove(_ source: ExtensionSource, from config: inout Config, root: URL = directory) {
        config.extensionSources.removeAll { $0.url == source.url }
        let full = comparable(bundleFolder(for: source, root: root).path)
        config.extensionFolders.removeAll { comparable($0) == full }
    }

    public static func untrustedFolders(in config: Config, statuses: [String: ExtensionSourceStatus], root: URL = directory) -> [String] {
        let trusted = config.extensionSources.filter { isTrusted($0, statuses[$0.url]) }.map { bundleFolder(for: $0, root: root).path }
        let (resolved, written) = (Set(trusted.map(comparable)), Set(trusted.map(asWritten)))
        return config.extensionFolders.filter { path in
            isIn(path, root: root) && !resolved.contains(comparable(path)) && !written.contains(asWritten(path))
        }
    }

    public static func loadFolders(
        _ config: Config, found: [String], statuses: [String: ExtensionSourceStatus],
        root: URL = directory
    ) -> [ExtensionStore.Folder] {
        Platform.current.files.recoverInterruptedSwaps(in: root)
        let base = comparable(root.path)
        let untrusted = Set(untrustedFolders(in: config, statuses: statuses, root: root).map(comparable))
        let outside = config.extensionSources.filter { leavesClone($0, root: root) }.map { bundleFolder(for: $0, root: root).path }
        return ExtensionStore.folders(config, found: found).compactMap { folder in
            let path = comparable(folder.path)
            guard !untrusted.contains(path), !outside.contains(where: { sameFolder(folder.url.path, $0) }) else { return nil }
            var folder = folder
            if path != base, isIn(folder.url.path, root: root) { folder.bundleOnly = true }
            return folder
        }
    }

    @discardableResult
    public static func quarantine(_ config: inout Config, statuses: [String: ExtensionSourceStatus], root: URL = directory) -> [String] {
        let untrusted = untrustedFolders(in: config, statuses: statuses, root: root)
        if !untrusted.isEmpty { config.extensionFolders.removeAll { untrusted.contains($0) } }
        return untrusted
    }

    @discardableResult
    public static func quarantineConfigFile(
        at url: URL, statuses: [String: ExtensionSourceStatus],
        root: URL = directory
    ) throws -> [String] {
        let before = try Config.load(from: url)
        var config = before
        let removed = quarantine(&config, statuses: statuses, root: root)
        guard !removed.isEmpty else { return [] }
        try AIConfig.writing(config, from: before, keys: AIConfig.changedKeys(before, config), at: url)
        return removed
    }

    public static func enableInConfigFile(
        _ source: ExtensionSource, at url: URL,
        quarantining statuses: [String: ExtensionSourceStatus], root: URL = directory
    ) throws {
        let before = try Config.load(from: url)
        var config = before
        quarantine(&config, statuses: statuses, root: root)
        enable(source, in: &config, root: root)
        try AIConfig.writing(config, from: before, keys: AIConfig.changedKeys(before, config), at: url)
    }

    public static func isEnabled(_ source: ExtensionSource, in config: Config, root: URL = directory) -> Bool {
        let full = comparable(bundleFolder(for: source, root: root).path)
        return config.extensionFolders.contains { comparable($0) == full }
    }
}

public struct ExtensionSourceReview: Equatable, Sendable {
    public struct Command: Equatable, Sendable {
        public var name: String
        public var title: String
        public var description: String?
        public var output: ScriptCommand.Output
        public var background: Bool
        public var program: String
        public var hidden: ScriptCommand.Problem?
        public var leavesRepository: String? = nil
        public var status: String? = nil
    }

    public struct Snippet: Equatable, Sendable {
        public var name: String
        public var text: String
        public var hidden: ScriptCommand.Problem?
    }

    public var url: String
    public var commit: String?
    public var commitDate: Date?
    public var path: String
    public var bundle: ExtensionBundle?
    public var problem: ScriptCommand.Problem?
    public var commands: [Command]
    public var snippets: [Snippet] = []
    public var skipped: [ExtensionStore.Skipped]

    public var preferences: [ExtensionBundle.Preference] { bundle?.preferences ?? [] }
    public var programs: [String] {
        var seen = Set<String>()
        return commands.flatMap { [$0.program] + ($0.status.map { [$0] } ?? []) }.filter { seen.insert($0).inserted }
    }

    public static func make(
        bundleFolder: URL, path: String, url: String, commit: String?, commitDate: Date?, config: Config,
        plugins: [InstalledPlugin] = [], found: [String] = [], repository: URL? = nil
    ) -> ExtensionSourceReview {
        let folder = bundleFolder.standardizedFileURL
        let prefix = folder.path + "/"
        var folders = ExtensionStore.folders(config, found: found).filter { $0.url.standardizedFileURL.path != folder.path }
        folders.append(ExtensionStore.Folder(path: folder.path, found: false, bundleOnly: true))
        let index = ExtensionStore.load(folders, cache: ExtensionCache())
        let bundle = index.bundles.first { $0.folder.standardizedFileURL.path == folder.path }
        let mine = index.skipped.filter { $0.file.standardizedFileURL.path.hasPrefix(prefix) }
        let manifest = folder.appendingPathComponent(ExtensionBundle.manifestName).path
        let problem = bundle == nil ? mine.first { $0.file.standardizedFileURL.path == manifest }?.problem ?? .badBundle(.notJSON) : nil
        let enabled = index.enabled(config.disabledExtensions)
        let enabledSnippets = index.enabledSnippets(config.disabledExtensions)
        let hidden = Dictionary(
            AllInOneIMECore.Command.hiddenScripts(
                enabled, custom: config.customCommands, plugins: plugins,
                snippets: enabledSnippets, absent: config.absentAddons
            )
            .map { ($0.script.id, ScriptCommand.Problem.nameTaken($0.script.name, by: $0.owner)) },
            uniquingKeysWith: { (a: ScriptCommand.Problem, _: ScriptCommand.Problem) in a })
        let hiddenSnippets = Dictionary(
            AllInOneIMECore.Command.hiddenSnippets(
                enabledSnippets, scripts: enabled, custom: config.customCommands,
                plugins: plugins, absent: config.absentAddons
            )
            .map { ($0.snippet.id, ScriptCommand.Problem.nameTaken($0.snippet.name, by: $0.owner)) },
            uniquingKeysWith: { (a: ScriptCommand.Problem, _: ScriptCommand.Problem) in a })
        let snippets: [Snippet] =
            bundle.map { bundle in
                index.snippets.filter { $0.bundle == bundle.name }.map { snippet in
                    let off = config.disabledExtensions.contains(bundle.name) || config.disabledExtensions.contains(snippet.id)
                    let row = AllInOneIMECore.Command(name: snippet.name, kind: .snippet, custom: snippet.definition).snippetRowText ?? ""
                    return Snippet(name: snippet.name, text: row, hidden: off ? nil : hiddenSnippets[snippet.id])
                }
            } ?? []
        let commands = index.commands.filter { $0.file.standardizedFileURL.path.hasPrefix(prefix) }.map { command in
            func shown(_ launch: [String]) -> String {
                launch.map { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : $0 }.joined(separator: " ")
            }
            let program = shown(command.launch)
            let off = bundle.map { config.disabledExtensions.contains($0.name) } == true || config.disabledExtensions.contains(command.id)
            let outside = ExtensionSources.isInside(command.file, repository ?? folder) ? nil : command.file.resolvingSymlinksInPath().path
            return Command(
                name: command.name, title: command.title, description: command.description, output: command.output,
                background: command.background, program: program, hidden: off ? nil : hidden[command.id],
                leavesRepository: outside, status: command.status.map { shown($0.launch) })
        }
        return ExtensionSourceReview(
            url: url, commit: commit, commitDate: commitDate, path: path, bundle: bundle, problem: problem,
            commands: commands, snippets: snippets, skipped: bundle == nil ? [] : mine)
    }

    public var summary: [String] { summary(describe: { problem, _ in "\(problem)" }) }

    public func summary(describe: (ScriptCommand.Problem, URL) -> String) -> [String] {
        var lines: [String] = []
        lines.append("source:      \(url)" + (path.isEmpty ? "" : " (\(path))"))
        if let commit {
            let date = commitDate.map { " " + ISO8601DateFormatter().string(from: $0) } ?? ""
            lines.append("commit:      \(commit.prefix(7))\(date)")
        }
        lines.append("WARNING:     This source isn't signed: it will run programs from \(url).")
        if let problem {
            let manifest = URL(fileURLWithPath: path.isEmpty ? ExtensionBundle.manifestName : path + "/" + ExtensionBundle.manifestName)
            lines.append("bundle:      can't be loaded: " + describe(problem, manifest))
        }
        if let bundle {
            lines.append(
                "bundle:      \(bundle.name) — \(bundle.title)" + (bundle.version.map { " \($0)" } ?? "")
                    + (bundle.author.map { " by \($0)" } ?? ""))
            if let description = bundle.description { lines.append("             \(description)") }
        }
        for command in commands {
            let hidden = command.hidden.map { "  [hidden: " + describe($0, URL(fileURLWithPath: command.program)) + "]" } ?? ""
            lines.append(
                "command:     @\(command.name) — \(command.title) (\(command.output.rawValue)\(command.background ? ", background" : ""))\(hidden)"
            )
            if let description = command.description { lines.append("             \(description)") }
            lines.append("  runs:      \(command.program)")
            if let status = command.status { lines.append("  status:    \(status)") }
            if let target = command.leavesRepository {
                lines.append("  WARNING:   its script is a link out of the repository, to \(target)")
            }
        }
        for snippet in snippets {
            let hidden = snippet.hidden.map { "  [hidden: " + describe($0, URL(fileURLWithPath: ExtensionBundle.manifestName)) + "]" } ?? ""
            lines.append("snippet:     @\(snippet.name) — \(snippet.text) (inserts text, runs nothing)\(hidden)")
        }
        for preference in preferences {
            lines.append("preference:  \(preference.name) (\(preference.kind.rawValue)\(preference.required ? ", required" : ""))")
        }
        for skipped in skipped {
            lines.append("skipped:     \(skipped.file.lastPathComponent): " + describe(skipped.problem, skipped.file))
        }
        return lines
    }
}

public struct ExtensionSourceManager: Sendable {
    public var root: URL
    public var git: any GitRunning
    public var now: @Sendable () -> Date
    public var trashItem: @Sendable (URL) throws -> Void

    public init(
        root: URL = ExtensionSources.directory, git: any GitRunning,
        now: @escaping @Sendable () -> Date = { [clock = Platform.current.clock] in clock.now },
        trashItem: @escaping @Sendable (URL) throws -> Void = { [files = Platform.current.files] in try files.trash($0) }
    ) {
        self.root = root
        self.git = git
        self.now = now
        self.trashItem = trashItem
    }

    public var statusFile: URL { root.appendingPathComponent(ExtensionSources.statusFileName) }
    public var stagingFolder: URL { root.appendingPathComponent(".staging", isDirectory: true) }

    public func statuses() -> [String: ExtensionSourceStatus] { ExtensionSourceStatus.load(from: statusFile) }
    public func save(_ statuses: [String: ExtensionSourceStatus]) throws { try ExtensionSourceStatus.save(statuses, to: statusFile) }

    public struct Clone: Equatable, Sendable {
        public var folder: URL
        public var status: ExtensionSourceStatus
        public var bundles: [String]
    }

    public func stage(_ source: ExtensionSource) async throws -> Clone {
        let url = try ExtensionSources.validate(source.url)
        if let branch = source.branch { try await checkRef(branch) }
        if let pin = source.pin { try await checkRef(pin) }
        let fm = FileManager.default
        try fm.createDirectory(at: stagingFolder, withIntermediateDirectories: true)
        let folder = stagingFolder.appendingPathComponent(
            "\(ExtensionSources.folderName(for: url))-\(UUID().uuidString.prefix(8))", isDirectory: true)
        do {
            try await call(ExtensionSources.cloneArguments(url: url, branch: source.branch, into: folder), in: root)
            if let pin = source.pin { try await checkout(pin, in: folder) }
            var status = ExtensionSourceStatus(url: url, checked: now())
            let branch = try await call(ExtensionSources.noHooks + ["rev-parse", "--abbrev-ref", "HEAD"], in: folder).output
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if branch == "HEAD" || branch.isEmpty {
                status.branch = source.branch
            } else {
                try await checkRef(branch)
                status.branch = branch
            }
            (status.commit, status.commitDate) = try await currentCommit(of: folder)
            return Clone(folder: folder, status: status, bundles: ExtensionSources.bundleFolders(in: folder))
        } catch {
            try? fm.removeItem(at: folder)
            removeStagingIfEmpty()
            throw error
        }
    }

    public func install(_ staged: Clone) throws -> Clone {
        let destination = ExtensionSources.cloneFolder(for: staged.status.url, root: root)
        try PluginLibrary.moveIntoPlace(staged.folder, destination)
        removeStagingIfEmpty()
        return Clone(folder: destination, status: staged.status, bundles: staged.bundles)
    }

    public func discard(_ staged: Clone) {
        guard ExtensionSources.isInside(staged.folder, stagingFolder),
            staged.folder.standardizedFileURL != stagingFolder.standardizedFileURL
        else { return }
        try? FileManager.default.removeItem(at: staged.folder)
        removeStagingIfEmpty()
    }

    public func clone(_ source: ExtensionSource) async throws -> Clone {
        try install(try await stage(source))
    }

    public func removeLeftovers(olderThan age: TimeInterval = 3600) {
        let fm = FileManager.default
        func old(_ url: URL) -> Bool {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return date.map { now().timeIntervalSince($0) >= age } ?? true
        }
        for name in (try? fm.contentsOfDirectory(atPath: stagingFolder.path)) ?? [] {
            let staged = stagingFolder.appendingPathComponent(name)
            if old(staged) { try? fm.removeItem(at: staged) }
        }
        removeStagingIfEmpty()
        for name in (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        where (name.hasPrefix(".tmp-") || name.hasPrefix(".old-")) && SystemFileOps.swappedName(name) == nil {
            let leftover = root.appendingPathComponent(name)
            if old(leftover) { try? fm.removeItem(at: leftover) }
        }
    }

    private func removeStagingIfEmpty() {
        SystemFileOps.removeIfEmpty(stagingFolder)
    }

    public func check(_ source: ExtensionSource, _ status: ExtensionSourceStatus) async throws -> ExtensionSourceStatus {
        var status = status
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let (remote, head) = try await fetch(source, status, in: folder)
        status.remote = remote == head ? nil : remote
        if remote == head {
            status.updates = []
            status.fastForward = true
        } else {
            status.fastForward = try await isAncestor(head, of: remote, in: folder)
            let range = status.fastForward ? "\(head)..\(remote)" : remote
            status.updates = ExtensionSources.parseLog(
                try await call(
                    ExtensionSources.logArguments(range, limit: status.fastForward ? 100 : 20),
                    in: folder
                ).output)
        }
        status.checked = now()
        status.error = nil
        return status
    }

    public func update(_ source: ExtensionSource, _ status: ExtensionSourceStatus) async throws -> ExtensionSourceStatus {
        var status = status
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let (remote, head) = try await fetch(source, status, in: folder)
        if remote != head {
            guard try await isAncestor(head, of: remote, in: folder) else {
                status.fastForward = false
                throw ExtensionSourceError.notFastForward
            }
            try await call(ExtensionSources.noHooks + ["reset", "-q", "--hard", "--end-of-options", remote], in: folder)
        }
        (status.commit, status.commitDate) = try await currentCommit(of: folder)
        status.updates = []
        status.remote = nil
        status.fastForward = true
        status.checked = now()
        status.error = nil
        return status
    }

    public func reclone(_ source: ExtensionSource, _ status: ExtensionSourceStatus) async throws -> ExtensionSourceStatus {
        let staged = try await stage(source)
        do {
            _ = try ExtensionSources.resolveBundlePath(source.path, in: staged.folder)
            let installed = try install(staged)
            var fresh = installed.status
            fresh.trusted = status.trusted
            return fresh
        } catch {
            discard(staged)
            throw error
        }
    }

    public func pin(_ source: ExtensionSource, to pin: String, _ status: ExtensionSourceStatus) async throws -> ExtensionSourceStatus {
        var status = status
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        try await checkRef(pin)
        try await checkout(pin, in: folder)
        (status.commit, status.commitDate) = try await currentCommit(of: folder)
        status.updates = []
        status.remote = nil
        status.fastForward = true
        status.error = nil
        return status
    }

    public func trash(_ source: ExtensionSource) throws {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try trashItem(folder)
    }

    public func discard(_ source: ExtensionSource) {
        try? FileManager.default.removeItem(at: ExtensionSources.cloneFolder(for: source.url, root: root))
    }

    public func checkRef(_ ref: String) async throws {
        guard ExtensionSources.isPlausibleRef(ref) else { throw ExtensionSourceError.invalidRef(ref) }
        let result = try await git.run(ExtensionSources.noHooks + ["check-ref-format", "--branch", ref], in: nil)
        guard result.status == 0 else { throw ExtensionSourceError.invalidRef(ref) }
    }

    private func fetch(_ source: ExtensionSource, _ status: ExtensionSourceStatus, in folder: URL) async throws -> (
        remote: String, head: String
    ) {
        let ref = source.branch ?? status.branch ?? "HEAD"
        if ref != "HEAD" { try await checkRef(ref) }
        try await call(ExtensionSources.fetchArguments(ref, depth: ExtensionSources.fetchDepth), in: folder)
        let remote = try await revision("FETCH_HEAD^{commit}", in: folder)
        let head = try await revision("HEAD", in: folder)
        return (remote, head)
    }

    private func checkout(_ ref: String, in folder: URL) async throws {
        try await checkRef(ref)
        do {
            try await call(ExtensionSources.fetchArguments(ref, depth: 1), in: folder)
            try await call(
                ExtensionSources.noHooks + ["checkout", "-q", "--detach", "--end-of-options", "FETCH_HEAD^{commit}"], in: folder)
        } catch let error as ExtensionSourceError where ref.count >= 7 && ref.allSatisfy(\.isHexDigit) {
            guard case .git = error else { throw error }
            try await call(ExtensionSources.noHooks + ["fetch", "--unshallow", "--no-tags", "--end-of-options", "origin"], in: folder)
            try await call(ExtensionSources.noHooks + ["checkout", "-q", "--detach", "--end-of-options", ref + "^{commit}"], in: folder)
        }
    }

    private func currentCommit(of folder: URL) async throws -> (String, Date?) {
        let line = try await call(ExtensionSources.noHooks + ["show", "-s", "--format=%H%x1f%cI", "HEAD"], in: folder).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fields = line.split(separator: "\u{1F}").map(String.init)
        return (fields.first ?? line, fields.count > 1 ? ISO8601DateFormatter().date(from: fields[1]) : nil)
    }

    private func revision(_ ref: String, in folder: URL) async throws -> String {
        try await call(ExtensionSources.noHooks + ["rev-parse", "--verify", "-q", ref], in: folder).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isAncestor(_ commit: String, of descendant: String, in folder: URL) async throws -> Bool {
        let result = try await git.run(
            ExtensionSources.noHooks + ["merge-base", "--is-ancestor", "--end-of-options", commit, descendant], in: folder)
        return result.status == 0
    }

    @discardableResult
    private func call(_ arguments: [String], in folder: URL) async throws -> GitResult {
        let result = try await git.run(arguments, in: folder)
        guard result.status == 0 else { throw ExtensionSourceError.git(ExtensionSources.gitMessage(result)) }
        return result
    }
}
