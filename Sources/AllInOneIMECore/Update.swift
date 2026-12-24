import Crypto
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct UpdateManifest: Decodable, Equatable, Sendable {
    public var schema: Int
    public var generated: String?
    public var version: String
    public var build: String
    public var minimumSystemVersion: String
    public var url: String
    public var sha256: String
    public var size: Int64
    public var notesURL: String?
    public var summary: [String: String]?
    public var share: Int?

    public func summary(chinese: Bool) -> String? {
        let text = summary?[chinese ? "zh" : "en"] ?? summary?["en"]
        return text?.isEmpty == false ? text : nil
    }
}

public enum UpdateError: Error, LocalizedError, Equatable {
    case unreachable(String)
    case http(status: Int, file: String)
    case tooLarge(String)
    case missingSignature
    case badSignature
    case unsupportedSchema(Int)
    case malformedManifest
    case notNewer(String)
    case needsNewerSystem(String)
    case invalidManifest(String)
    case sizeMismatch
    case hashMismatch
    case unpack(String)
    case invalidApp(String)
    case notInstalled
    case cancelled

    public var errorDescription: String? {
        switch self {
        case let .unreachable(host): return "Can't reach \(host)"
        case let .http(status, file): return "The update server answered HTTP \(status) for \(file)"
        case let .tooLarge(file): return "\(file) is larger than the update manifest says"
        case .missingSignature: return "The update manifest isn't signed"
        case .badSignature: return "The update manifest failed its signature check (it may be mid-update: try again in a few minutes)"
        case let .unsupportedSchema(schema): return "The update manifest needs a newer AllInOneIME (schema \(schema))"
        case .malformedManifest: return "The update manifest can't be read"
        case let .notNewer(version): return "Version \(version) isn't newer than this one; nothing was changed"
        case let .needsNewerSystem(version): return "This update needs macOS \(version) or later"
        case let .invalidManifest(detail): return "The update manifest has a bad entry: \(detail)"
        case .sizeMismatch: return "The download's size doesn't match the signed manifest; nothing was changed"
        case .hashMismatch: return "The download doesn't match the signed manifest; nothing was changed"
        case let .unpack(detail): return "Couldn't unpack the update: \(detail)"
        case let .invalidApp(detail): return "The update isn't a valid AllInOneIME: \(detail)"
        case .notInstalled: return "This copy of AllInOneIME isn't the installed one; download the installer instead"
        case .cancelled: return "Cancelled"
        }
    }
}

public enum UpdateURLPolicy {
    public static let site = "allinoneime.com"
    public static let releasesPath = "/MicroZ-LLC/AllInOneIME/releases/download/"
    public static let releasesRepositoryPath = "/MicroZ-LLC/AllInOneIME-releases/releases/download/"
    public static let releaseAssetHosts: Set<String> = ["objects.githubusercontent.com", "release-assets.githubusercontent.com"]

    public static func allowsManifest(_ url: URL, allowsLocalHTTP: Bool) -> Bool {
        if allowsLocalHTTP, isLocal(url) { return true }
        return isPlainHTTPS(url) && host(url) == site
    }

    public static func allowsDownload(_ url: URL, allowsLocalHTTP: Bool) -> Bool {
        if allowsLocalHTTP, isLocal(url) { return true }
        guard isPlainHTTPS(url) else { return false }
        switch host(url) {
        case site: return true
        case "github.com":
            return [releasesPath, releasesRepositoryPath].contains { url.path.hasPrefix($0) } && !url.path.contains("/../")
        default: return false
        }
    }

    public static func allowsManifestRedirect(to url: URL, from origin: URL, allowsLocalHTTP: Bool) -> Bool {
        if allowsLocalHTTP, isLocal(url), isLocal(origin) { return true }
        return isPlainHTTPS(url) && (host(url) == host(origin) || host(url) == site)
    }

    public static func allowsRedirect(to url: URL, allowsLocalHTTP: Bool) -> Bool {
        if allowsDownload(url, allowsLocalHTTP: allowsLocalHTTP) { return true }
        return isPlainHTTPS(url) && releaseAssetHosts.contains(host(url))
    }

    static func host(_ url: URL) -> String { url.host?.lowercased() ?? "" }

    static func isPlainHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && (url.port == nil || url.port == 443) && url.user == nil && url.password == nil
    }

    static func isLocal(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && LanguagePackLibrary.isLocal(url)
    }
}

public enum UpdateSchedule {
    public static let interval: TimeInterval = 24 * 3600
    public static let retryInterval: TimeInterval = 3600

    public static func isDue(now: Date, lastSuccess: Date?, lastAttempt: Date?, enabled: Bool) -> Bool {
        guard enabled else { return false }
        func elapsed(_ date: Date?, _ interval: TimeInterval) -> Bool {
            guard let date else { return true }
            let since = now.timeIntervalSince(date)
            return since < 0 || since >= interval
        }
        return elapsed(lastSuccess, interval) && elapsed(lastAttempt, retryInterval)
    }
}

