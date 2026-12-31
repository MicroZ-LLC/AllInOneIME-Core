import Foundation

public enum LanguagePackAutoUpdate {
    public static let retryInterval: TimeInterval = 6 * 3600
    public static let failuresShown = 3

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "packs")

    public enum Outcome: Equatable, Sendable {
        case off
        case notInstalled
        case waiting
        case upToDate
        case installed(LanguagePackRecord)
        case failed
    }

    struct Record: Codable, Equatable {
        var target: String?
        var failures: Int
        var failed: Date
        var refused: Bool?
        var refusedBefore: [String]?

        private var allRefused: [String] { (refusedBefore ?? []) + (refused == true ? [target].compactMap(\.self) : []) }

        static func refusing(_ version: String, after kept: Record?, now: Date) -> Record {
            Record(
                target: version, failures: (kept?.target == version ? kept?.failures ?? 0 : 0) + 1, failed: now, refused: true,
                refusedBefore: kept?.refusals(besides: version))
        }

        func refuses(_ version: String) -> Bool {
            allRefused.contains { SemVer.compare($0, version) == 0 }
        }

        func refusals(besides version: String) -> [String]? {
            let others = allRefused.filter { SemVer.compare($0, version) != 0 }
            return others.isEmpty ? nil : others
        }
    }

    @discardableResult
    public static func run(
        _ pack: LanguagePack = .chinesePinyin, library: LanguagePackLibrary, config: Config,
        now: Date = Date(), shell: LanguagePackShell = .immediate
    ) async -> Outcome {
        var attempt = Attempt(pack: pack, library: library, shell: shell, config: config, now: now)
        let outcome = await attempt.run()
        attempt.prepared?.discard()
        return outcome
    }

    @discardableResult
    public static func install(
        _ pack: LanguagePack, library: LanguagePackLibrary, shell: LanguagePackShell = .immediate,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> LanguagePackRecord {
        let store = library.store
        try await LanguagePackSwitch(pack: pack, store: store, shell: shell).finishAnEarlierWayBack()
        let index = try await library.fetchIndex()
        if let file = library.authorFile(of: pack, in: index) {
            return try await install(file, of: pack, library: library, shell: shell, progress: progress)
        }
        let choice = try library.choose(pack, in: index)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        guard shell.hasRoom(toDownload: choice.entry, in: store.directory) else { throw CocoaError(.fileWriteOutOfSpace) }
        let prepared = try await library.prepare(choice.entry, pack: pack, progress: progress)
        defer { prepared.discard() }
        return try await LanguagePackTurn.take(pack, in: store) {
            guard shell.hasRoom(toSwitchTo: prepared, in: store.directory) else { throw CocoaError(.fileWriteOutOfSpace) }
            return try await LanguagePackSwitch(pack: pack, store: store, shell: shell)
                .putInPlace(prepared, asUpgrade: choice.isUpgrade, now: Date())
        }
    }

    private static func install(
        _ file: LanguagePackIndex.AuthorFile, of pack: LanguagePack, library: LanguagePackLibrary, shell: LanguagePackShell,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> LanguagePackRecord {
        let store = library.store
        guard store.installed(pack) == nil else { throw LanguagePackError.noNewerVersion(pack.id) }
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        guard shell.hasRoom(for: file, in: store.directory) else { throw CocoaError(.fileWriteOutOfSpace) }
        let prepared = try await library.prepare(file, pack: pack, progress: progress)
        defer { prepared.discard() }
        return try await LanguagePackTurn.take(pack, in: store) {
            try await LanguagePackSwitch(pack: pack, store: store, shell: shell).putInPlace(prepared, asUpgrade: false, now: Date())
        }
    }

    static func isRecent(_ date: Date, now: Date) -> Bool {
        let since = now.timeIntervalSince(date)
        return since >= 0 && since < retryInterval
    }

    static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }
}

extension LanguagePackStore {
    func autoUpdateFile(_ pack: LanguagePack) -> URL {
        directory.appendingPathComponent(".\(pack.id).autoupdate.json")
    }

    func autoUpdateRecord(_ pack: LanguagePack) -> LanguagePackAutoUpdate.Record? {
        guard let data = try? Data(contentsOf: autoUpdateFile(pack)) else { return nil }
        return try? JSONDecoder().decode(LanguagePackAutoUpdate.Record.self, from: data)
    }

    func keepAutoUpdate(_ pack: LanguagePack, _ record: LanguagePackAutoUpdate.Record?) {
        let file = autoUpdateFile(pack)
        guard let record else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        do {
            try writeAutoUpdate(pack, record)
        } catch {
            LanguagePackAutoUpdate.log.error(
                "language pack \(pack.id): automatic update's state not kept: \(type(of: error)), \(private: error.localizedDescription)")
        }
    }

    func writeAutoUpdate(_ pack: LanguagePack, _ record: LanguagePackAutoUpdate.Record) throws {
        let file = autoUpdateFile(pack)
        try JSONEncoder().encode(record).write(to: file, options: .atomic)
    }

    public func autoUpdateKeepsFailing(_ pack: LanguagePack) -> Bool {
        guard let kept = autoUpdateRecord(pack), let target = kept.target,
            kept.refused == true || kept.failures >= LanguagePackAutoUpdate.failuresShown,
            let installed = installed(pack)
        else { return false }
        return SemVer.compare(target, installed.version) > 0
    }
}
