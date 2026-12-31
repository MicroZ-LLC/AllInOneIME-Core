import Foundation

public struct LanguagePack: Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let language: Language
    public let requiredFiles: [String]
    public let name: LocalizedText

    public static let chinesePinyin = LanguagePack(
        id: "zh-pinyin", language: .chinese,
        requiredFiles: ["pack.json", "default.yaml", "rime_ice.schema.yaml", "build/rime_ice.table.bin"],
        name: LocalizedText(en: "Chinese", zh: "中文"))

    public static let koreanHangul = LanguagePack(
        id: "ko-hangul", language: .korean, requiredFiles: ["pack.json", HangulTables.fileName],
        name: LocalizedText(en: "Korean", zh: "韩语"))

    public static let hindiPhonetic = LanguagePack(
        id: "hi-phonetic", language: .hindi, requiredFiles: ["pack.json", HindiTables.fileName],
        name: LocalizedText(en: "Hindi", zh: "印地语"))

    public static let catalog = [chinesePinyin, koreanHangul, hindiPhonetic]

    public static func `for`(_ language: Language) -> LanguagePack? {
        catalog.first { $0.language == language }
    }

    public func filesNeeded(by config: Config) -> [String] {
        guard self == .chinesePinyin else { return [] }
        let scheme = config.typedPinyin
        guard scheme.isPinyin else { return scheme.packData }
        guard let code = config.typedShapeCode, code.isPackTable else { return [] }
        return [code.tablePath]
    }

    func readTables(in folder: URL) throws {
        do {
            if self == .koreanHangul { _ = try HangulTables.load(from: folder) }
            if self == .hindiPhonetic { _ = try HindiTables.load(from: folder) }
        } catch {
            throw LanguagePackError.invalidContent("its table can't be read")
        }
    }

    public var ownFiles: (since: String, files: [String])? {
        guard self == .chinesePinyin else { return nil }
        return ("1.1.0", PinyinScheme.quickData + ShapeCode.allCases.filter(\.isPackTable).map(\.tablePath))
    }
}

public struct LanguagePackManifest: Codable, Equatable, Sendable {
    public var id: String
    public var version: String
    public var upstream: String?

    public init(id: String, version: String, upstream: String? = nil) {
        self.id = id
        self.version = version
        self.upstream = upstream
    }
}

public struct LanguagePackRecord: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable {
        case library
        case app
    }

    public var id: String
    public var version: String
    public var source: Source
    public var sha256: String?
    public var size: Int64?

    public init(id: String, version: String, source: Source, sha256: String? = nil) {
        self.id = id
        self.version = version
        self.source = source
        self.sha256 = sha256
    }
}

public enum LanguagePackError: Error, LocalizedError, Equatable {
    case unreachable(String)
    case http(status: Int, file: String)
    case tooLarge(String)
    case missingSignature
    case badSignature
    case unsupportedSchema(Int)
    case malformedIndex
    case notOffered(String)
    case noNewerVersion(String)
    case invalidEntry(String)
    case hashMismatch
    case unpack(String)
    case invalidContent(String)
    case cancelled
    case removed(String)
    case doesNotType(String)

    public var errorDescription: String? {
        switch self {
        case let .unreachable(host): return "Can't reach \(host)"
        case let .http(status, file): return "The download server answered HTTP \(status) for \(file)"
        case let .tooLarge(file): return "\(file) is larger than the index says"
        case .missingSignature: return "The language pack index isn't signed"
        case .badSignature:
            return "The language pack index failed its signature check (it may be mid-update: try again in a few minutes)"
        case let .unsupportedSchema(schema): return "The language packs need a newer AllInOneIME (index schema \(schema))"
        case .malformedIndex: return "The language pack index can't be read"
        case let .notOffered(id): return "No version of \(id) for this AllInOneIME is available yet"
        case .noNewerVersion:
            return tr("语言包库里还没有更新的版本，装着的这个照常用", "The language library has no newer version yet; the installed one stays in use")
        case let .invalidEntry(detail): return "The language pack index has a bad entry: \(detail)"
        case .hashMismatch: return "The download doesn't match the signed index; nothing was changed"
        case let .unpack(detail): return "Couldn't unpack the language pack: \(detail)"
        case let .invalidContent(detail): return "The language pack isn't valid: \(detail)"
        case .cancelled: return "Cancelled"
        case let .removed(id): return "\(id) was removed meanwhile; nothing was installed"
        case .doesNotType:
            return tr("新版本在这台 Mac 上打不出字，继续用装着的版本", "The new version did not type on this Mac; the installed one stays in use")
        }
    }

    init(_ error: PluginLibraryError) {
        switch error {
        case .missingSignature: self = .missingSignature
        default: self = .badSignature
        }
    }
}

