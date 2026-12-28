import Crypto
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct CodingPackIndex: Decodable, Equatable, Sendable {
    public var schema: Int
    public var generated: String?
    public var packs: [Entry]

    public struct Entry: Codable, Equatable, Sendable {
        public var language: String
        public var title: String
        public var version: String
        public var minAppVersion: String?
        public var url: String
        public var sha256: String
        public var size: Int64

        public init(
            language: String, title: String, version: String, minAppVersion: String? = nil, url: String, sha256: String,
            size: Int64
        ) {
            self.language = language
            self.title = title
            self.version = version
            self.minAppVersion = minAppVersion
            self.url = url
            self.sha256 = sha256
            self.size = size
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decode(Int.self, forKey: .schema)
        generated = try c.decodeIfPresent(String.self, forKey: .generated)
        packs = try c.decode([Lenient].self, forKey: .packs).compactMap(\.entry)
    }

    private enum CodingKeys: String, CodingKey { case schema, generated, packs }

    private struct Lenient: Decodable {
        var entry: Entry?
        init(from decoder: Decoder) throws { entry = try? Entry(from: decoder) }
    }
}

extension CodingLanguagePack {
    public static let maxBytes = 1 << 20
    static let maxKeywords = 2000
    static let maxSnippets = 500

    public var problem: String? {
        guard Self.isLanguage(language) else { return "the language must be 1–32 small letters, digits, +, # or -" }
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty, !version.isEmpty else { return "no title or version" }
        for words in [keywords, builtins ?? []] {
            guard words.count <= Self.maxKeywords, words.allSatisfy({ (1...64).contains($0.count) && !$0.contains(where: \.isWhitespace) })
            else { return "keywords and built-ins must be words of 1–64 characters (\(Self.maxKeywords) of each at most)" }
        }
        guard snippets.count <= Self.maxSnippets,
            snippets.allSatisfy({
                (1...64).contains($0.trigger.count) && $0.trigger.allSatisfy(SuggestionsToken.isIdentifierCharacter)
                    && !$0.body.isEmpty && $0.body.count <= 4000
            })
        else {
            return "snippets need a trigger of letters, digits or _ and a body of 4,000 characters at most"
        }
        return nil
    }

    public static func isLanguage(_ id: String) -> Bool {
        (1...32).contains(id.count) && id.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || "+#-".contains($0)) }
    }

    public static let offered: [(language: String, title: String)] = [
        ("python", "Python"), ("java", "Java"), ("go", "Go"), ("typescript", "TypeScript"), ("javascript", "JavaScript"),
        ("c", "C"), ("cpp", "C++"),
    ]

    public static func title(of language: String, installed: [CodingLanguagePack] = []) -> String {
        offered.first { $0.language == language }?.title ?? installed.first { $0.language == language }?.title ?? language
    }

    public static func choices(_ config: Config, installed: [CodingLanguagePack]) -> [(language: String, title: String)] {
        var all = offered
        for language in installed.map(\.language) + [config.codingLanguage].compactMap({ $0 })
        where !all.contains(where: { $0.language == language }) {
            all.append((language, title(of: language, installed: installed)))
        }
        return all
    }
}

public final class CodingPackStore: @unchecked Sendable {
    public static var defaultDirectory: URL { CorePaths.dataDir.appendingPathComponent("CodingPacks", isDirectory: true) }

    public let directory: URL
    private let cache = Locked<(stamp: [String: Date], packs: [CodingLanguagePack])?>(initialState: nil)

    public init(directory: URL = CodingPackStore.defaultDirectory) {
        self.directory = directory
    }

