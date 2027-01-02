import Crypto
import Foundation

public struct ExtensionBundle: Hashable, Sendable {
    public struct Preference: Hashable, Sendable {
        public enum Kind: String, Hashable, Sendable {
            case textfield, password, checkbox, dropdown
        }

        public var name: String
        public var kind: Kind
        public var title: String
        public var description: String?
        public var required: Bool
        public var defaultValue: String?
        public var choices: [ScriptCommand.Argument.Choice]

        public init(
            name: String, kind: Kind = .textfield, title: String? = nil, description: String? = nil,
            required: Bool = false, defaultValue: String? = nil, choices: [ScriptCommand.Argument.Choice] = []
        ) {
            self.name = name
            self.kind = kind
            self.title = title ?? name
            self.description = description
            self.required = required
            self.defaultValue = defaultValue
            self.choices = choices
        }

        public static func variable(_ name: String) -> String {
            "ALLINONEIME_PREF_" + String(name.uppercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" })
        }

        public static func keychainAccount(bundle: String, name: String) -> String { "extension.\(bundle).\(name)" }
    }

    public var folder: URL
    public var name: String
    public var title: String
    public var version: String?
    public var author: String?
    public var description: String?
    public var preferences: [Preference]

    public init(
        folder: URL, name: String, title: String? = nil, version: String? = nil, author: String? = nil,
        description: String? = nil, preferences: [Preference] = []
    ) {
        self.folder = folder
        self.name = name
        self.title = title ?? name
        self.version = version
        self.author = author
        self.description = description
        self.preferences = preferences
    }

    public static let manifestName = "extension.json"
    public static let maxManifestBytes = 4 << 20

    public func values(_ stored: [String: String]) -> [String: String] {
        var values: [String: String] = [:]
        for preference in preferences {
            if let value = stored[preference.name] ?? preference.defaultValue ?? (preference.kind == .checkbox ? "false" : nil) {
                values[preference.name] = value
            }
        }
        return values
    }

    public func missing(_ stored: [String: String]) -> [Preference] {
        let values = values(stored)
        return preferences.filter { $0.required && (values[$0.name] ?? "").isEmpty }
    }

    static func read(_ data: Data, folder: URL)
        -> Result<
            (
                bundle: ExtensionBundle, commands: [[String: String]], snippets: [[String: String]],
                problems: [ScriptCommand.Problem]
            ), ScriptCommand.Problem
        >
    {
        guard data.count <= maxManifestBytes else { return .failure(.badBundle(.tooLarge)) }
        guard let json = ((try? OutsideJSON.object(with: data)) as? [String: Any]).map(withoutNulls) else {
            return .failure(.badBundle(.notJSON))
        }
        guard let version = json["schemaVersion"] as? Int else { return .failure(.missing("schemaVersion")) }
        guard version <= ScriptCommand.protocolVersion else { return .failure(.newerProtocol(version)) }
        guard let name = json["name"] as? String, !name.isEmpty,
            name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else {
            return .failure(.badBundle(.badName))
        }
        var problems: [ScriptCommand.Problem] = []
        func entries(_ key: String) -> [[String: Any]] {
            guard let value = json[key] else { return [] }
            if let list = value as? [[String: Any]] { return list.map(Self.withoutNulls) }
            problems.append(.badValue(key: key, value: Self.shown(value)))
            return []
        }
        let commands = entries("commands")
        let snippets = entries("snippets")
        guard !commands.isEmpty || !snippets.isEmpty else { return .failure(.badBundle(.noCommands)) }
        var preferences: [Preference] = []
        for item in (json["preferences"] as? [[String: Any]] ?? []).map(Self.withoutNulls) {
            guard let name = item["name"] as? String, !name.isEmpty,
                let kind = Preference.Kind(rawValue: item["type"] as? String ?? "textfield")
            else {
                return .failure(.badBundle(.badPreference))
            }
            let choices = (item["data"] as? [[String: Any]] ?? []).map(Self.withoutNulls).compactMap {
                choice -> ScriptCommand.Argument.Choice? in
                guard let value = choice["value"].map({ "\($0)" }) else { return nil }
                return .init(title: choice["title"].map { "\($0)" } ?? value, value: value)
            }
            let fallback = item["default"].map { value -> String in
                if let flag = value as? Bool { return flag ? "true" : "false" }
                return "\(value)"
            }
            preferences.append(
                Preference(
                    name: name, kind: kind, title: item["title"] as? String,
                    description: item["description"] as? String, required: item["required"] as? Bool ?? false,
                    defaultValue: fallback, choices: choices))
        }
        let bundle = ExtensionBundle(
            folder: folder, name: name, title: json["title"] as? String, version: json["version"].map { "\($0)" },
            author: json["author"] as? String, description: json["description"] as? String,
            preferences: preferences)
        func strings(_ entry: [String: Any], _ start: [String: String]) -> [String: String] {
            var keys = start
            for (key, value) in entry {
                switch value {
                case let text as String: keys[key] = text
                case let number as NSNumber where number.isBoolean: keys[key] = number.boolValue ? "true" : "false"
                case let number as NSNumber: keys[key] = number.stringValue
                default:
                    if JSONSerialization.isValidJSONObject(value), let data = try? JSONSerialization.data(withJSONObject: value) {
                        keys[key] = String(decoding: data, as: UTF8.self)
                    }
                }
            }
            return keys
        }
        let snippetEntries = snippets.compactMap { entry -> [String: String]? in
            for key in BundleSnippet.keys {
                if let value = entry[key], !(value is String) {
                    problems.append(.badValue(key: key, value: Self.shown(value)))
                    return nil
                }
            }
            return entry.compactMapValues { $0 as? String }
        }
        return .success((bundle, commands.map { strings($0, ["schemaVersion": String(version)]) }, snippetEntries, problems))
    }

