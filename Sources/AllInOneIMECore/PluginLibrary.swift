import Crypto
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct PluginIndex: Decodable, Equatable, Sendable {
    public var schema: Int
    public var generated: String?
    public var plugins: [Entry]

    public struct Entry: Decodable, Equatable, Hashable, Sendable, Identifiable {
        public var name: String
        public var version: String
        public var api: Int
        public var minAppVersion: String?
        public var type: String
        public var summary: LocalizedText?
        public var hosts: [String]
        public var author: String?
        public var homepage: String?
        public var icon: String?
        public var color: String?
        public var url: String?
        public var category: PluginCategory?
        var sampleSet: PluginSampleSet?
        public var base: String
        public var files: [String: String]

        public var id: String { name + "@" + version }

        public init(
            name: String, version: String, api: Int = 1, minAppVersion: String? = nil, type: String = "script",
            summary: LocalizedText? = nil, hosts: [String] = [], author: String? = nil, homepage: String? = nil,
            icon: String? = nil, color: String? = nil, url: String? = nil, base: String, files: [String: String]
        ) {
            self.name = name
            self.version = version
            self.api = api
            self.minAppVersion = minAppVersion
            self.type = type
            self.summary = summary
            self.hosts = hosts
            self.author = author
            self.homepage = homepage
            self.icon = icon
            self.color = color
            self.url = url
            self.base = base
            self.files = files
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            version = try c.decode(String.self, forKey: .version)
            api = try c.decodeIfPresent(Int.self, forKey: .api) ?? 1
            minAppVersion = try c.decodeIfPresent(String.self, forKey: .minAppVersion)
            type = try c.decode(String.self, forKey: .type)
            summary = try c.decodeIfPresent(LocalizedText.self, forKey: .summary)
            hosts = try c.decodeIfPresent([String].self, forKey: .hosts) ?? []
            author = try c.decodeIfPresent(String.self, forKey: .author)
            homepage = try c.decodeIfPresent(String.self, forKey: .homepage)
            icon = try c.decodeIfPresent(String.self, forKey: .icon)
            color = try c.decodeIfPresent(String.self, forKey: .color)
            url = try c.decodeIfPresent(String.self, forKey: .url)
            category = c.pluginCategory(forKey: .category)
            sampleSet = c.pluginSamples(forKey: .sample, isLink: type == PluginManifest.PluginType.link.rawValue)
            base = try c.decode(String.self, forKey: .base)
            files = try c.decode([String: String].self, forKey: .files)
        }

        private enum CodingKeys: String, CodingKey {
            case name, version, api, minAppVersion, type, summary, hosts, author, homepage, icon, color, url, category, sample, base, files
        }
    }

    public init(schema: Int, generated: String? = nil, plugins: [Entry]) {
        self.schema = schema
        self.generated = generated
        self.plugins = plugins
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decode(Int.self, forKey: .schema)
        generated = try c.decodeIfPresent(String.self, forKey: .generated)
        plugins = try c.decode([Lenient].self, forKey: .plugins).compactMap(\.entry)
    }

    private enum CodingKeys: String, CodingKey { case schema, generated, plugins }

    private struct Lenient: Decodable {
        var entry: Entry?
        init(from decoder: Decoder) throws { entry = try? Entry(from: decoder) }
    }
}

public enum PluginLibraryError: Error, LocalizedError, Equatable {
    case unreachable(String)
    case http(status: Int, file: String)
    case tooLarge(String)
    case missingSignature
    case badSignature
    case unsupportedSchema(Int)
    case malformedIndex
    case invalidName(String)
    case invalidFile(String)
    case hashMismatch(String)
    case invalidManifest(String)
    case incompatible(String)
    case localPlugin(String)

    public var errorDescription: String? {
        switch self {
        case let .unreachable(host): return "Can't reach \(host)"
        case let .http(status, file): return "The plugin library answered HTTP \(status) for \(file)"
        case let .tooLarge(file): return "\(file) is too large"
        case .missingSignature: return "The plugin library's index isn't signed"
        case .badSignature:
            return "The plugin library's index failed its signature check (it may be mid-update: try again in a few minutes)"
        case let .unsupportedSchema(schema): return "The plugin library needs a newer AllInOneIME (index schema \(schema))"
        case .malformedIndex: return "The plugin library's index can't be read"
        case let .invalidName(name): return "Not a valid plugin name: \(name)"
        case let .invalidFile(file): return "Not a valid file in the plugin: \(file)"
        case let .hashMismatch(file): return "\(file) doesn't match the signed index; nothing was changed"
        case let .invalidManifest(detail): return "The plugin's plugin.json \(detail)"
        case let .incompatible(problem): return "The plugin \(problem)"
        case let .localPlugin(name): return "A local plugin named \(name) is installed; remove it first to install the library's"
        }
    }
}