public enum InstallID {
    public static let length = 16

    public static func make() -> String {
        var generator = SystemRandomNumberGenerator()
        let hex = String(generator.next() as UInt64, radix: 16)
        return String(repeating: "0", count: length - hex.count) + hex
    }

    public static func isValid(_ text: String?) -> Bool {
        guard let text, text.utf8.count == length else { return false }
        return text.allSatisfy { "0123456789abcdef".contains($0) }
    }
}

public enum UpdateAvailability: Equatable, Sendable {
    case upToDate
    case available
    case needsNewerSystem
}

public struct UpdatePayload: Equatable, Sendable {
    public var inputMethod: URL
    public var settingsApp: URL

    public init(inputMethod: URL, settingsApp: URL) {
        self.inputMethod = inputMethod
        self.settingsApp = settingsApp
    }
}

public struct Updater: Sendable {
    public static let publicKey = Data(base64Encoded: "+zppTAxWuTfrxrrxaK1aSQUv9fGX/A2gSeIImImme14=")!
    public static let schema = 1
    public static let maxManifestBytes = 64 << 10
    public static let maxArchiveBytes: Int64 = 1 << 30
    public static let inputMethodName = "AllInOneIME.app"
    public static let installedInputMethodName = "AllInOneIME Input.app"
    public static let settingsAppName = "AllInOneIME Settings.app"
    public static let bundleID = "com.allinoneime.inputmethod.AllInOneIME"
    public static let settingsBundleID = "com.allinoneime.settings"

    public var manifestURL: URL
    public var publicKey: Data
    public var configuration: URLSessionConfiguration
    public var currentVersion: String
    public var systemVersion: String
    public var allowsLocalHTTP: Bool
    public var installID: String?
    public var product = "AllInOneIME"
    public var manifestTimeout: TimeInterval = 60

    public init(manifestURL: URL, publicKey: Data = Updater.publicKey,
                configuration: URLSessionConfiguration? = nil, currentVersion: String = AppVersion.string,
                systemVersion: String = Updater.thisSystem, allowsLocalHTTP: Bool = false, installID: String? = nil) {
        self.manifestURL = manifestURL
        self.publicKey = publicKey
        self.configuration = configuration ?? Self.makeConfiguration()
        self.currentVersion = currentVersion
        self.systemVersion = systemVersion
        self.allowsLocalHTTP = allowsLocalHTTP
        self.installID = installID
    }

    public var manifestUserAgent: String? {
        guard let installID, InstallID.isValid(installID) else { return nil }
        return "\(product)/\(currentVersion) (install \(installID))"
    }

    public static var thisSystem: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    static func makeConfiguration() -> URLSessionConfiguration {
        let configuration = LanguagePackLibrary.makeConfiguration()
        configuration.timeoutIntervalForRequest = 30
        return configuration
    }

    public func fetchManifest() async throws -> (manifest: UpdateManifest, data: Data, signature: Data) {
        guard UpdateURLPolicy.allowsManifest(manifestURL, allowsLocalHTTP: allowsLocalHTTP) else {
            throw UpdateError.invalidManifest(manifestURL.absoluteString)
        }
        let signatureURL = URL(string: manifestURL.absoluteString + ".sig")!
        let data = try await fetch(manifestURL, limit: Self.maxManifestBytes, userAgent: manifestUserAgent)
        let signature: Data
        do {
            signature = try await fetch(signatureURL, limit: 4096)
        } catch UpdateError.http(status: 404, _) {
            throw UpdateError.missingSignature
        }
        return (try Self.verify(manifest: data, signature: signature, publicKey: publicKey), data, signature)
    }

    public static func verify(manifest data: Data, signature: Data, publicKey: Data) throws -> UpdateManifest {
        do {
            try PluginLibrary.checkSignature(data, signature: signature, publicKey: publicKey)
        } catch PluginLibraryError.missingSignature {
            throw UpdateError.missingSignature
        } catch {
            throw UpdateError.badSignature
        }
        struct Schema: Decodable { var schema: Int }
        guard let schema = try? JSONDecoder().decode(Schema.self, from: data).schema else { throw UpdateError.malformedManifest }
        guard schema == Self.schema else { throw UpdateError.unsupportedSchema(schema) }
        guard let manifest = try? JSONDecoder().decode(UpdateManifest.self, from: data) else { throw UpdateError.malformedManifest }
        return manifest
    }

    public func availability(of manifest: UpdateManifest) -> UpdateAvailability {
        guard SemVer.compare(manifest.version, currentVersion) > 0 else { return .upToDate }
        return SemVer.compare(systemVersion, manifest.minimumSystemVersion) >= 0 ? .available : .needsNewerSystem
    }