    static func withoutNulls(_ object: [String: Any]) -> [String: Any] {
        object.filter { !($0.value is NSNull) }
    }

    static func shown(_ value: Any) -> String {
        let text: String
        if let string = value as? String {
            text = string
        } else if JSONSerialization.isValidJSONObject(value), let data = try? JSONSerialization.data(withJSONObject: value) {
            text = String(decoding: data, as: UTF8.self)
        } else {
            text = "\(value)"
        }
        return text.count > 60 ? String(text.prefix(60)) + "…" : text
    }
}

public struct BundleSnippet: Hashable, Sendable {
    public var bundle: String
    public var name: String
    public var alias: String?
    public var text: String
    public var summary: String?
    public var icon: String?
    public var color: String?

    public init(
        bundle: String, name: String, alias: String? = nil, text: String, summary: String? = nil,
        icon: String? = nil, color: String? = nil
    ) {
        self.bundle = bundle
        self.name = name
        self.alias = alias
        self.text = text
        self.summary = summary
        self.icon = icon
        self.color = color
    }

    public var id: String { bundle + "/" + name }

    public var names: [String] { [name] + (alias.map { [$0] } ?? []) }

    public var definition: CustomCommand {
        CustomCommand(name: name, type: .snippet, summary: summary, icon: icon, color: color, text: text)
    }

    static let keys = ["name", "alias", "text", "summary", "icon", "color"]

    static func make(_ keys: [String: String], bundle: String) -> Result<BundleSnippet, ScriptCommand.Problem> {
        guard let name = keys["name"]?.lowercased(), !name.isEmpty else { return .failure(.noName) }
        guard ScriptCommand.isValidName(name) else { return .failure(.badValue(key: "name", value: name)) }
        let alias = keys["alias"]?.lowercased()
        if let alias, !ScriptCommand.isValidName(alias) { return .failure(.badValue(key: "alias", value: alias)) }
        guard let text = keys["text"] else { return .failure(.missing("text")) }
        guard CustomCommand.snippetProblem(text) == nil else {
            return .failure(.badValue(key: "text", value: ExtensionBundle.shown(text)))
        }
        func optional(_ key: String) -> String? { keys[key].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
        return .success(
            BundleSnippet(
                bundle: bundle, name: name, alias: alias, text: text, summary: optional("summary"),
                icon: optional("icon"), color: optional("color")))
    }
}

public struct ExtensionIndex: Equatable, Sendable {
    public var commands: [ScriptCommand]
    public var bundles: [ExtensionBundle]
    public var snippets: [BundleSnippet]
    public var skipped: [ExtensionStore.Skipped]
    public var identical: [URL]
    public var generation = 0