    public func installed() -> [CodingLanguagePack] {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix(".") }
        var stamp: [String: Date] = [:]
        for file in files {
            stamp[file.lastPathComponent] =
                (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        if let kept = cache.withLock({ $0 }), kept.stamp == stamp { return kept.packs }
        let packs = files.compactMap { file -> CodingLanguagePack? in
            guard let data = try? Data(contentsOf: file), data.count <= CodingLanguagePack.maxBytes,
                let pack = try? JSONDecoder().decode(CodingLanguagePack.self, from: data), pack.problem == nil,
                file.deletingPathExtension().lastPathComponent == pack.language
            else { return nil }
            return pack
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        cache.withLock { $0 = (stamp, packs) }
        return packs
    }

    @discardableResult
    public func keep(_ data: Data, language: String, version: String? = nil) throws -> CodingLanguagePack {
        guard data.count <= CodingLanguagePack.maxBytes, let pack = try? JSONDecoder().decode(CodingLanguagePack.self, from: data)
        else { throw LanguagePackError.invalidContent("not a coding pack") }
        if let problem = pack.problem { throw LanguagePackError.invalidContent(problem) }
        guard pack.language == language, version.map({ $0 == pack.version }) ?? true else {
            throw LanguagePackError.invalidContent("the pack doesn't match the index")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Platform.current.files.writePrivate(data, to: directory.appendingPathComponent(language + ".json"))
        cache.withLock { $0 = nil }
        return pack
    }

    public func remove(_ language: String) throws {
        guard CodingLanguagePack.isLanguage(language) else { return }
        let file = directory.appendingPathComponent(language + ".json")
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        cache.withLock { $0 = nil }
    }
}

public struct CodingPackLibrary: Sendable {
    public static let indexName = "coding-packs.json"
    public static let schema = 1

    public var baseURL: URL
    public var publicKey: Data
    public var configuration: URLSessionConfiguration
    public var appVersion: String
    public var store: CodingPackStore
    public var allowsLocalHTTP: Bool

    public init(
        baseURL: URL = LanguagePackLibrary.defaultBaseURL, publicKey: Data = LanguagePackLibrary.publicKey,
        configuration: URLSessionConfiguration? = nil, appVersion: String = AppVersion.string,
        store: CodingPackStore = CodingPackStore(), allowsLocalHTTP: Bool = false
    ) {
        self.baseURL = baseURL.absoluteString.hasSuffix("/") ? baseURL : URL(string: baseURL.absoluteString + "/")!
        self.publicKey = publicKey
        self.configuration = configuration ?? LanguagePackLibrary.makeConfiguration()
        self.appVersion = appVersion
        self.store = store
        self.allowsLocalHTTP = allowsLocalHTTP
    }

    var signedIndex: SignedIndex<CodingPackIndex> {
        SignedIndex(
            name: Self.indexName, schema: Self.schema, baseURL: baseURL, configuration: configuration,
            allowsLocalHTTP: allowsLocalHTTP)
    }

    public func fetchIndex() async throws -> CodingPackIndex {
        try await signedIndex.fetch(publicKey: publicKey)
    }

    public static func verify(index data: Data, signature: Data, publicKey: Data) throws -> CodingPackIndex {
        try SignedIndex.verify(data, signature: signature, publicKey: publicKey, schema: schema)
    }

    public func offered(in index: CodingPackIndex) -> [CodingPackIndex.Entry] {
        let usable = index.packs.filter { entry in
            CodingLanguagePack.isLanguage(entry.language) && (entry.minAppVersion.map { SemVer.compare(appVersion, $0) >= 0 } ?? true)
        }
        return Dictionary(grouping: usable, by: \.language).values
            .compactMap { $0.max { SemVer.compare($0.version, $1.version) < 0 } }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    @discardableResult
    public func install(_ entry: CodingPackIndex.Entry, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws
        -> CodingLanguagePack
    {
        guard CodingLanguagePack.isLanguage(entry.language) else { throw LanguagePackError.invalidEntry(entry.language) }
        let url = try signedIndex.fileURL(of: entry, maxSize: Int64(CodingLanguagePack.maxBytes))
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("coding-pack-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        try await DownloadSources(listed: url).download(
            to: work, expectedSize: entry.size, configuration: configuration, allowsLocalHTTP: allowsLocalHTTP,
            check: { guard $0 == entry.sha256.lowercased() else { throw LanguagePackError.hashMismatch } },
            progress: progress)
        return try store.keep(Data(contentsOf: work), language: entry.language, version: entry.version)
    }

    @discardableResult
    public func install(language: String, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> CodingLanguagePack {
        guard let entry = offered(in: try await fetchIndex()).first(where: { $0.language == language }) else {
            throw LanguagePackError.notOffered(CodingLanguagePack.title(of: language))
        }
        return try await install(entry, progress: progress)
    }
}