public struct LanguagePackStore: Sendable {
    public static var defaultDirectory: URL {
        CorePaths.dataDir.appendingPathComponent("LanguagePacks", isDirectory: true)
    }

    public var directory: URL

    public init(directory: URL = LanguagePackStore.defaultDirectory) {
        self.directory = directory
    }

    public func folder(_ pack: LanguagePack) -> URL {
        directory.appendingPathComponent(pack.id, isDirectory: true)
    }

    public func installed(_ pack: LanguagePack) -> LanguagePackRecord? {
        Platform.current.files.recoverInterruptedSwaps(in: directory)
        let folder = folder(pack)
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("install.json")),
            let record = try? JSONDecoder().decode(LanguagePackRecord.self, from: data), record.id == pack.id,
            pack.requiredFiles.allSatisfy({ FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }),
            pack.sizeCheckedFile.map({ RecordedSize.matches(folder.appendingPathComponent($0)) }) ?? true
        else { return nil }
        return record
    }

    public func size(_ pack: LanguagePack) -> Int64 {
        let folder = folder(pack)
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isSymbolicLinkKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { walker.skipDescendants(); continue }
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    public func remove(_ pack: LanguagePack) throws {
        let folder = folder(pack)
        keepAutoUpdate(pack, nil)
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        let away = try Self.moveAway(folder, id: pack.id, beside: directory)
        DispatchQueue.global(qos: .utility).async { try? FileManager.default.removeItem(at: away) }
    }

    private static func moveAway(_ folder: URL, id: String, beside directory: URL) throws -> URL {
        let fm = FileManager.default
        #if canImport(Darwin)
        if let replacing = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true) {
            if (try? fm.moveItem(at: folder, to: replacing.appendingPathComponent(id))) != nil { return replacing }
            try? fm.removeItem(at: replacing)
        }
        #endif
        let trash = directory.appendingPathComponent(".\(id).removing-\(UUID().uuidString)")
        try fm.moveItem(at: folder, to: trash)
        return trash
    }

    @discardableResult
    public func adopt(_ pack: LanguagePack, from source: URL, version: String, withLua: Bool = false) throws -> LanguagePackRecord {
        if let record = installed(pack) { return record }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".\(pack.id).tmp-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temporary) }
        try fm.copyItem(at: source, to: temporary)
        for item in Self.codeFolders where !(withLua && item == Self.luaFolder && pack.mayHaveLua) {
            try? fm.removeItem(at: temporary.appendingPathComponent(item))
        }
        let manifest = LanguagePackManifest(id: pack.id, version: version, upstream: nil)
        try JSONEncoder().encode(manifest).write(to: temporary.appendingPathComponent("pack.json"))
        let record = LanguagePackRecord(id: pack.id, version: version, source: .app)
        return try finish(pack, temporary: temporary, record: record)
    }

    @discardableResult
    func finish(
        _ pack: LanguagePack, temporary: URL, record: LanguagePackRecord,
        replacingOnly: Bool = false
    ) throws -> LanguagePackRecord {
        try Self.validate(temporary, pack: pack)
        let record = try Self.write(record, of: pack, into: temporary)
        guard replacingOnly else {
            try PluginLibrary.moveIntoPlace(temporary, folder(pack))
            return record
        }
        try swapWithInstalled(temporary, pack: pack)
        try? FileManager.default.removeItem(at: temporary)
        return record
    }

    @discardableResult
    static func write(_ record: LanguagePackRecord, of pack: LanguagePack, into temporary: URL) throws -> LanguagePackRecord {
        var record = record
        record.size = pack.sizeCheckedFile.flatMap { RecordedSize.of(temporary.appendingPathComponent($0)) }
        try JSONEncoder().encode(record).write(to: temporary.appendingPathComponent("install.json"))
        return record
    }

    func swapWithInstalled(_ other: URL, pack: LanguagePack) throws {
        let destination = folder(pack)
        Platform.current.files.recoverInterruptedSwaps(in: directory)
        do {
            try Platform.current.files.swap(other, into: destination, exists: true)
        } catch {
            if (try? FileManager.default.attributesOfItem(atPath: destination.path)) == nil { throw LanguagePackError.removed(pack.id) }
            throw error
        }
    }

    static let codeFolders = [luaFolder]
    static let codeExtensions: Set<String> = [
        "lua", "dylib", "so", "bundle", "app", "framework", "sh", "py", "js", "rb", "pl", "command", "plugin",
        "exe", "dll", "com", "bat", "cmd", "ps1", "psm1", "vbs", "wsf", "hta", "msi", "scr", "lnk",
    ]

    static func validate(_ folder: URL, pack: LanguagePack) throws {
        let fm = FileManager.default
        let lua = folder.appendingPathComponent(luaFolder, isDirectory: true)
        if (try? fm.attributesOfItem(atPath: lua.path)) != nil, !pack.mayHaveLua {
            throw LanguagePackError.invalidContent("it has code (\(luaFolder)/)")
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .isExecutableKey]
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: keys) else {
            throw LanguagePackError.invalidContent("unreadable")
        }
        #if os(Windows)
        try refuseLinks(in: folder)
        #endif
        for case let url as URL in walker {
            let values = try url.resourceValues(forKeys: Set(keys))
            let name = url.lastPathComponent
            if values.isSymbolicLink == true { throw LanguagePackError.invalidContent("it has a link (\(name))") }
            if values.isDirectory == true {
                if name == luaFolder, isTop(url, of: folder) {
                    walker.skipDescendants()
                    try validateLua(url)
                }
                continue
            }
            guard values.isRegularFile == true else { throw LanguagePackError.invalidContent("it has a special file (\(name))") }
            if codeExtensions.contains(url.pathExtension.lowercased()) {
                throw LanguagePackError.invalidContent("it has code (\(name))")
            }
            if values.isExecutable == true { try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path) }
        }
        for file in pack.requiredFiles where !fm.fileExists(atPath: folder.appendingPathComponent(file).path) {
            throw LanguagePackError.invalidContent("\(file) is missing")
        }
        guard
            let manifest = try? JSONDecoder().decode(
                LanguagePackManifest.self, from: Data(contentsOf: folder.appendingPathComponent("pack.json"))),
            manifest.id == pack.id
        else {
            throw LanguagePackError.invalidContent("pack.json doesn't name \(pack.id)")
        }
    }

    #if os(Windows)
    private static func refuseLinks(in folder: URL) throws {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { throw LanguagePackError.invalidContent("unreadable") }
        for name in names {
            let item = folder.appendingPathComponent(name)
            guard let attributes = try? fm.attributesOfItem(atPath: item.path) else { throw LanguagePackError.invalidContent("unreadable") }
            let type = attributes[.type] as? FileAttributeType
            if type == .typeSymbolicLink { throw LanguagePackError.invalidContent("it has a link (\(name))") }
            if type == .typeDirectory { try refuseLinks(in: item) }
        }
    }
    #endif

    public func linkData(_ pack: LanguagePack, from folder: URL?, names: [String]) throws {
        let fm = FileManager.default
        for name in names {
            let link = self.folder(pack).appendingPathComponent(name)
            try unlinkFolders(of: name, in: pack)
            let source = folder?.appendingPathComponent(name)
            let wanted = source.flatMap { fm.fileExists(atPath: $0.path) ? $0 : nil }
            if let current = try? fm.destinationOfSymbolicLink(atPath: link.path) {
                if (CorePaths.isSeparator("\\") ? current.replacingOccurrences(of: "\\", with: "/") : current) == wanted?.path { continue }
                try fm.removeItem(at: link)
            } else if (try? fm.attributesOfItem(atPath: link.path)) != nil {
                continue
            }
            guard let wanted else { continue }
            if name.contains("/") { try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true) }
            try fm.createSymbolicLink(at: link, withDestinationURL: wanted)
        }
    }

    private func unlinkFolders(of name: String, in pack: LanguagePack) throws {
        var folder = self.folder(pack)
        for part in name.split(separator: "/").dropLast() {
            folder.appendPathComponent(String(part), isDirectory: true)
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: folder.path)) != nil {
                try FileManager.default.removeItem(at: folder)
            }
        }
    }

    public func lacksFiles(_ pack: LanguagePack, for config: Config) -> Bool {
        let folder = folder(pack)
        return pack.filesNeeded(by: config).contains { !FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }

    public func typesBetterWithNewer(_ pack: LanguagePack, for config: Config) -> Bool {
        guard pack == .chinesePinyin else { return false }
        let folder = folder(pack)
        return lacksFiles(pack, for: config)
            || config.typedPinyin.packDataItTypesBestWith.contains {
                !FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
            }
    }

    public func lacksOwnFiles(_ pack: LanguagePack) -> Bool {
        guard let own = pack.ownFiles, let record = installed(pack), SemVer.compare(record.version, own.since) >= 0 else { return false }
        let folder = folder(pack)
        return own.files.contains { !FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }
}

public enum LanguagePackMigration {
    public static func wantsChinese(configFile: URL = Config.defaultURL, rimeUserFolder: URL) -> Bool {
        if FileManager.default.fileExists(atPath: configFile.path) {
            guard let data = try? Data(contentsOf: configFile), let config = try? OutsideJSON.decode(Config.self, from: data) else {
                return true
            }
            return config.inputLanguages.contains(.chinese)
        }
        return hasDeployed(rimeUserFolder)
    }

    public static func hasDeployed(_ rimeUserFolder: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: rimeUserFolder.appendingPathComponent("installation.yaml").path)
            || fm.fileExists(atPath: rimeUserFolder.appendingPathComponent("build").path)
    }
}
