import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

final class PackRemovedMidUpdateStub: URLProtocol, @unchecked Sendable {
    struct Host {
        var responses: [String: Data] = [:]
        var onArchive: (@Sendable () -> Void)?
        var asked: [String] = []
    }

    private static let hosts = Locked<[String: Host]>(initialState: [:])

    static func serve(_ url: String, _ body: Data) {
        let host = URL(string: url)?.host ?? ""
        hosts.withLock { $0[host, default: Host()].responses[url] = body }
    }

    static func onNextArchive(host: String, _ action: @escaping @Sendable () -> Void) {
        hosts.withLock { $0[host, default: Host()].onArchive = action }
    }

    static func asked(host: String) -> [String] { hosts.withLock { $0[host]?.asked ?? [] } }

    static func forget(host: String) { _ = hosts.withLock { $0.removeValue(forKey: host) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let host = url.host ?? ""
        let (body, action) = Self.hosts.withLock { hosts -> (Data?, (@Sendable () -> Void)?) in
            hosts[host, default: Host()].asked.append(url.absoluteString)
            var action: (@Sendable () -> Void)?
            if url.path.contains("/assets/") {
                action = hosts[host]?.onArchive
                hosts[host]?.onArchive = nil
            }
            return (hosts[host]?.responses[url.absoluteString], action)
        }
        action?()
        let status = body == nil ? 404 : 200
        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:]) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: body ?? Data("Not Found".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("A pack removed during its automatic update stays removed", .serialized)
struct AutoUpdateRemovedPackAcceptanceTests {
    static let appVersion = "0.7.7"
    static let start = Date(timeIntervalSince1970: 1_796_000_000)
    static let later: TimeInterval = 6 * 3600 + 60

    static var config: Config {
        var config = Config.fresh
        config.setOrder([Language.chinese, .english])
        return config
    }

    static func data(_ version: String) -> [String: String] {
        ["default.yaml": "config_version: \(version)", "rime_ice.schema.yaml": "schema: {}", "build/rime_ice.table.bin": "table \(version)",
         "cn_dicts/8105.dict.yaml": "dictionary \(version)"]
    }

    static func newPack(_ version: String) -> [String: String] {
        var files = data(version)
        for name in PinyinScheme.quickData { files[name] = "# \(name)" }
        files[ShapeCode.cangjie.tablePath] = "日\ta\n"
        files["lua/date_translator.lua"] = "-- date_translator (stand-in)\n"
        files["lua/lunar.db"] = "\u{0}lunar\u{0}"
        files["lua/LICENSE"] = "rime-ice's LICENSE (stand-in)\n"
        return files
    }

    static func library(_ lib: TestPackLibrary) throws -> LanguagePackLibrary {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PackRemovedMidUpdateStub.self]
        return LanguagePackLibrary(baseURL: try #require(URL(string: lib.base)), publicKey: lib.key.publicKey.rawRepresentation,
                                   configuration: configuration, appVersion: appVersion, store: lib.store)
    }

    static func publish(_ lib: TestPackLibrary, _ archive: Data, version: String, minAppVersion: String) -> [String: Any] {
        let name = "zh-pinyin-\(version)-\(UUID().uuidString.prefix(4)).tar.xz"
        PackRemovedMidUpdateStub.serve(lib.base + "assets/" + name, archive)
        return ["id": "zh-pinyin", "version": version, "minAppVersion": minAppVersion, "url": "assets/" + name,
                "sha256": PluginLibrary.sha256(archive), "size": archive.count, "installedSize": 100]
    }

    static func serveIndex(_ lib: TestPackLibrary, _ packs: [[String: Any]]) throws {
        let data = try JSONSerialization.data(withJSONObject: ["schema": 1, "packs": packs], options: [.sortedKeys])
        PackRemovedMidUpdateStub.serve(lib.base + "packs.json", data)
        PackRemovedMidUpdateStub.serve(lib.base + "packs.json.sig", Data(try lib.key.signature(for: data).base64EncodedString().utf8))
    }

    static func userInstallsOld(_ lib: TestPackLibrary, _ old: [String: Any]) async throws {
        try serveIndex(lib, [old])
        let record = try await library(lib).install(.chinesePinyin)
        try #require(record.version == "1.0.0" && lib.store.installed(.chinesePinyin)?.version == "1.0.0")
    }

    static func triggerWhileTheUserRemoves(_ lib: TestPackLibrary, old: [String: Any], newer: [String: Any], at time: Date) async throws -> Bool {
        try serveIndex(lib, [old, newer])
        let removal = Locked<Result<Void, Error>?>(initialState: nil)
        let store = lib.store
        PackRemovedMidUpdateStub.onNextArchive(host: lib.host) {
            let result = Result { try store.remove(.chinesePinyin) }
            removal.withLock { $0 = result }
        }
        await AutoUpdateSeam.trigger(try library(lib), config: config, now: time)
        guard let result = removal.withLock({ $0 }) else { return false }
        try result.get()
        return true
    }

    static func leftovers(_ lib: TestPackLibrary) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: lib.store.directory.path)) ?? []).filter { $0.contains(".tmp-") }
    }

    @Test(.enabled(if: Available.packArchives, "no language packs on Linux yet"))
    func aPackRemovedWhileItsUpdateDownloadsStaysRemoved() async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp(); PackRemovedMidUpdateStub.forget(host: lib.host) }
        let old = Self.publish(lib, try lib.archive(version: "1.0.0", files: Self.data("1.0.0")), version: "1.0.0", minAppVersion: "0.7.6")
        let newer = Self.publish(lib, try lib.archive(version: "1.1.0", files: Self.newPack("1.1.0")), version: "1.1.0", minAppVersion: Self.appVersion)
        try await Self.userInstallsOld(lib, old)

        let removed = try await Self.triggerWhileTheUserRemoves(lib, old: old, newer: newer, at: Self.start)
        try #require(removed, "the newer archive was never asked for (the update didn't run): \(PackRemovedMidUpdateStub.asked(host: lib.host))")

        let installed = lib.store.installed(.chinesePinyin)
        #expect(installed == nil, "the pack the user removed came back: \(installed.map { "\($0.version) (\($0.source))" } ?? "")")
        let folder = lib.store.folder(.chinesePinyin)
        #expect(!FileManager.default.fileExists(atPath: folder.path), "the removed pack's folder is back: \(folder.path)")
        #expect(Self.leftovers(lib).isEmpty, "nothing left aside: \(Self.leftovers(lib))")
    }

    @Test(.enabled(if: Available.packArchives, "no language packs on Linux yet"))
    func removalsDuringTheUpdateAreNoFailures() async throws {
        let lib = TestPackLibrary()
        defer { lib.cleanUp(); PackRemovedMidUpdateStub.forget(host: lib.host) }
        let old = Self.publish(lib, try lib.archive(version: "1.0.0", files: Self.data("1.0.0")), version: "1.0.0", minAppVersion: "0.7.6")
        let newer = Self.publish(lib, try lib.archive(version: "1.1.0", files: Self.newPack("1.1.0")), version: "1.1.0", minAppVersion: Self.appVersion)
        var time = Self.start

        for round in 1...LanguagePackAutoUpdate.failuresShown {
            try await Self.userInstallsOld(lib, old)
            let removed = try await Self.triggerWhileTheUserRemoves(lib, old: old, newer: newer, at: time)
            try #require(removed, "round \(round): the newer archive was never asked for")
            #expect(lib.store.installed(.chinesePinyin) == nil, "round \(round): the pack the user removed came back")
            time += Self.later
        }

        try await Self.userInstallsOld(lib, old)
        let library = try Self.library(lib)
        #expect(!lib.store.autoUpdateKeepsFailing(.chinesePinyin), "removals were counted as failed updates")
        #expect(AutoUpdateSeam.doctorFact(library, config: Self.config) == .installed,
                "1.0.0 installed again: no \"needs an update\" after the user's removals")

        try Self.serveIndex(lib, [old, newer])
        await AutoUpdateSeam.trigger(library, config: Self.config, now: time)
        #expect(lib.store.installed(.chinesePinyin)?.version == "1.1.0",
                "nobody removing it, the update installs 1.1.0: \(lib.store.installed(.chinesePinyin)?.version ?? "nothing installed")")
    }
}