public struct PluginLibrary: Sendable {
    public static let defaultBaseURL = URL(string: "https://plugins.allinoneime.com/")!
    public static let publicKey = Data(base64Encoded: "UPEZUcV35+GKMGKuBUm+EG2M8jro4F23vyskaCLcBIE=")!
    public static let schema = 1
    public static let maxIndexBytes = 1 << 20
    public static let maxFileBytes = 1 << 20

    public enum Status: Equatable, Sendable {
        case notInstalled
        case installed
        case update(from: String)
        case local
    }

    public var baseURL: URL
    public var publicKey: Data
    public var session: URLSession
    public var appVersion: String
    public var directory: URL

    public init(
        baseURL: URL = PluginLibrary.defaultBaseURL, publicKey: Data = PluginLibrary.publicKey, session: URLSession? = nil,
        appVersion: String = AppVersion.string, directory: URL = PluginStore.directory
    ) {
        self.baseURL = baseURL.absoluteString.hasSuffix("/") ? baseURL : URL(string: baseURL.absoluteString + "/")!
        self.publicKey = publicKey
        self.session = session ?? Self.makeSession()
        self.appVersion = appVersion
        self.directory = directory
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 60
        return URLSession(configuration: configuration)
    }

    public var host: String { baseURL.host ?? baseURL.absoluteString }

    public func fetchIndex() async throws -> PluginIndex {
        async let index = get("index.json", limit: Self.maxIndexBytes)
        async let signature = get("index.json.sig", limit: 4096, missing: PluginLibraryError.missingSignature)
        return try Self.verify(index: try await index, signature: try await signature, publicKey: publicKey)
    }

    public static func verify(index data: Data, signature: Data, publicKey: Data) throws -> PluginIndex {
        try checkSignature(data, signature: signature, publicKey: publicKey)
        struct Schema: Decodable { var schema: Int }
        guard let schema = try? JSONDecoder().decode(Schema.self, from: data).schema else { throw PluginLibraryError.malformedIndex }
        guard schema == Self.schema else { throw PluginLibraryError.unsupportedSchema(schema) }
        guard let index = try? JSONDecoder().decode(PluginIndex.self, from: data) else { throw PluginLibraryError.malformedIndex }
        return index
    }

