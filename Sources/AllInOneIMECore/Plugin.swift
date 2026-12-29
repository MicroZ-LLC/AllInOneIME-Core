import Crypto
import Foundation

public struct LocalizedText: Codable, Equatable, Hashable, Sendable {
    public var en: String
    public var zh: String?

    public init(en: String, zh: String? = nil) {
        self.en = en
        self.zh = zh
    }

    public func text(chinese: Bool) -> String { chinese ? (zh ?? en) : en }

    public func text(in words: InterfaceWords) -> String {
        guard words.chinese, let zh else { return en }
        return words.chineseOnly(zh)
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer().decode(String.self) {
            self.init(en: single)
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(en: try c.decode(String.self, forKey: .en), zh: try c.decodeIfPresent(String.self, forKey: .zh))
    }
}

public struct PluginManifest: Codable, Equatable, Hashable, Sendable {
    public enum PluginType: String, Codable, Sendable {
        case script
        case prompt
        case link
    }

    public var name: String
    public var version: String
    public var api: Int
    public var minAppVersion: String?
    public var type: PluginType
    public var summary: LocalizedText?
    public var script: String?
    public var prompt: String?
    public var hosts: [String]
    public var timeoutSeconds: Double?
    public var ascii: Bool?
    public var author: String?
    public var homepage: String?
    public var icon: String?
    public var color: String?
    public var url: String?
    public var category: PluginCategory?
    var sampleSet: PluginSampleSet?
    public var random: Bool?
    public var exact: Bool?
    public var completions: [CompletionSource] = []
    public var refusedCompletions: [CompletionRefusal] = []
    public var preferences: [PluginPreference] = []
    var preferencesProblem: String?

    public init(
        name: String, version: String, api: Int = 1, minAppVersion: String? = nil, type: PluginType,
        summary: LocalizedText? = nil, script: String? = nil, prompt: String? = nil, hosts: [String] = [],
        timeoutSeconds: Double? = nil, ascii: Bool? = nil, author: String? = nil, homepage: String? = nil,
        url: String? = nil
    ) {
        self.name = name
        self.version = version
        self.api = api
        self.minAppVersion = minAppVersion
        self.type = type
        self.summary = summary
        self.script = script
        self.prompt = prompt
        self.hosts = hosts
        self.timeoutSeconds = timeoutSeconds
        self.ascii = ascii
        self.author = author
        self.homepage = homepage
        self.url = url
    }

    public static let supportedAPI = 1
    public static let maxTimeout: Double = 20
    public static let maxScriptBytes = 64 * 1024

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        version = try c.decode(String.self, forKey: .version)
        api = try c.decodeIfPresent(Int.self, forKey: .api) ?? 1
        minAppVersion = try c.decodeIfPresent(String.self, forKey: .minAppVersion)
        type = try c.decode(PluginType.self, forKey: .type)
        summary = try c.decodeIfPresent(LocalizedText.self, forKey: .summary)
        script = try c.decodeIfPresent(String.self, forKey: .script)
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt)
        hosts = try c.decodeIfPresent([String].self, forKey: .hosts) ?? []
        timeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .timeoutSeconds)
        ascii = try c.decodeIfPresent(Bool.self, forKey: .ascii)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        homepage = try c.decodeIfPresent(String.self, forKey: .homepage)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        url = try c.decodeIfPresent(String.self, forKey: .url)
        category = c.pluginCategory(forKey: .category)
        sampleSet = c.pluginSamples(forKey: .sample, isLink: type == .link)
        random = try c.decodeIfPresent(Bool.self, forKey: .random)
        exact = try c.decodeIfPresent(Bool.self, forKey: .exact)
        (completions, refusedCompletions) = CompletionDeclaration.read(
            try c.decodeIfPresent(AIConfig.JSONValue.self, forKey: .completions),
            type: type, timeoutSeconds: timeoutSeconds)
        switch PluginPreference.read(try c.decodeIfPresent(AIConfig.JSONValue.self, forKey: .preferences)) {
        case let .success(read): preferences = read
        case let .failure(problem): preferencesProblem = problem.reason
        }
    }

    private enum CodingKeys: String, CodingKey {
        case name, version, api, minAppVersion, type, summary, script, prompt, hosts, timeoutSeconds, ascii, author, homepage
        case icon, color, url, random, exact, category, sample, completions, preferences
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(version, forKey: .version)
        try c.encode(api, forKey: .api)
        try c.encodeIfPresent(minAppVersion, forKey: .minAppVersion)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(summary, forKey: .summary)
        try c.encodeIfPresent(script, forKey: .script)
        try c.encodeIfPresent(prompt, forKey: .prompt)
        try c.encode(hosts, forKey: .hosts)
        try c.encodeIfPresent(timeoutSeconds, forKey: .timeoutSeconds)
        try c.encodeIfPresent(ascii, forKey: .ascii)
        try c.encodeIfPresent(author, forKey: .author)
        try c.encodeIfPresent(homepage, forKey: .homepage)
        try c.encodeIfPresent(icon, forKey: .icon)
        try c.encodeIfPresent(color, forKey: .color)
        try c.encodeIfPresent(url, forKey: .url)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encodeIfPresent(sampleSet?.json, forKey: .sample)
        try c.encodeIfPresent(random, forKey: .random)
        try c.encodeIfPresent(exact, forKey: .exact)
        if !completions.isEmpty { try c.encode(completions.map(CompletionDeclaration.json), forKey: .completions) }
        if !preferences.isEmpty { try c.encode(preferences.map(\.json), forKey: .preferences) }
    }

    public var timeout: Double { min(max(timeoutSeconds ?? 10, 1), Self.maxTimeout) }
    public var typesLatin: Bool { ascii ?? (type == .script) }

    var narrowsInput: Bool { typesLatin && exact != true }

    public func problem(appVersion: String) -> String? {
        guard PluginLibrary.isValidName(name) else { return "the name must be lowercase letters and digits, a letter first" }
        if api > Self.supportedAPI { return "needs a newer AllInOneIME (plugin API \(api))" }
        if let preferencesProblem { return preferencesProblem }
        if let min = minAppVersion, SemVer.compare(appVersion, min) < 0 { return "needs AllInOneIME \(min) or later" }
        switch type {
        case .script:
            guard let script, CorePaths.isPlainRelative(script), !script.contains(where: CorePaths.isSeparator), !script.hasPrefix(".")
            else {
                return "no script"
            }
            if hosts.contains(where: { $0.isEmpty || $0.contains("/") || $0.contains(":") }) { return "invalid hosts" }
        case .prompt:
            if (prompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "no prompt" }
        case .link:
            if let problem = LinkTemplate.problem(url) { return problem.description }
        }
        return nil
    }

    public var destinationHosts: [String] {
        type == .link ? LinkTemplate.host(url).map { [$0] } ?? [] : hosts
    }
}