    public static func == (a: ExtensionIndex, b: ExtensionIndex) -> Bool {
        a.commands == b.commands && a.bundles == b.bundles && a.snippets == b.snippets && a.skipped == b.skipped
            && a.identical == b.identical
    }

    public init(
        commands: [ScriptCommand] = [], bundles: [ExtensionBundle] = [], snippets: [BundleSnippet] = [],
        skipped: [ExtensionStore.Skipped] = [], identical: [URL] = []
    ) {
        self.commands = commands
        self.bundles = bundles
        self.snippets = snippets
        self.skipped = skipped
        self.identical = identical
    }

    public static let empty = ExtensionIndex()

    public func numbered(after before: ExtensionIndex) -> ExtensionIndex {
        var built = self
        built.generation = built == before ? before.generation : before.generation &+ 1
        return built
    }

    public func lands(on current: ExtensionIndex, builtFrom before: ExtensionIndex) -> (taken: Bool, changed: Bool) {
        let taken = current.generation == before.generation
        return (taken, taken && generation != before.generation)
    }

    public func bundle(of command: ScriptCommand) -> ExtensionBundle? {
        command.source.bundleName.flatMap { name in bundles.first { $0.name == name } }
    }

    public func enabled(_ disabled: [String]) -> [ScriptCommand] {
        let off = Set(disabled)
        return commands.filter { !off.contains($0.id) && !($0.source.bundleName.map(off.contains) ?? false) }
    }

    public func enabledSnippets(_ disabled: [String]) -> [BundleSnippet] {
        let off = Set(disabled)
        return snippets.filter { !off.contains($0.id) && !off.contains($0.bundle) }
    }
}

public enum ExtensionStore {
    public static let defaultFolder = "~/.config/allinoneime/extensions"

    public struct Folder: Hashable, Sendable {
        public var path: String
        public var found: Bool
        public var hidden: Bool
        public var bundleOnly: Bool

        public init(path: String, found: Bool, hidden: Bool = false, bundleOnly: Bool = false) {
            self.path = path
            self.found = found
            self.hidden = hidden
            self.bundleOnly = bundleOnly
        }

        public var url: URL { URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true) }

        public var origin: ScriptCommand.Origin { found ? .found : bundleOnly ? .extensionSource : .added }
    }

    public struct Skipped: Hashable, Sendable {
        public var file: URL
        public var problem: ScriptCommand.Problem

        public init(file: URL, problem: ScriptCommand.Problem) {
            self.file = file
            self.problem = problem
        }
    }

    public static func folders(_ config: Config, found: [String]) -> [Folder] {
        let added = config.extensionFolders.map { Folder(path: $0, found: false) }
        guard config.findRaycastScripts else { return added }
        let addedPaths = Set(added.map(\.url.standardizedFileURL.path))
        let hidden = Set(config.hiddenExtensionFolders.map { Folder(path: $0, found: true).url.standardizedFileURL.path })
        return added
            + found.compactMap { path in
                let key = Folder(path: path, found: true).url.standardizedFileURL.path
                guard !addedPaths.contains(key) else { return nil }
                return Folder(path: path, found: true, hidden: hidden.contains(key))
            }
    }