    static func checkSignature(_ data: Data, signature: Data, publicKey: Data) throws {
        let text = String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PluginLibraryError.missingSignature }
        guard let raw = Data(base64Encoded: text),
            let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
            key.isValidSignature(raw, for: data)
        else { throw PluginLibraryError.badSignature }
    }

    public func available(_ index: PluginIndex) -> [PluginIndex.Entry] {
        var newest: [String: PluginIndex.Entry] = [:]
        for entry in index.plugins
        where Self.isValidName(entry.name)
            && entry.api <= PluginManifest.supportedAPI
            && PluginManifest.PluginType(rawValue: entry.type) != nil
            && (entry.minAppVersion.map { SemVer.compare(appVersion, $0) >= 0 } ?? true)
        {
            if let other = newest[entry.name], SemVer.compare(other.version, entry.version) >= 0 { continue }
            newest[entry.name] = entry
        }
        return newest.values.sorted { $0.name < $1.name }
    }

    public func status(of entry: PluginIndex.Entry) -> Status {
        let folder = directory.appendingPathComponent(entry.name, isDirectory: true)
        guard FileManager.default.fileExists(atPath: folder.path) else { return .notInstalled }
        guard let record = Self.installRecord(in: folder) else { return .local }
        return SemVer.compare(record.version, entry.version) < 0 ? .update(from: record.version) : .installed
    }

    @discardableResult
    public func install(_ entry: PluginIndex.Entry) async throws -> InstalledPlugin {
        let base = try Self.validate(entry, baseURL: baseURL)
        let fm = FileManager.default
        let destination = directory.appendingPathComponent(entry.name, isDirectory: true)
        if fm.fileExists(atPath: destination.path), Self.installRecord(in: destination) == nil {
            throw PluginLibraryError.localPlugin(entry.name)
        }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(entry.name + ".tmp", isDirectory: true)
        try? fm.removeItem(at: temporary)
        do {
            try fm.createDirectory(at: temporary, withIntermediateDirectories: false)
            for (file, hash) in entry.files.sorted(by: { $0.key < $1.key }) {
                let data = try await get(base.appendingPathComponent(file), name: file, limit: Self.maxFileBytes)
                guard Self.sha256(data) == hash.lowercased() else { throw PluginLibraryError.hashMismatch(file) }
                try data.write(to: temporary.appendingPathComponent(file))
            }
            let manifest = try Self.checkManifest(in: temporary, for: entry, appVersion: appVersion)
            let record = PluginInstallRecord(version: entry.version, files: entry.files.mapValues { $0.lowercased() })
            try JSONEncoder().encode(record).write(to: temporary.appendingPathComponent("install.json"))
            if fm.fileExists(atPath: destination.path), Self.installRecord(in: destination) == nil {
                throw PluginLibraryError.localPlugin(entry.name)
            }
            try Self.moveIntoPlace(temporary, destination)
            return InstalledPlugin(manifest: manifest, directory: destination, isLocal: false)
        } catch {
            try? fm.removeItem(at: temporary)
            throw error
        }
    }

    public static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, ("a"..."z").contains(first), name.unicodeScalars.count <= 24 else { return false }
        return name.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
    }

    public static func isValidFileName(_ name: String) -> Bool {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return (1...64).contains(name.unicodeScalars.count) && name.unicodeScalars.allSatisfy { allowed.contains(Character($0)) }
            && !name.hasPrefix(".")
            && name != "install.json"
    }

    static func validate(_ entry: PluginIndex.Entry, baseURL: URL) throws -> URL {
        guard isValidName(entry.name) else { throw PluginLibraryError.invalidName(entry.name) }
        guard entry.files["plugin.json"] != nil else { throw PluginLibraryError.invalidFile("plugin.json") }
        for (file, hash) in entry.files {
            guard isValidFileName(file) else { throw PluginLibraryError.invalidFile(file) }
            guard hash.count == 64, hash.allSatisfy(\.isHexDigit) else { throw PluginLibraryError.invalidFile(file) }
        }
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-/")
        let parts = entry.base.split(separator: "/", omittingEmptySubsequences: false).dropLast()
        guard entry.base.hasSuffix("/"), !entry.base.hasPrefix("/"),
            entry.base.unicodeScalars.allSatisfy({ allowed.contains(Character($0)) }),
            !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
            let url = URL(string: entry.base, relativeTo: baseURL)?.absoluteURL,
            url.absoluteString.hasPrefix(baseURL.absoluteString)
        else {
            throw PluginLibraryError.invalidFile(entry.base)
        }
        return url
    }

    static func checkManifest(in folder: URL, for entry: PluginIndex.Entry, appVersion: String) throws -> PluginManifest {
        guard
            let manifest = try? JSONDecoder().decode(
                PluginManifest.self, from: Data(contentsOf: folder.appendingPathComponent("plugin.json")))
        else {
            throw PluginLibraryError.invalidManifest("can't be read")
        }
        guard manifest.name == entry.name, manifest.version == entry.version, Set(manifest.hosts) == Set(entry.hosts),
            manifest.url == entry.url
        else {
            throw PluginLibraryError.invalidManifest("doesn't match the index")
        }
        if let problem = manifest.problem(appVersion: appVersion) { throw PluginLibraryError.incompatible(problem) }
        if let script = manifest.script, entry.files[script] == nil {
            throw PluginLibraryError.invalidManifest("names a file the index doesn't list")
        }
        return manifest
    }

    static func installRecord(in folder: URL) -> PluginInstallRecord? {
        (try? Data(contentsOf: folder.appendingPathComponent("install.json")))
            .flatMap { try? JSONDecoder().decode(PluginInstallRecord.self, from: $0) }
    }

    static func moveIntoPlace(_ source: URL, _ destination: URL) throws {
        Platform.current.files.recoverInterruptedSwaps(in: destination.deletingLastPathComponent())
        let exists = FileManager.default.fileExists(atPath: destination.path)
        try Platform.current.files.swap(source, into: destination, exists: exists)
        if exists { try? FileManager.default.removeItem(at: source) }
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func get(_ path: String, limit: Int, missing: PluginLibraryError? = nil) async throws -> Data {
        try await get(baseURL.appendingPathComponent(path), name: path, limit: limit, missing: missing)
    }

    private func get(_ url: URL, name: String, limit: Int, missing: PluginLibraryError? = nil) async throws -> Data {
        guard url.scheme?.lowercased() == "https" else { throw PluginLibraryError.unreachable(url.absoluteString) }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let data: Data, response: URLResponse
        do {
            (data, response) = try await HTTPStream.data(for: request, session: session)
        } catch {
            throw PluginLibraryError.unreachable(url.host ?? url.absoluteString)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404, let missing { throw missing }
        guard status == 200 else { throw PluginLibraryError.http(status: status, file: name) }
        guard data.count <= limit else { throw PluginLibraryError.tooLarge(name) }
        return data
    }
}
