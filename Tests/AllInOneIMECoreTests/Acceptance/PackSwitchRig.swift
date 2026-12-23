import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct PackSwitchRig: Sendable {
    struct Offer: Sendable {
        var version: String
        var files: [String: String] = [:]
        var sha256 = String(repeating: "0", count: 64)
        var size = 1
        var url = "assets/never/asked.tar.xz"
        var installedSize: Int? = 100
        var minAppVersion = PackSwitchRig.appVersion
    }

    static let appVersion = "0.7.9"
    static let hour: TimeInterval = 3600

    let pack: LanguagePack
    let lib = TestPackLibrary()
    let shell: PackSwitchRecorder
    let start = Date()
    let old: [String: String]

    var store: LanguagePackStore { lib.store }

    init(_ pack: LanguagePack = .chinesePinyin, installed version: String? = "1.0.0", without missing: [String] = []) throws {
        self.pack = pack
        let store = lib.store
        let shell = PackSwitchRecorder { store.installed(pack)?.version ?? "none" }
        self.shell = shell
        old = try version.map { try Self.files(pack, $0).filter { !missing.contains($0.key) } } ?? [:]
        PackSwitchServer.whenAsked(host: lib.host) { url in
            if url.lastPathComponent == LanguagePackLibrary.indexName { shell.note(.index) }
            if url.path.contains("/assets/") { shell.note(.archive, url.deletingLastPathComponent().lastPathComponent) }
        }
        if let version { try putInstalled(old, version: version) }
    }

    func cleanUp() {
        PackSwitchServer.forget(host: lib.host)
        let files = FileManager.default
        for path in (try? files.subpathsOfDirectory(atPath: lib.root.path)) ?? [] {
            let item = lib.root.appendingPathComponent(path).path
            let kind = (try? files.attributesOfItem(atPath: item))?[.type] as? FileAttributeType
            if kind == .typeDirectory { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: item) }
        }
        lib.cleanUp()
    }

    static func files(_ pack: LanguagePack, _ version: String) throws -> [String: String] {
        var files = ["pack.json": #"{"id":"\#(pack.id)","version":"\#(version)"}"#, "only-in-\(version).txt": version]
        guard pack == .chinesePinyin else {
            let table = try #require(pack.requiredFiles.last)
            files[table] = try String(contentsOf: PackData.folder.appendingPathComponent("\(pack.id)/\(table)"), encoding: .utf8)
            return files
        }
        files["default.yaml"] = "config_version: \(version)"
        files["rime_ice.schema.yaml"] = "schema: {}"
        files["build/rime_ice.table.bin"] = "table \(version)"
        files["cn_dicts/8105.dict.yaml"] = "dictionary \(version)"
        files["lua/date_translator.lua"] = "-- date_translator \(version)\n"
        for name in pack.ownFiles?.files ?? [] { files[name] = "# \(name)" }
        return files
    }

    static func write(_ files: [String: String], to folder: URL) throws {
        for (path, text) in files {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
    }

    func putInstalled(_ files: [String: String], version: String) throws {
        let folder = store.folder(pack)
        try? FileManager.default.removeItem(at: folder)
        try Self.write(files, to: folder)
        let record = LanguagePackRecord(id: pack.id, version: version, source: .library, sha256: String(repeating: "0", count: 64))
        try JSONEncoder().encode(record).write(to: folder.appendingPathComponent("install.json"))
    }

    func publish(_ version: String, adding more: [String: String] = [:], installedSize: Int? = 100) throws -> Offer {
        let files = try Self.files(pack, version).merging(more) { $1 }
        let folder = lib.root.appendingPathComponent("made-\(UUID().uuidString)", isDirectory: true)
        try Self.write(files, to: folder)
        let archive = try PackSwitchTar.archive(of: folder)
        let url = "assets/\(version)/\(UUID().uuidString).tar.xz"
        PackSwitchServer.serve(lib.base + url, archive)
        return Offer(version: version, files: files, sha256: PluginLibrary.sha256(archive), size: archive.count, url: url,
                     installedSize: installedSize)
    }

    func offer(_ offers: Offer...) throws { try offer(offers) }

    func offer(_ offers: [Offer]) throws {
        let packs = offers.map { offer in
            var entry: [String: Any] = ["id": pack.id, "version": offer.version, "minAppVersion": offer.minAppVersion, "url": offer.url,
                                        "sha256": offer.sha256, "size": offer.size]
            if let installedSize = offer.installedSize { entry["installedSize"] = installedSize }
            return entry
        }
        let data = try JSONSerialization.data(withJSONObject: ["schema": 1, "packs": packs], options: [.sortedKeys])
        PackSwitchServer.serve(lib.base + "packs.json", data)
        PackSwitchServer.serve(lib.base + "packs.json.sig", Data(try lib.key.signature(for: data).base64EncodedString().utf8))
    }

    func offerNew(_ version: String) throws -> Offer {
        let new = try publish(version)
        try offer(new)
        return new
    }

    func breakIndex() { PackSwitchServer.serve(lib.base + "packs.json.sig", Data("not a signature".utf8)) }
    func breakArchive(of offer: Offer) { PackSwitchServer.serve(lib.base + offer.url, Data("not an archive".utf8)) }

    func library(_ store: LanguagePackStore? = nil) throws -> LanguagePackLibrary {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PackSwitchServer.self]
        return LanguagePackLibrary(baseURL: try #require(URL(string: lib.base)), publicKey: lib.key.publicKey.rawRepresentation,
                                   configuration: configuration, appVersion: Self.appVersion, store: store ?? self.store)
    }

    func here<T>(_ body: () async throws -> T) async rethrows -> T {
        var platform = Platform.current
        platform.processes = PackSwitchTar(recorder: shell)
        platform.files = PackSwitchFiles(recorder: shell)
        return try await Platform.$override.withValue(platform) { try await body() }
    }

    @discardableResult
    func run(hours: Double = 0, config: Config = .fresh, app: LanguagePackShell? = nil,
             in store: LanguagePackStore? = nil) async throws -> LanguagePackAutoUpdate.Outcome {
        let library = try library(store), app = app ?? shell.app(), now = start + hours * Self.hour
        return await here { await LanguagePackAutoUpdate.run(pack, library: library, config: config, now: now, shell: app) }
    }

    @discardableResult
    func click(app: LanguagePackShell? = nil, in store: LanguagePackStore? = nil,
               progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> LanguagePackRecord {
        let library = try library(store), app = app ?? shell.app()
        return try await here { try await LanguagePackAutoUpdate.install(pack, library: library, shell: app, progress: progress) }
    }

    func stopped<T: Sendable>(at call: PackSwitchCall, _ nth: Int, _ body: @escaping @Sendable () async throws -> T) async throws -> T {
        let begin = AsyncStream<Void>.makeStream()
        let task = Task {
            for await _ in begin.stream { break }
            return try await body()
        }
        shell.on(call, nth) { task.cancel() }
        begin.continuation.finish()
        return try await task.value
    }

    enum Caller: String, CaseIterable, Sendable { case silentUpdate, click }

    @discardableResult
    func update(by caller: Caller, hours: Double = 0, app: LanguagePackShell? = nil) async throws -> Bool {
        if caller == .click { return (try? await click(app: app)) != nil }
        guard case .installed = try await run(hours: hours, app: app) else { return false }
        return true
    }

    @discardableResult
    func refuse(_ version: String) async throws -> Offer {
        let bad = try offerNew(version)
        shell.answers(true, false)
        try await run()
        try #require(record?.target == version && record?.refused == true && self.version != version, "the trial that refuses it: \(look)")
        shell.startAgain()
        return bad
    }
}

extension PackSwitchRig {
    var version: String? { store.installed(pack)?.version }
    var record: LanguagePackAutoUpdate.Record? { store.autoUpdateRecord(pack) }
    var hasSpare: Bool { Self.hasSpare(pack, in: store) }
    var recordName: String { ".\(pack.id).autoupdate.json" }
    var look: String { Self.look(pack, in: store) }
    var everything: [String: String] { Self.everything(store.directory) }
    var names: [String] { Self.names(store) }
    var allNames: [String] { Self.allNames(store) }

    func changes(since before: [String: String]) -> [String] {
        let now = everything
        return Set(before.keys).union(now.keys).filter { before[$0] != now[$0] && !$0.contains(".removing-") }.sorted()
    }

    static func hasSpare(_ pack: LanguagePack, in store: LanguagePackStore) -> Bool {
        FileManager.default.fileExists(atPath: spare(pack, in: store).path)
    }

    static func spare(_ pack: LanguagePack, in store: LanguagePackStore) -> URL {
        store.directory.appendingPathComponent(".\(pack.id).spare", isDirectory: true)
    }

    static func names(_ store: LanguagePackStore) -> [String] { allNames(store).filter { !$0.contains(".removing-") } }

    static func allNames(_ store: LanguagePackStore) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.directory.path)) ?? []).sorted()
    }

    static func everything(_ folder: URL) -> [String: String] {
        var all: [String: String] = [:]
        for path in (try? FileManager.default.subpathsOfDirectory(atPath: folder.path)) ?? [] {
            all[path] = (try? String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)) ?? "(no text)"
        }
        return all
    }

    static func look(_ pack: LanguagePack, in store: LanguagePackStore) -> String {
        var look = ["live \(store.installed(pack)?.version ?? "none")"]
        if hasSpare(pack, in: store) {
            let data = try? Data(contentsOf: spare(pack, in: store).appendingPathComponent("install.json"))
            let version = data.flatMap { try? JSONDecoder().decode(LanguagePackRecord.self, from: $0) }?.version
            look.append("spare \(version ?? "without its install.json")")
        }
        if let kept = store.autoUpdateRecord(pack) {
            look.append("\(kept.refused == true ? "refused" : "failed") \(kept.target ?? "nothing")")
        }
        return look.joined(separator: ", ")
    }

    static func changed(_ folder: URL) throws -> Date {
        try #require(try FileManager.default.attributesOfItem(atPath: folder.path)[.modificationDate] as? Date)
    }

    static func setChanged(_ folder: URL, to date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: folder.path)
    }

    static func isDeployedAgain(_ folder: URL, after deployment: Date) throws -> Bool {
        try changed(folder).timeIntervalSince1970.rounded(.down) > deployment.timeIntervalSince1970.rounded(.down)
    }

    func holds(_ files: [String: String], in store: LanguagePackStore? = nil) -> Bool {
        let store = store ?? self.store
        var found = Self.everything(store.folder(pack)).filter { $0.value != "(no text)" }
        found["install.json"] = nil
        return store.installed(pack) != nil && found == files
    }

    func installed(_ offer: Offer) -> LanguagePackRecord {
        LanguagePackRecord(id: pack.id, version: offer.version, source: .library, sha256: offer.sha256)
    }

    func keep(target: String?, failures: Int = 1, refused: Bool? = nil, refusedBefore: [String]? = nil, hoursAgo: Double = 7) throws {
        var record: [String: Any] = ["failures": failures, "failed": (start - hoursAgo * Self.hour).timeIntervalSinceReferenceDate]
        if let target { record["target"] = target }
        if let refused { record["refused"] = refused }
        if let refusedBefore { record["refusedBefore"] = refusedBefore }
        try JSONSerialization.data(withJSONObject: record).write(to: store.directory.appendingPathComponent(recordName))
    }

    static func letOthersRun(until isDone: @Sendable () -> Bool) async {
        let end = Date() + 0.5
        for _ in 0..<5_000 where !isDone() && Date() < end { await Task.yield() }
    }

    func film() -> Locked<[String]> {
        let film = Locked<[String]>(initialState: [])
        shell.watch { [pack, store] call, line in
            guard call != .room else { return }
            film.withLock { $0.append("\(line): \(Self.look(pack, in: store))") }
        }
        return film
    }

    static func showsNoTrial(_ film: Locked<[String]>) -> Bool {
        film.withLock { lines in !lines.isEmpty && !lines.contains { $0.contains("spare") || $0.contains("refused") } }
    }

    func copies() -> Locked<[(step: String, store: LanguagePackStore)]> {
        let copies = Locked<[(step: String, store: LanguagePackStore)]>(initialState: [])
        shell.watch { [lib] call, line in
            guard call != .room else { return }
            let copy = LanguagePackStore(directory: lib.root.appendingPathComponent("cut-off-\(UUID().uuidString)", isDirectory: true))
            do {
                try FileManager.default.copyItem(at: lib.store.directory, to: copy.directory)
                copies.withLock { $0.append((line, copy)) }
            } catch {
                Issue.record(error, "the folder at \(line)")
            }
        }
        return copies
    }

    func cutOff(at step: String, by caller: Caller = .silentUpdate, app: LanguagePackShell? = nil) async throws -> LanguagePackStore {
        let copies = copies()
        _ = try await update(by: caller, app: app)
        shell.watch(nil)
        let copy = copies.withLock { $0.last { $0.step == step } }
        return try #require(copy, "the switch never came to \(step): \(shell.diary)").store
    }
}