    public static func load(_ folders: [Folder], cache: ExtensionCache = ExtensionCache()) -> ExtensionIndex {
        var bundles: [(bundle: ExtensionBundle, commands: [ScriptCommand], snippets: [BundleSnippet], digest: Data)] = []
        var scripts: [ScriptCommand] = []
        var skipped: [Skipped] = []
        var identical: [URL] = []
        var seen = Set<String>()
        var copies = Set<String>()
        func read(_ url: URL) -> ExtensionCache.File? {
            seen.insert(url.path)
            return cache.read(url)
        }
        func first(_ name: String, _ digest: Data, _ url: URL) -> Bool {
            guard copies.insert(name + "\u{0}" + digest.base64EncodedString()).inserted else {
                identical.append(url)
                return false
            }
            return true
        }
        for folder in folders where !folder.hidden {
            let manifest = folder.url.appendingPathComponent(ExtensionBundle.manifestName)
            if folder.bundleOnly, !folder.found, read(manifest)?.json == nil {
                skipped.append(Skipped(file: manifest, problem: .missing(ExtensionBundle.manifestName)))
                continue
            }
            let isBundle =
                !folder.found
                && (folder.bundleOnly
                    || read(manifest)?.json.map {
                        if case .success = ExtensionBundle.read($0, folder: folder.url) { return true } else { return false }
                    } == true)
            for item in isBundle ? [(url: folder.url, kind: ItemKind.folder)] : items(in: folder.url) {
                switch item.kind {
                case .brokenLink:
                    if !folder.found { skipped.append(Skipped(file: item.url, problem: .brokenLink)) }
                case .folder:
                    guard !folder.found else { continue }
                    let manifest = item.url.appendingPathComponent(ExtensionBundle.manifestName)
                    guard let file = read(manifest), let data = file.json else { continue }
                    var hasher = SHA256()
                    hasher.update(data: file.digest)
                    let loaded = loadBundle(data, folder: item.url) { url in
                        let script = read(url)
                        hasher.update(data: Data((String(url.path.dropFirst(item.url.path.count)) + "\u{0}").utf8))
                        hasher.update(data: script?.digest ?? Data())
                        return script
                    }
                    let digest = Data(hasher.finalize())
                    switch loaded {
                    case let .success((bundle, commands, snippets, problems)):
                        guard first("bundle " + bundle.name, digest, manifest) else { continue }
                        if bundles.contains(where: { $0.bundle.name == bundle.name }) {
                            skipped.append(Skipped(file: manifest, problem: .bundleTaken))
                            continue
                        }
                        let commands = commands.map { command in
                            var command = command
                            command.origin = folder.origin
                            return command
                        }
                        bundles.append((bundle, commands, snippets, digest))
                        skipped += problems
                    case let .failure(problem):
                        guard first("bundle folder " + item.url.lastPathComponent, digest, manifest) else { continue }
                        skipped.append(Skipped(file: manifest, problem: problem))
                    }
                case .file:
                    guard let file = read(item.url), !folder.found || file.metadata?.front == .raycast,
                        var read = ScriptCommand.read(
                            file.metadata, firstLine: file.firstLine, file: item.url,
                            executable: file.executable)
                    else { continue }
                    if folder.found, case .success = read, let problem = foundProblem(file, at: item.url) { read = .failure(problem) }
                    switch read {
                    case var .success(command):
                        guard first("command " + command.name, file.digest, item.url) else { continue }
                        command.id = abbreviated(item.url.path)
                        command.origin = folder.origin
                        if folder.found { command.status = nil }
                        scripts.append(command)
                    case let .failure(problem):
                        guard first("file " + item.url.lastPathComponent, file.digest, item.url) else { continue }
                        skipped.append(Skipped(file: item.url, problem: problem))
                    }
                }
            }
        }
        cache.keep(only: seen)
        let ordered = bundles.flatMap(\.commands) + scripts.filter { $0.source == .script } + scripts.filter { $0.source == .raycast }
        return ExtensionIndex(
            commands: ordered, bundles: bundles.map(\.bundle), snippets: bundles.flatMap(\.snippets), skipped: skipped,
            identical: identical)
    }

    static func foundProblem(_ file: ExtensionCache.File, at url: URL) -> ScriptCommand.Problem? {
        if !file.executable, Platform.current.terms.device == .mac { return .notExecutable }
        if Platform.current.files.isQuarantined(url) { return .quarantined }
        return nil
    }