public struct InstalledPlugin: Equatable, Hashable, Sendable {
    public var manifest: PluginManifest
    public var directory: URL
    public var isLocal: Bool

    public var name: String { manifest.name }
    public var scriptURL: URL? { manifest.script.map { directory.appendingPathComponent($0) } }

    public init(manifest: PluginManifest, directory: URL, isLocal: Bool) {
        self.manifest = manifest
        self.directory = directory
        self.isLocal = isLocal
    }
}

public struct PluginInstallRecord: Codable, Equatable, Sendable {
    public var version: String
    public var files: [String: String]
    public var source: String

    public init(version: String, files: [String: String], source: String = "registry") {
        self.version = version
        self.files = files
        self.source = source
    }
}

public enum PluginStore {
    public static var directory: URL {
        CorePaths.configDir.appendingPathComponent("plugins", isDirectory: true)
    }

    public struct Skipped: Equatable, Sendable {
        public var folder: String
        public var reason: String
    }

    public static func load(from directory: URL = directory, appVersion: String = AppVersion.string)
        -> (plugins: [InstalledPlugin], skipped: [Skipped])
    {
        Platform.current.files.recoverInterruptedSwaps(in: directory)
        let fm = FileManager.default
        guard
            let folders = try? fm.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles])
        else { return ([], []) }
        var plugins: [InstalledPlugin] = []
        var skipped: [Skipped] = []
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, !folder.lastPathComponent.hasPrefix("."),
                !folder.lastPathComponent.hasSuffix(".tmp")
            else { continue }
            func skip(_ reason: String) { skipped.append(Skipped(folder: folder.lastPathComponent, reason: reason)) }
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("plugin.json")),
                let manifest = try? JSONDecoder().decode(PluginManifest.self, from: data)
            else {
                skip("no readable plugin.json")
                continue
            }
            if let problem = manifest.problem(appVersion: appVersion) {
                skip(problem)
                continue
            }
            if manifest.name != folder.lastPathComponent {
                skip("the folder must be named \(manifest.name)")
                continue
            }
            let recordURL = folder.appendingPathComponent("install.json")
            let record = (try? Data(contentsOf: recordURL)).flatMap { try? JSONDecoder().decode(PluginInstallRecord.self, from: $0) }
            if let record {
                let changed = record.files.contains { name, hash in
                    sha256(of: folder.appendingPathComponent(name)) != hash
                }
                if changed {
                    skip("its files changed since it was installed")
                    continue
                }
            }
            plugins.append(InstalledPlugin(manifest: manifest, directory: folder, isLocal: record == nil))
        }
        return (plugins, skipped)
    }

    public static func uninstall(_ plugin: InstalledPlugin) throws {
        try Platform.current.files.trash(plugin.directory)
    }

    public static func uninstall(_ skipped: Skipped, from directory: URL = directory) throws {
        try Platform.current.files.trash(directory.appendingPathComponent(skipped.folder, isDirectory: true))
    }

    public static func sha256(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public enum SemVer {
    public static func compare(_ a: String, _ b: String) -> Int {
        func parts(_ s: String) -> [Int] {
            (s.split(separator: "-").first ?? "").split(separator: ".").map { Int($0) ?? 0 }
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }
}
