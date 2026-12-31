import Foundation

struct LanguagePackSwitch: Sendable {
    let pack: LanguagePack
    let store: LanguagePackStore
    let shell: LanguagePackShell

    func putInPlace(_ prepared: PreparedLanguagePack, asUpgrade: Bool, now: Date) async throws -> LanguagePackRecord {
        if asUpgrade { try checkStillWanted(prepared.record) }
        if asUpgrade, let types = shell.types {
            try await putOnTrial(prepared, types: types, now: now)
        } else {
            try Self.stopIfCancelled()
            let installed = try store.finish(pack, temporary: prepared.folder, record: prepared.record, replacingOnly: asUpgrade)
            await Self.uninterrupted { await shell.reload() }
            return installed
        }
        return prepared.record
    }

    func finishAnEarlierWayBack() async throws {
        guard store.waitsForTheWayBack(pack) else { return }
        try await LanguagePackTurn.take(pack, in: store) { try await finishTheWayBack() }
    }

    private func finishTheWayBack() async throws {
        guard store.waitsForTheWayBack(pack) else { return }
        guard store.settle(pack) else { throw CocoaError(.fileWriteUnknown) }
        await Self.uninterrupted { await shell.reload() }
    }

    private func putOnTrial(_ prepared: PreparedLanguagePack, types: @escaping @Sendable () async -> Bool, now: Date) async throws {
        try await finishTheWayBack()
        let typedBefore = await types()
        try Self.stopIfCancelled()
        try checkStillWanted(prepared.record)
        let kept = store.autoUpdateRecord(pack)
        try store.writeAutoUpdate(pack, .refusing(prepared.record.version, after: kept, now: now))
        do {
            try store.swapThroughSpare(prepared.folder, record: prepared.record, pack: pack)
        } catch {
            store.keepAutoUpdate(pack, store.hasFolder(pack) ? kept : nil)
            throw error
        }
        try await Self.uninterrupted {
            await shell.reload()
            let typesNow = await types()
            return await Result.of { try await settleTrial(of: prepared.record, passed: typesNow || !typedBefore) }
        }.get()
    }

    private func settleTrial(of record: LanguagePackRecord, passed: Bool) async throws {
        let live = store.installed(pack)
        let removed = !store.hasFolder(pack)
        if removed || passed || (live != nil && live?.version != record.version) {
            store.keepAutoUpdate(pack, nil)
            store.discardSpare(pack)
            guard !removed else { throw LanguagePackError.removed(pack.id) }
            guard live == nil || live?.version == record.version else { throw LanguagePackError.noNewerVersion(pack.id) }
            return
        }
        if store.swapSpareBack(pack) {
            await shell.reload()
            store.discardSpare(pack)
        }
        throw LanguagePackError.doesNotType(pack.id)
    }

    private func checkStillWanted(_ record: LanguagePackRecord) throws {
        guard let installed = store.installed(pack) else { throw LanguagePackError.removed(pack.id) }
        guard SemVer.compare(record.version, installed.version) > 0 else { throw LanguagePackError.noNewerVersion(pack.id) }
    }

    private static func stopIfCancelled() throws {
        if Task.isCancelled { throw LanguagePackError.cancelled }
    }

    private static func uninterrupted<T: Sendable>(_ body: @escaping @Sendable () async -> T) async -> T {
        await Task { await body() }.value
    }
}

extension Result where Failure == any Error {
    fileprivate static func of(_ body: () async throws -> Success) async -> Self {
        do { return .success(try await body()) } catch { return .failure(error) }
    }
}

enum LanguagePackTurn {
    private static let waiting = Locked<[String: [CheckedContinuation<Void, Never>]]>(initialState: [:])

    static func take<T>(_ pack: LanguagePack, in store: LanguagePackStore, _ body: () async throws -> T) async rethrows -> T {
        let place = store.folder(pack).standardizedFileURL.path
        await enter(place)
        defer { leave(place) }
        return try await body()
    }

    private static func enter(_ place: String) async {
        await withCheckedContinuation { continuation in
            let isFree = waiting.withLock { waiting in
                guard waiting[place] != nil else {
                    waiting[place] = []
                    return true
                }
                waiting[place]?.append(continuation)
                return false
            }
            if isFree { continuation.resume() }
        }
    }

    private static func leave(_ place: String) {
        let next = waiting.withLock { waiting -> CheckedContinuation<Void, Never>? in
            guard var line = waiting[place], !line.isEmpty else {
                waiting[place] = nil
                return nil
            }
            let next = line.removeFirst()
            waiting[place] = line
            return next
        }
        next?.resume()
    }
}

extension LanguagePackStore {
    @discardableResult
    public func settle(_ pack: LanguagePack) -> Bool {
        guard waitsForTheWayBack(pack) else {
            discardSpare(pack)
            return false
        }
        guard swapSpareBack(pack) else { return false }
        discardSpare(pack)
        return true
    }

    func waitsForTheWayBack(_ pack: LanguagePack) -> Bool {
        guard Self.isThere(spare(pack)), let live = installed(pack) else { return false }
        return autoUpdateRecord(pack)?.refuses(live.version) == true
    }

    public func clearLeftovers(olderThan age: TimeInterval = 86_400) {
        let files = FileManager.default
        let prefixes = (LanguagePack.catalog + [.chineseSentences]).flatMap { [".\($0.id).tmp-", ".\($0.id).removing-"] }
        for name in (try? files.contentsOfDirectory(atPath: directory.path)) ?? [] where prefixes.contains(where: name.hasPrefix) {
            let item = directory.appendingPathComponent(name)
            guard let changed = (try? files.attributesOfItem(atPath: item.path))?[.modificationDate] as? Date,
                Date().timeIntervalSince(changed) > age
            else { continue }
            try? files.removeItem(at: item)
        }
    }

    func spare(_ pack: LanguagePack) -> URL {
        directory.appendingPathComponent(".\(pack.id).spare", isDirectory: true)
    }

    func hasFolder(_ pack: LanguagePack) -> Bool { Self.isThere(folder(pack)) }

    func swapThroughSpare(_ folder: URL, record: LanguagePackRecord, pack: LanguagePack) throws {
        discardSpare(pack)
        try Self.write(record, of: pack, into: folder)
        try FileManager.default.moveItem(at: folder, to: spare(pack))
        do {
            try swapWithInstalled(spare(pack), pack: pack)
        } catch {
            discardSpare(pack)
            throw error
        }
    }

    func swapSpareBack(_ pack: LanguagePack) -> Bool {
        do {
            try swapWithInstalled(spare(pack), pack: pack)
            deployAtNextStart(pack)
            return true
        } catch {
            let failed = "language pack \(pack.id): the pack before the update couldn't be put back"
            LanguagePackAutoUpdate.log.error("\(failed): \(type(of: error)), \(private: error.localizedDescription)")
            return false
        }
    }

    private func deployAtNextStart(_ pack: LanguagePack) {
        let afterTheLastDeployment = Date().addingTimeInterval(2)
        try? FileManager.default.setAttributes([.modificationDate: afterTheLastDeployment], ofItemAtPath: folder(pack).path)
    }

    func discardSpare(_ pack: LanguagePack) {
        let files = FileManager.default
        let away = directory.appendingPathComponent(".\(pack.id).tmp-\(UUID().uuidString)", isDirectory: true)
        guard Self.isThere(spare(pack)), (try? files.moveItem(at: spare(pack), to: away)) != nil else { return }
        try? files.removeItem(at: away)
    }

    private static func isThere(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }
}
