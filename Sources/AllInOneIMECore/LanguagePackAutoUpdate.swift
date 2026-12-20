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
    }

    @discardableResult
    public static func run(_ pack: LanguagePack = .chinesePinyin, library: LanguagePackLibrary, config: Config,
                           now: Date = Date()) async -> Outcome {
        guard config.checkForUpdates else { return .off }
        let store = library.store
        guard let installed = store.installed(pack) else { return .notInstalled }
        let kept = store.autoUpdateRecord(pack)
        if let kept, isRecent(kept.failed, now: now) { return .waiting }
        let entry: LanguagePackIndex.Entry?
        do {
            entry = library.newest(pack, in: try await library.fetchIndex())
        } catch {
            guard !Task.isCancelled else { return .failed }
            guard store.installed(pack) != nil else { return .notInstalled }
            store.keepAutoUpdate(pack, Record(target: kept?.target, failures: kept?.failures ?? 0, failed: now))
            log.error("language pack \(pack.id): automatic update: the index couldn't be read: \(type(of: error)), \(private: describe(error))")
            return .failed
        }
        guard let entry, SemVer.compare(entry.version, installed.version) > 0 else {
            if kept != nil { store.keepAutoUpdate(pack, nil) }
            return .upToDate
        }
        do {
            let record = try await library.install(entry, pack: pack, replacing: installed)
            store.keepAutoUpdate(pack, nil)
            log.notice("language pack \(pack.id) \(record.version) installed by the automatic update (was \(installed.version))")
            return .installed(record)
        } catch {
            if Task.isCancelled || (error as? LanguagePackError) == .cancelled { return .failed }
            if (error as? LanguagePackError) == .removed(pack.id) || store.installed(pack) == nil {
                log.notice("language pack \(pack.id): automatic update to \(entry.version) stopped: the pack was removed")
                return .notInstalled
            }
            let failures = kept?.target == entry.version ? (kept?.failures ?? 0) + 1 : 1
            store.keepAutoUpdate(pack, Record(target: entry.version, failures: failures, failed: now))
            let failed = "language pack \(pack.id): automatic update to \(entry.version) failed (\(failures) in a row)"
            log.error("\(failed), \(installed.version) kept: \(type(of: error)), \(private: describe(error))")
            return .failed
        }
    }

    static func isRecent(_ date: Date, now: Date) -> Bool {
        let since = now.timeIntervalSince(date)
        return since >= 0 && since < retryInterval
    }

    private static func describe(_ error: Error) -> String {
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
            try JSONEncoder().encode(record).write(to: file, options: .atomic)
        } catch {
            LanguagePackAutoUpdate.log.error("language pack \(pack.id): automatic update's state not kept: \(type(of: error)), \(private: error.localizedDescription)")
        }
    }

    public func autoUpdateKeepsFailing(_ pack: LanguagePack) -> Bool {
        guard let kept = autoUpdateRecord(pack), let target = kept.target, kept.failures >= LanguagePackAutoUpdate.failuresShown,
              let installed = installed(pack) else { return false }
        return SemVer.compare(target, installed.version) > 0
    }
}
