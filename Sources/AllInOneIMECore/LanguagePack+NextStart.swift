import Foundation

extension LanguagePackStore {
    func next(_ pack: LanguagePack) -> URL {
        directory.appendingPathComponent(".\(pack.id).next", isDirectory: true)
    }

    private func removal(_ pack: LanguagePack) -> URL {
        directory.appendingPathComponent(".\(pack.id).remove")
    }

    func keepForNextStart(_ prepared: PreparedLanguagePack, pack: LanguagePack) throws {
        let files = FileManager.default
        try Self.write(prepared.record, of: pack, into: prepared.folder)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try? files.removeItem(at: next(pack))
        try files.moveItem(at: prepared.folder, to: next(pack))
    }

    public func preparedForNextStart(_ pack: LanguagePack) -> LanguagePackRecord? {
        guard let data = try? Data(contentsOf: next(pack).appendingPathComponent("install.json")),
            let record = try? JSONDecoder().decode(LanguagePackRecord.self, from: data), record.id == pack.id
        else { return nil }
        return record
    }

    public func removesAtNextStart(_ pack: LanguagePack) -> Bool {
        FileManager.default.fileExists(atPath: removal(pack).path)
    }

    public func removeAtNextStart(_ pack: LanguagePack) throws {
        try Data().write(to: removal(pack))
    }

    public func keepAfterAll(_ pack: LanguagePack) {
        try? FileManager.default.removeItem(at: removal(pack))
    }

    public enum Started: Equatable, Sendable {
        case asItWas
        case removed
        case wentBack
        case onTrial(LanguagePackRecord)
    }

    public func beforeStart(_ pack: LanguagePack, now: Date = Date()) -> Started {
        if removesAtNextStart(pack) {
            guard (try? remove(pack)) != nil else { return .asItWas }
            try? FileManager.default.removeItem(at: next(pack))
            keepAfterAll(pack)
            return .removed
        }
        if settle(pack) { return .wentBack }
        guard let record = preparedForNextStart(pack) else { return .asItWas }
        defer { try? FileManager.default.removeItem(at: next(pack)) }
        guard let installed = installed(pack), SemVer.compare(record.version, installed.version) >= 0,
            autoUpdateRecord(pack)?.refuses(record.version) != true
        else { return .asItWas }
        let kept = autoUpdateRecord(pack)
        do {
            try writeAutoUpdate(pack, .refusing(record.version, after: kept, now: now))
            try swapThroughSpare(next(pack), record: record, pack: pack)
            return .onTrial(record)
        } catch {
            keepAutoUpdate(pack, hasFolder(pack) ? kept : nil)
            LanguagePackAutoUpdate.log.error("language pack \(pack.id): \(record.version) not put in place: \(type(of: error))")
            return .asItWas
        }
    }

    public func passedTrial(_ pack: LanguagePack) {
        keepAutoUpdate(pack, nil)
        discardSpare(pack)
    }
}
