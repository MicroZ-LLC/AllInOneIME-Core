import Crypto
import Foundation

extension CompletionDeclaration {
    static func extensionSource(_ json: String, name: String, title: String) -> Result<CompletionSource, CompletionRefusal> {
        func refuse(_ reason: String) -> Result<CompletionSource, CompletionRefusal> {
            .failure(CompletionRefusal(name: name, reason: reason))
        }
        guard let object = try? OutsideJSON.object(with: Data(json.utf8), options: [.fragmentsAllowed]),
              case var .object(fields)? = JSON(object) else { return refuse(tr("completion 必须是 JSON 对象", "completion must be a JSON object")) }
        fields["name"] = .string(name)
        fields["title"] = .string(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : title)
        let read = read(.array([.object(fields)]), type: .script, timeoutSeconds: nil)
        if let source = read.sources.first { return .success(source) }
        return .failure(read.refused.first ?? CompletionRefusal(name: name, reason: tr("不是补全来源", "not a completion source")))
    }
}

extension CompletionSourceKey {
    public static let scriptExtensions = "script-extensions"

    public init(extension command: ScriptCommand) {
        self.init(extensionCommand: command.id)
    }

    public init(extensionCommand id: String) {
        self.init(plugin: Self.scriptExtensions, source: id)
    }

    public var isScriptExtension: Bool { plugin == Self.scriptExtensions }
}

public enum ExtensionDigest {
    public static let maxFiles = 2_000
    public static let maxBytes = 20_000_000
    public static let maxEntries = 10_000
    public static let tooLarge = "too-large"

    public static func of(_ command: ScriptCommand, root: URL = ExtensionSources.directory,
                          sha256: (URL) -> String? = PluginStore.sha256(of:)) -> String? {
        if let clone = repositoryFolder(of: command, root: root) { return repository(clone, sha256: sha256) }
        guard command.source.bundleName != nil else { return sha256(command.file) }
        return folder(command.extensionDirectory, sha256: sha256)
    }

    public static func repositoryFolder(of command: ScriptCommand, root: URL = ExtensionSources.directory) -> URL? {
        let folder = command.extensionDirectory.path
        func found(_ path: String, _ base: String) -> URL? {
            if path == base { return root }
            if path.hasPrefix(base + "/"), let first = path.dropFirst(base.count + 1).split(separator: "/").first {
                return root.appendingPathComponent(String(first), isDirectory: true)
            }
            return nil
        }
        return found(ExtensionSources.asWritten(folder), ExtensionSources.asWritten(root.path))
            ?? found(ExtensionSources.comparable(folder), ExtensionSources.comparable(root.path))
    }