    public func check() async throws -> (manifest: UpdateManifest, availability: UpdateAvailability, data: Data, signature: Data) {
        let fetched = try await fetchManifest()
        return (fetched.manifest, availability(of: fetched.manifest), fetched.data, fetched.signature)
    }

    public func archiveURL(_ manifest: UpdateManifest) throws -> URL {
        switch availability(of: manifest) {
        case .upToDate: throw UpdateError.notNewer(manifest.version)
        case .needsNewerSystem: throw UpdateError.needsNewerSystem(manifest.minimumSystemVersion)
        case .available: break
        }
        guard manifest.sha256.count == 64, manifest.sha256.allSatisfy(\.isHexDigit) else { throw UpdateError.invalidManifest("sha256") }
        guard manifest.size > 0, manifest.size <= Self.maxArchiveBytes else { throw UpdateError.invalidManifest("size") }
        guard let url = URL(string: manifest.url), UpdateURLPolicy.allowsDownload(url, allowsLocalHTTP: allowsLocalHTTP) else {
            throw UpdateError.invalidManifest(manifest.url)
        }
        return url
    }

    public func download(_ manifest: UpdateManifest, to file: URL,
                         progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let url = try archiveURL(manifest)
        let local = allowsLocalHTTP
        let hash: String
        do {
            hash = try await Download.run(url, to: file, expectedSize: manifest.size, configuration: configuration,
                                          allowsLocalHTTP: local,
                                          allowsRedirect: { UpdateURLPolicy.allowsRedirect(to: $0, allowsLocalHTTP: local) },
                                          progress: progress)
        } catch let error as LanguagePackError {
            try? FileManager.default.removeItem(at: file)
            switch error {
            case .hashMismatch, .tooLarge: throw UpdateError.sizeMismatch
            case let .http(status, name): throw UpdateError.http(status: status, file: name)
            case let .unreachable(host): throw UpdateError.unreachable(host)
            case .cancelled: throw UpdateError.cancelled
            default: throw UpdateError.unpack(error.localizedDescription)
            }
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        guard hash == manifest.sha256.lowercased() else {
            try? FileManager.default.removeItem(at: file)
            throw UpdateError.hashMismatch
        }
    }

    private func fetch(_ url: URL, limit: Int, userAgent: String? = nil) async throws -> Data {
        let unreachable = UpdateError.unreachable(url.host ?? url.absoluteString)
        let seconds = manifestTimeout
        return try await withThrowingTaskGroup(of: Data?.self) { group in
            group.addTask { try await self.read(url, limit: limit, userAgent: userAgent) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
                return nil
            }
            defer { group.cancelAll() }
            while let next = try await group.next() {
                if let data = next { return data }
                if !Task.isCancelled { throw unreachable }
            }
            throw unreachable
        }
    }

    private func read(_ url: URL, limit: Int, userAgent: String?) async throws -> Data {
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var data = Data()
        do {
            let redirects = ManifestRedirects(from: url, allowsLocalHTTP: allowsLocalHTTP)
            var request = URLRequest(url: url)
            if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
            let (bytes, response) = try await HTTPStream.bytes(for: request, session: session, redirect: { redirects.request($0) })
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw UpdateError.http(status: status, file: url.lastPathComponent) }
            guard response.expectedContentLength <= Int64(limit) else { throw UpdateError.tooLarge(url.lastPathComponent) }
            for try await byte in bytes {
                guard data.count < limit else { throw UpdateError.tooLarge(url.lastPathComponent) }
                data.append(byte)
            }
        } catch let error as UpdateError {
            throw error
        } catch is CancellationError {
            throw UpdateError.cancelled
        } catch {
            throw UpdateError.unreachable(url.host ?? url.absoluteString)
        }
        return data
    }
}

struct ManifestRedirects: Sendable {
    let origin: URL
    let allowsLocalHTTP: Bool

    init(from origin: URL, allowsLocalHTTP: Bool) {
        self.origin = origin
        self.allowsLocalHTTP = allowsLocalHTTP
    }

    func request(_ request: URLRequest) -> URLRequest? {
        guard let url = request.url, UpdateURLPolicy.allowsManifestRedirect(to: url, from: origin, allowsLocalHTTP: allowsLocalHTTP)
        else { return nil }
        return request
    }
}

public struct UpdateResult: Codable, Equatable, Sendable {
    public var from: String
    public var to: String
    public var ok: Bool
    public var error: String?
    public var launchError: String?
    public var date: Date

    public init(from: String, to: String, ok: Bool, error: String? = nil, launchError: String? = nil,
                date: Date = Platform.current.clock.now) {
        self.from = from
        self.to = to
        self.ok = ok
        self.error = error
        self.launchError = launchError
        self.date = date
    }

    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public static func read(_ url: URL) -> UpdateResult? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: url)).flatMap { try? decoder.decode(UpdateResult.self, from: $0) }
    }
}