    static func loadBundle(_ data: Data, folder: URL, read: (URL) -> ExtensionCache.File?)
        -> Result<(ExtensionBundle, [ScriptCommand], [BundleSnippet], [Skipped]), ScriptCommand.Problem>
    {
        let bundle: ExtensionBundle, entries: [[String: String]], snippetEntries: [[String: String]], problems: [ScriptCommand.Problem]
        switch ExtensionBundle.read(data, folder: folder) {
        case let .success(read): (bundle, entries, snippetEntries, problems) = read
        case let .failure(problem): return .failure(problem)
        }
        let manifest = folder.appendingPathComponent(ExtensionBundle.manifestName)
        var commands: [ScriptCommand] = []
        var skipped = problems.map { Skipped(file: manifest, problem: $0) }
        for entry in entries {
            guard let script = entry["script"], let file = CorePaths.file(script, in: folder) else {
                skipped.append(
                    Skipped(
                        file: folder.appendingPathComponent(ExtensionBundle.manifestName),
                        problem: .badValue(key: "script", value: entry["script"] ?? "")))
                continue
            }
            guard let found = read(file),
                let launch = ScriptCommand.launch(
                    for: file, firstLine: found.firstLine, executable: found.executable,
                    binary: found.binary)
            else {
                skipped.append(Skipped(file: file, problem: .notRunnable))
                continue
            }
            var keys = found.metadata.flatMap { $0.front == .native ? $0.keys : nil } ?? [:]
            keys.merge(entry) { $1 }
            keys["script"] = nil
            let name = keys["name"]?.lowercased() ?? ScriptCommand.commandName(for: file)
            let id = "\(bundle.name)/\(name)"
            if commands.contains(where: { $0.id == id }) {
                skipped.append(Skipped(file: file, problem: .nameTaken(name, by: .command(id))))
                continue
            }
            switch ScriptCommand.make(keys, source: .bundle(bundle.name), file: file, launch: launch, id: id, extensionDirectory: folder) {
            case var .success(command):
                if command.group == nil { command.group = bundle.title }
                commands.append(command)
            case let .failure(problem): skipped.append(Skipped(file: file, problem: problem))
            }
        }
        var snippets: [BundleSnippet] = []
        for entry in snippetEntries {
            switch BundleSnippet.make(entry, bundle: bundle.name) {
            case let .success(snippet):
                if let command = commands.first(where: { $0.name == snippet.name }) {
                    skipped.append(Skipped(file: manifest, problem: .nameTaken(snippet.name, by: .command(command.id))))
                } else if let first = snippets.first(where: { $0.name == snippet.name }) {
                    skipped.append(Skipped(file: manifest, problem: .nameTaken(snippet.name, by: .snippet(first.id))))
                } else {
                    snippets.append(snippet)
                }
            case let .failure(problem): skipped.append(Skipped(file: manifest, problem: problem))
            }
        }
        return .success((bundle, commands, snippets, skipped))
    }

    enum ItemKind { case file, folder, brokenLink }

    static func items(in folder: URL) -> [(url: URL, kind: ItemKind)] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { !$0.hasPrefix(".") && !$0.contains(".template.") }.sorted().compactMap { name in
            let url = folder.appendingPathComponent(name)
            #if os(Windows)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else {
                let type = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
                return type == .typeSymbolicLink ? (url, .brokenLink) : nil
            }
            return (url, isFolder.boolValue ? .folder : .file)
            #else
            var info = stat()
            guard stat(url.path, &info) == 0 else {
                var link = stat()
                return lstat(url.path, &link) == 0 && (link.st_mode & S_IFMT) == S_IFLNK ? (url, .brokenLink) : nil
            }
            switch info.st_mode & S_IFMT {
            case S_IFDIR: return (url, .folder)
            case S_IFREG: return (url, .file)
            default: return nil
            }
            #endif
        }
    }
    public static func folders(
        fromSpotlight output: String, home: String = NSHomeDirectory(),
        isScript: (URL) -> Bool = ExtensionStore.isScript
    ) -> [String] {
        var folders = Set<String>()
        for line in output.split(separator: "\n") {
            let file = URL(fileURLWithPath: String(line))
            let parts = file.pathComponents
            guard !ScriptCommand.isTemplate(file), !parts.dropLast().contains(where: { $0.hasPrefix(".") }),
                !file.path.hasPrefix(home + "/Library/"), !parts.contains("node_modules")
            else { continue }
            let folder = abbreviated(file.deletingLastPathComponent().path, home: home)
            guard !folders.contains(folder), isScript(file) else { continue }
            folders.insert(folder)
        }
        return folders.sorted()
    }

    public static func isScript(_ file: URL) -> Bool {
        guard let read = ExtensionCache().read(file), read.metadata?.front == .raycast,
            case .success? = ScriptCommand.read(read.metadata, firstLine: read.firstLine, file: file, executable: read.executable),
            foundProblem(read, at: file) == nil
        else { return false }
        return true
    }

    public static func abbreviated(_ path: String, home: String = NSHomeDirectory()) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    public static func isSameFolder(_ a: String, _ b: String) -> Bool {
        let (x, y) = (
            Folder(path: a, found: false).url.standardizedFileURL.path, Folder(path: b, found: false).url.standardizedFileURL.path
        )
        #if os(Windows)
        return x.caseInsensitiveCompare(y) == .orderedSame
        #else
        return x == y
        #endif
    }

    public static func windowsShown(_ path: String) -> String {
        guard path == "~" || path.hasPrefix("~/") else { return path }
        return "%USERPROFILE%" + path.dropFirst().replacingOccurrences(of: "/", with: "\\")
    }

    public static func typedOnWindows(_ path: String, home: String, environment: [String: String]) -> String {
        let expanded = CorePaths.windowsExpanded(path, environment: environment)
        func slashed(_ text: String) -> String {
            var out = text.replacingOccurrences(of: "\\", with: "/")
            while out.count > 1, out.hasSuffix("/") { out.removeLast() }
            return out
        }
        let folder = slashed(expanded), base = slashed(home)
        guard !base.isEmpty else { return expanded }
        if folder.caseInsensitiveCompare(base) == .orderedSame { return "~" }
        if folder.lowercased().hasPrefix(base.lowercased() + "/") { return "~" + folder.dropFirst(base.count) }
        return expanded
    }
}