    public static func folder(_ folder: URL, sha256: (URL) -> String?) -> String? {
        let items: [Walk.Found]
        switch walk(folder.path, skipping: isIgnored) {
        case .unreadable: return nil
        case .tooLarge: return tooLarge
        case let .found(found): items = found
        }
        var entries: [(path: String, content: String)] = []
        for item in items {
            var file = URL(fileURLWithPath: item.full, isDirectory: false)
            if item.kind == .link {
                file = file.resolvingSymlinksInPath()
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
                    guard let target = linkTarget(item.full) else { return nil }
                    entries.append((item.path, "link " + target))
                    continue
                }
            }
            guard let sha = sha256(file) else { return nil }
            entries.append((item.path, sha))
        }
        return digest(entries)
    }

    public static func repository(_ clone: URL, sha256: (URL) -> String?) -> String? {
        switch walk(clone.path, skipping: { $0 == ".git" || $0 == ".DS_Store" }) {
        case .unreadable: return nil
        case .tooLarge: return tooLarge
        case let .found(items):
            var entries: [(path: String, content: String)] = []
            for item in items {
                if item.kind == .link {
                    guard let target = linkTarget(item.full) else { return nil }
                    entries.append((item.path, "link " + target))
                } else {
                    guard let sha = sha256(URL(fileURLWithPath: item.full, isDirectory: false)) else { return nil }
                    entries.append((item.path, sha))
                }
            }
            return digest(entries)
        }
    }

    enum Walk: Equatable {
        struct Found: Equatable {
            var path: String
            var full: String
            var kind: Item.Kind
        }
        case found([Found])
        case tooLarge
        case unreadable
    }

    static func walk(_ top: String, skipping skip: (String) -> Bool) -> Walk {
        var found: [Walk.Found] = []
        var (entries, files, bytes) = (0, 0, 0)
        var folders = [(full: top, path: "")]
        var stopped = Walk.unreadable
        while let folder = folders.popLast() {
            let all = eachItem(in: folder.full) { item in
                entries += 1
                guard entries <= maxEntries else {
                    stopped = .tooLarge
                    return false
                }
                guard !skip(item.name) else { return true }
                let (full, path) = (folder.full + "/" + item.name, folder.path.isEmpty ? item.name : folder.path + "/" + item.name)
                switch item.kind {
                case .unreadable:
                    stopped = .unreadable
                    return false
                case .folder:
                    folders.append((full, path))
                case .file, .link:
                    files += 1
                    if item.kind == .file { bytes += item.size }
                    found.append(Walk.Found(path: path, full: full, kind: item.kind))
                case .other:
                    break
                }
                guard files <= maxFiles, bytes <= maxBytes else {
                    stopped = .tooLarge
                    return false
                }
                return true
            }
            switch all {
            case true?: continue
            case false?: return stopped
            case nil: return .unreadable
            }
        }
        return .found(found)
    }

    static func linkTarget(_ path: String) -> String? {
        try? FileManager.default.destinationOfSymbolicLink(atPath: path)
    }

    struct Item {
        enum Kind { case file, folder, link, other, unreadable }
        var name: String
        var kind: Kind
        var size: Int
    }

    static func eachItem(in folder: String, _ body: (Item) -> Bool) -> Bool? {
        #if canImport(Darwin)
        guard let dir = opendir(folder) else { return nil }
        defer { closedir(dir) }
        while true {
            errno = 0
            guard let entry = readdir(dir) else { break }
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: entry.pointee.d_name)) { String(cString: $0) }
            }
            guard name != ".", name != ".." else { continue }
            var info = stat()
            var item = Item(name: name, kind: .unreadable, size: 0)
            if lstat(folder + "/" + name, &info) == 0 {
                switch info.st_mode & S_IFMT {
                case S_IFLNK: item.kind = .link
                case S_IFDIR: item.kind = .folder
                case S_IFREG: item.kind = .file
                default: item.kind = .other
                }
                item.size = Int(info.st_size)
            }
            guard body(item) else { return false }
        }
        return errno == 0 ? true : nil
        #else
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileSizeKey]
        guard let children = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder, isDirectory: true),
                                                                           includingPropertiesForKeys: keys, options: [])
        else { return nil }
        for child in children {
            let kind: Item.Kind
            var size = 0
            if let values = try? child.resourceValues(forKeys: Set(keys)) {
                kind = values.isSymbolicLink == true ? .link : values.isDirectory == true ? .folder : values.isRegularFile == true ? .file : .other
                size = values.fileSize ?? 0
            } else {
                kind = .unreadable
            }
            guard body(Item(name: child.lastPathComponent, kind: kind, size: size)) else { return false }
        }
        return true
        #endif
    }

    private static func digest(_ entries: [(path: String, content: String)]) -> String {
        var hasher = SHA256()
        for entry in entries.sorted(by: { $0.path < $1.path }) {
            hasher.update(data: Data((entry.path + "\u{0}" + entry.content + "\n").utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func isIgnored(_ name: String) -> Bool {
        name == ".DS_Store" || name.hasPrefix("._") || name == "Icon\r" || name == ".git"
            || ["thumbs.db", "desktop.ini"].contains(name.lowercased())
    }
}

public enum ExtensionOrigin: Equatable, Sendable {
    case own
    case source(ExtensionSource)
    case unknownSource

    public var followsChanges: Bool {
        switch self {
        case .own: return true
        case let .source(source): return source.trustUpdates
        case .unknownSource: return false
        }
    }
}

extension Config {
    public func extensionOrigin(of command: ScriptCommand, root: URL = ExtensionSources.directory) -> ExtensionOrigin {
        let folder = command.extensionDirectory.path
        let bundles = extensionSources.map { ($0, ExtensionSources.bundleFolder(for: $0, root: root).path) }
        let (written, resolved) = (ExtensionSources.asWritten(folder), ExtensionSources.comparable(folder))
        if let source = bundles.first(where: { ExtensionSources.asWritten($0.1) == written })?.0
            ?? bundles.first(where: { ExtensionSources.comparable($0.1) == resolved })?.0 {
            return ExtensionSources.sharingFolder(with: source.url, in: self) == nil ? .source(source) : .unknownSource
        }
        return ExtensionSources.isIn(folder, root: root) ? .unknownSource : .own
    }

    public func followsChanges(of command: ScriptCommand, root: URL = ExtensionSources.directory) -> Bool {
        extensionOrigin(of: command, root: root).followsChanges
    }

    @discardableResult
    public mutating func setTrustUpdates(_ on: Bool, of url: String, extensions commands: [ScriptCommand],
                                         root: URL = ExtensionSources.directory,
                                         sha256: (URL) -> String? = PluginStore.sha256(of:)) -> Bool {
        guard extensionSources.contains(where: { $0.url == url && $0.trustUpdates != on }) else { return false }
        return setTrustUpdates(on, of: url, pinning: on ? [] : pinsWithoutTrust(of: url, extensions: commands, root: root, sha256: sha256),
                               extensions: commands, root: root)
    }

    public func pinsWithoutTrust(of url: String, extensions commands: [ScriptCommand], root: URL = ExtensionSources.directory,
                                 sha256: (URL) -> String? = PluginStore.sha256(of:)) -> [CompletionSourceApproval] {
        pinsWithoutTrust(of: url, extensions: commands, root: root, digest: { ExtensionDigest.of($0, root: root, sha256: sha256) })
    }

    public func pinsWithoutTrust(of url: String, extensions commands: [ScriptCommand], root: URL = ExtensionSources.directory,
                                 digest: (ScriptCommand) -> String?) -> [CompletionSourceApproval] {
        let own = extensions(from: url, in: commands, root: root)
        let defaults = own.compactMap { command -> CompletionSourceApproval? in
            guard case let .success(source)? = command.completion, approval(of: source, in: command) == nil,
                  !turnedOff(CompletionSourceKey(extension: command)),
                  let read = digest(command), read != ExtensionDigest.tooLarge else { return nil }
            return CompletionSourceApproval(source, of: command, digest: read)
        }
        return withoutActuallyEscaping(digest) { digest in
            CompletionSourceApproval.followed(completionSources, extensions: own, follows: { _ in true }, digest: digest)
        } + defaults
    }

    @discardableResult
    public mutating func setTrustUpdates(_ on: Bool, of url: String, pinning followed: [CompletionSourceApproval],
                                         extensions commands: [ScriptCommand] = [], root: URL = ExtensionSources.directory) -> Bool {
        guard let index = extensionSources.firstIndex(where: { $0.url == url }), extensionSources[index].trustUpdates != on
        else { return false }
        if !on {
            follow(followed)
            for approval in followed where !completionSources.contains(where: { $0.plugin == approval.plugin && $0.source == approval.source })
                && !turnedOff(CompletionSourceKey(plugin: approval.plugin, source: approval.source)) {
                completionSources.append(approval)
            }
        }
        extensionSources[index].trustUpdates = on
        if on { turnOnChanged(of: url, extensions: commands, root: root) }
        return true
    }

    @discardableResult
    mutating func turnOnChanged(of url: String, extensions commands: [ScriptCommand], root: URL = ExtensionSources.directory) -> Bool {
        var changed = false
        for command in extensions(from: url, in: commands, root: root) {
            guard case let .success(source)? = command.completion, approval(of: source, in: command)?.lapsed == true,
                  !turnedOff(CompletionSourceKey(extension: command)) else { continue }
            setCompletionSource(source, of: command, enabled: true, digest: nil, root: root)
            changed = true
        }
        return changed
    }

    func extensions(from url: String, in commands: [ScriptCommand], root: URL) -> [ScriptCommand] {
        commands.filter { if case let .source(source) = extensionOrigin(of: $0, root: root) { return source.url == url } else { return false } }
    }

    @discardableResult
    public mutating func approveAddedSource(_ url: String, extensions commands: [ScriptCommand], root: URL = ExtensionSources.directory,
                                            digest: (ScriptCommand) -> String?) -> Bool {
        let before = completionSources
        for command in extensions(from: url, in: commands, root: root) {
            let key = CompletionSourceKey(extension: command)
            guard case let .success(source)? = command.completion, !turnedOff(key) else { continue }
            let approval: CompletionSourceApproval
            if followsChanges(of: command, root: root) {
                approval = CompletionSourceApproval(source, of: command, digest: "")
            } else if let read = digest(command), read != ExtensionDigest.tooLarge {
                approval = CompletionSourceApproval(source, of: command, digest: read)
            } else {
                continue
            }
            if let index = completionSources.firstIndex(where: { $0.plugin == key.plugin && $0.source == key.source }) {
                completionSources[index] = approval
            } else {
                completionSources.append(approval)
            }
        }
        return completionSources != before
    }
}

extension CompletionSourceApproval {
    public init?(enabling source: CompletionSource, of command: ScriptCommand, root: URL = ExtensionSources.directory,
                 sha256: (URL) -> String? = PluginStore.sha256(of:)) {
        guard let digest = ExtensionDigest.of(command, root: root, sha256: sha256), digest != ExtensionDigest.tooLarge else { return nil }
        self.init(source, of: command, digest: digest)
    }

    public init?(enabling command: ScriptCommand) {
        guard case let .success(source)? = command.completion else { return nil }
        self.init(enabling: source, of: command)
    }

    init(_ source: CompletionSource, of command: ScriptCommand, digest: String) {
        let key = CompletionSourceKey(extension: command)
        self.init(plugin: key.plugin, source: key.source, hosts: [], query: source.query, scriptSHA256: digest, terms: Terms(source))
    }

    public static func byDefault(_ source: CompletionSource, of command: ScriptCommand, follows: Bool) -> CompletionSourceApproval? {
        follows ? CompletionSourceApproval(source, of: command, digest: "") : nil
    }

    public func holds(for source: CompletionSource, of command: ScriptCommand, root: URL = ExtensionSources.directory) -> Bool {
        guard let digest = ExtensionDigest.of(command, root: root) else { return false }
        return holds(forScript: source, of: command, digest: digest, follows: false)
    }

    public func holds(for source: CompletionSource, of command: ScriptCommand, follows: Bool,
                      root: URL = ExtensionSources.directory) -> Bool {
        follows ? holds(forScript: source, of: command, digest: nil, follows: true) : holds(for: source, of: command, root: root)
    }

    func holds(forScript source: CompletionSource, of command: ScriptCommand, digest: String?, follows: Bool) -> Bool {
        guard !lapsed, let terms, CompletionSourceKey(plugin: plugin, source: self.source) == CompletionSourceKey(extension: command)
        else { return false }
        if follows { return true }
        return query == source.query && scriptSHA256 == digest && terms == Terms(source)
    }

    public static func lapsed(_ enabled: [CompletionSourceApproval], extensions commands: [ScriptCommand],
                              follows: (ScriptCommand) -> Bool = { _ in false },
                              digest: (ScriptCommand) -> String? = { ExtensionDigest.of($0) }) -> [CompletionSourceApproval] {
        let extensionApprovals = enabled.filter { !$0.lapsed && $0.plugin == CompletionSourceKey.scriptExtensions }
        guard !extensionApprovals.isEmpty else { return [] }
        return extensionApprovals.filter { approval in
            guard let command = commands.first(where: { $0.id == approval.source }), case let .success(source)? = command.completion,
                  !follows(command) else { return false }
            return !approval.holds(forScript: source, of: command, digest: digest(command), follows: false)
        }
    }

    public static func followed(_ enabled: [CompletionSourceApproval], extensions commands: [ScriptCommand],
                                follows: (ScriptCommand) -> Bool,
                                digest: ((ScriptCommand) -> String?)? = nil) -> [CompletionSourceApproval] {
        enabled.compactMap { approval in
            guard !approval.lapsed, approval.plugin == CompletionSourceKey.scriptExtensions,
                  let command = commands.first(where: { $0.id == approval.source }), case let .success(source)? = command.completion,
                  follows(command) else { return nil }
            var now = approval.scriptSHA256
            if let digest {
                guard let read = digest(command), read != ExtensionDigest.tooLarge else { return nil }
                now = read
            }
            let followed = CompletionSourceApproval(source, of: command, digest: now)
            return followed == approval ? nil : followed
        }
    }
}

extension Config {
    public func approval(of source: CompletionSource, in command: ScriptCommand) -> CompletionSourceApproval? {
        let key = CompletionSourceKey(extension: command)
        return completionSources.first { $0.plugin == key.plugin && $0.source == key.source }
    }

    public mutating func setCompletionSource(_ source: CompletionSource, of command: ScriptCommand, enabled: Bool,
                                             root: URL = ExtensionSources.directory,
                                             sha256: (URL) -> String? = PluginStore.sha256(of:)) {
        let read = enabled && !followsChanges(of: command, root: root)
        setCompletionSource(source, of: command, enabled: enabled,
                            digest: read ? ExtensionDigest.of(command, root: root, sha256: sha256) : nil, root: root)
    }

    public mutating func setCompletionSource(_ source: CompletionSource, of command: ScriptCommand, enabled: Bool, digest: String?,
                                             root: URL = ExtensionSources.directory) {
        let key = CompletionSourceKey(extension: command)
        completionSources.removeAll { $0.plugin == key.plugin && $0.source == key.source }
        setTurnedOff(key, !enabled)
        guard enabled else { return }
        if followsChanges(of: command, root: root) {
            completionSources.append(CompletionSourceApproval(source, of: command, digest: ""))
        } else if let digest, digest != ExtensionDigest.tooLarge {
            completionSources.append(CompletionSourceApproval(source, of: command, digest: digest))
        }
    }

    public func completionState(of source: CompletionSource, in command: ScriptCommand, root: URL = ExtensionSources.directory,
                                sha256: (URL) -> String? = PluginStore.sha256(of:)) -> ScriptCompletionState {
        let follows = followsChanges(of: command, root: root)
        return completionState(of: source, in: command, follows: follows,
                               digest: follows ? nil : ExtensionDigest.of(command, root: root, sha256: sha256))
    }

    public func completionState(of source: CompletionSource, in command: ScriptCommand, follows: Bool, digest: String?) -> ScriptCompletionState {
        let tooLarge = !follows && digest == ExtensionDigest.tooLarge
        let unreadable = !follows && digest == nil
        guard !turnedOff(CompletionSourceKey(extension: command)) else {
            return ScriptCompletionState(on: false, changed: false, tooLarge: tooLarge, unreadable: unreadable, turnedOff: true)
        }
        let approval = approval(of: source, in: command)
        let on = (approval ?? CompletionSourceApproval.byDefault(source, of: command, follows: follows))?
            .holds(forScript: source, of: command, digest: digest, follows: follows) ?? false
        return ScriptCompletionState(on: on, changed: approval != nil && !on && !tooLarge && !unreadable, tooLarge: tooLarge,
                                     unreadable: unreadable)
    }

    @discardableResult
    public mutating func follow(_ followed: [CompletionSourceApproval]) -> Bool {
        var changed = false
        for approval in followed {
            guard let index = completionSources.firstIndex(where: { $0.plugin == approval.plugin && $0.source == approval.source }),
                  !completionSources[index].lapsed, completionSources[index] != approval else { continue }
            completionSources[index] = approval
            changed = true
        }
        return changed
    }
}

extension ExtensionSources {
    public static func extensions(of source: ExtensionSource, root: URL = directory) -> [ScriptCommand] {
        ExtensionStore.load([ExtensionStore.Folder(path: loadPath(for: source, root: root), found: false, bundleOnly: true)]).commands
    }
}

public struct ScriptCompletionState: Equatable, Sendable {
    public var on: Bool
    public var changed: Bool
    public var tooLarge: Bool
    public var unreadable: Bool
    public var turnedOff: Bool

    public init(on: Bool, changed: Bool, tooLarge: Bool, unreadable: Bool = false, turnedOff: Bool = false) {
        self.on = on
        self.changed = changed
        self.tooLarge = tooLarge
        self.unreadable = unreadable
        self.turnedOff = turnedOff
    }

    public var cantTurnOn: String? {
        tooLarge ? CompletionSource.repositoryTooLarge : unreadable ? CompletionSource.repositoryUnreadable : nil
    }
}

extension CompletionSource {
    public func scriptSummary(in t: InterfaceWords = InterfaceWords(language: UIText.language)) -> String {
        let start = prefix.map { t.tr("在 \($0) 后面", "after \($0)") } ?? t.tr("打完整个号码后", "once the whole number is typed")
        var text = t.tr("在后台运行这个脚本，\(start)显示它给的行", "Runs this script in the background for rows \(start)")
        if list {
            let every = Self.interval(refresh, in: t)
            text += t.tr("（列表每 \(every)更新一次，只在你用到时）", " (its list refreshed every \(every), while you use it)")
        }
        if query, let prefix {
            text += t.tr("；它还会收到你在 \(prefix) 后面打的字", "; it also gets what you type after \(prefix)")
        }
        return text
    }

    public static var scriptChanged: String {
        tr("打开以后它改过（仓库里的文件、前缀、实时查询或比较方式），已经关掉：要用的话再打开一次。",
           "It changed since you turned it on (a file of its repository, its prefix, live query or how it compares), so it's off: turn it on again to use it.")
    }

    public static var repositoryTooLarge: String {
        tr("它的仓库太大，没法检查改动（超过 2,000 个文件或 20 MB）。",
           "Its repository is too large to check for changes (over 2,000 files or 20 MB).")
    }

    public static var repositoryUnreadable: String {
        tr("它有些文件读不了，没法检查改动。", "Some of its files can't be read, so it can't be checked for changes.")
    }
}

extension ScriptCommand {
    public func completionEnvironment(_ function: PluginScript.CompletionFunction, base: [String: String], language: String,
                                      preferences: [String: String] = [:]) -> [String: String] {
        var environment = base.filter { !$0.key.uppercased().hasPrefix("ALLINONEIME_") }
        environment["ALLINONEIME_PROTOCOL"] = String(Self.protocolVersion)
        environment["ALLINONEIME_VERSION"] = AppVersion.string
        environment["ALLINONEIME_COMPLETION"] = function.rawValue
        environment["ALLINONEIME_LANGUAGE"] = language
        environment["ALLINONEIME_EXTENSION_DIR"] = extensionDirectory.path
        for (name, value) in preferences { environment[ExtensionBundle.Preference.variable(name)] = value }
        return environment
    }

    public var completionTurn: String { source.bundleName.map { "bundle:" + $0 } ?? "script:" + id }
}

public struct ExtensionCompletionCall: Sendable {
    public var command: ScriptCommand
    public var environment: [String: String]
    public var timeout: TimeInterval
    public var scriptSHA256: String?
    public var followsChanges: Bool
    public var sourcesFolder: URL
    public var sha256: @Sendable (URL) -> String?

    public init(command: ScriptCommand, environment: [String: String], timeout: TimeInterval, scriptSHA256: String?,
                followsChanges: Bool = false, sourcesFolder: URL = ExtensionSources.directory,
                sha256: @escaping @Sendable (URL) -> String? = { PluginStore.sha256(of: $0) }) {
        self.command = command
        self.environment = environment
        self.timeout = timeout
        self.scriptSHA256 = scriptSHA256
        self.followsChanges = followsChanges
        self.sourcesFolder = sourcesFolder
        self.sha256 = sha256
    }
}

public protocol ExtensionCompletionRuntime: Sendable {
    func load(_ call: ExtensionCompletionCall) async throws -> Data
    func query(_ text: String, _ call: ExtensionCompletionCall) async throws -> Data
}

public struct ExtensionCompletionRunner: ExtensionCompletionRuntime {
    public static let loadTimeout: TimeInterval = PluginManifest.maxTimeout
    static let maxOutput = PluginCompletionRuntime.maxOutput
    static let turns = ProgramTurns()

    public init() {}

    public func load(_ call: ExtensionCompletionCall) async throws -> Data {
        try await run(call, arguments: [])
    }

    public func query(_ text: String, _ call: ExtensionCompletionCall) async throws -> Data {
        try await run(call, arguments: [text])
    }

    private func run(_ call: ExtensionCompletionCall, arguments: [String]) async throws -> Data {
        let command = call.command
        return try await Self.turns.run(command.completionTurn) {
            try Task.checkCancellation()
            if !call.followsChanges {
                guard let sha = call.scriptSHA256,
                      ExtensionDigest.of(command, root: call.sourcesFolder, sha256: call.sha256) == sha.lowercased() else {
                    throw ExtensionCompletionError.scriptChanged
                }
            }
            let output = try await CommandRunner.completionOutput(command, arguments: arguments, environment: call.environment,
                                                                  timeout: call.timeout, maxOutput: Self.maxOutput)
            return Data(output.utf8)
        }
    }
}

public enum ExtensionCompletionError: Error, LocalizedError, Equatable {
    case scriptChanged
    case missingPreference(String)

    public var errorDescription: String? {
        switch self {
        case .scriptChanged:
            return tr("扩展在打开补全以后改过，没有运行", "The extension changed since its suggestions were turned on: not run")
        case let .missingPreference(title):
            return tr("先在设置里填好「\(title)」", "Set “\(title)” in the settings first")
        }
    }
}

actor ProgramTurns {
    private var running: Set<String> = []
    private var waiting: [String: [(id: Int, resume: CheckedContinuation<Void, Error>)]] = [:]
    private var serial = 0

    func run<T: Sendable>(_ turn: String, _ operation: @Sendable () async throws -> T) async throws -> T {
        try await take(turn)
        defer { pass(turn) }
        return try await operation()
    }

    func state(_ turn: String) -> (running: Bool, waiting: Int) { (running.contains(turn), waiting[turn]?.count ?? 0) }

    private func take(_ turn: String) async throws {
        guard running.contains(turn) else {
            running.insert(turn)
            return
        }
        serial += 1
        let id = serial
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                waiting[turn, default: []].append((id, continuation))
            }
        } onCancel: {
            Task { await self.leave(id, turn) }
        }
    }

    private func pass(_ turn: String) {
        guard var line = waiting[turn], !line.isEmpty else {
            running.remove(turn)
            return
        }
        let next = line.removeFirst()
        waiting[turn] = line.isEmpty ? nil : line
        next.resume.resume()
    }

    private func leave(_ id: Int, _ turn: String) {
        guard let index = waiting[turn]?.firstIndex(where: { $0.id == id }) else { return }
        let left = waiting[turn]!.remove(at: index)
        if waiting[turn]?.isEmpty == true { waiting[turn] = nil }
        left.resume.resume(throwing: CancellationError())
    }
}