public final class ExtensionCache: @unchecked Sendable {
    public struct File: Sendable {
        var date: Date
        var size: Int64
        var mode: UInt16
        public var metadata: (front: ScriptCommand.FrontEnd, keys: [String: String])?
        public var firstLine: String
        public var json: Data?
        public var executable: Bool
        public var binary: Bool
        public var digest: Data
    }

    private var files: [String: File] = [:]
    private let lock = NSLock()
    static let maxBytes = 64 * 1024

    public init() {}

    public func read(_ url: URL) -> File? {
        #if os(Windows)
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path),
            info[.type] as? FileAttributeType == .typeRegular
        else { return nil }
        let size = (info[.size] as? NSNumber)?.int64Value ?? 0, mode = UInt16((info[.posixPermissions] as? NSNumber)?.intValue ?? 0)
        #else
        var info = stat()
        guard stat(url.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        let (size, mode) = (Int64(info.st_size), UInt16(info.st_mode))
        #endif
        let date = Platform.current.files.modificationDate(atPath: url.path) ?? .distantPast
        if let cached = lock.withLock({ files[url.path] }), cached.date == date, cached.size == size, cached.mode == mode { return cached }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: Self.maxBytes)) ?? Data()
        var hasher = SHA256()
        hasher.update(data: data)
        var json = url.lastPathComponent == ExtensionBundle.manifestName ? data : nil
        if data.count == Self.maxBytes {
            while let more = try? handle.read(upToCount: 1 << 20), !more.isEmpty {
                hasher.update(data: more)
                if let kept = json?.count, kept <= ExtensionBundle.maxManifestBytes {
                    json?.append(more.prefix(ExtensionBundle.maxManifestBytes + 1 - kept))
                }
            }
        }
        let binary = data.contains(0)
        let text = binary ? "" : String(decoding: data, as: UTF8.self)
        let file = File(
            date: date, size: size, mode: mode, metadata: binary ? nil : ScriptCommand.metadata(in: text),
            firstLine: ScriptCommand.firstLine(of: text),
            json: json,
            executable: Self.isExecutable(url), binary: binary, digest: Data(hasher.finalize()))
        lock.withLock { files[url.path] = file }
        return file
    }

    static func isExecutable(_ url: URL) -> Bool {
        #if os(Windows)
        FileManager.default.isExecutableFile(atPath: url.path)
        #else
        access(url.path, X_OK) == 0
        #endif
    }

    public func keep(only paths: Set<String>) {
        lock.withLock { files = files.filter { paths.contains($0.key) } }
    }

    var count: Int { lock.withLock { files.count } }
}
