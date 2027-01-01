import Foundation

extension LanguagePackAutoUpdate {
    struct Attempt {
        let pack: LanguagePack
        let library: LanguagePackLibrary
        let shell: LanguagePackShell
        var config: Config
        var now: Date
        var hasWaited = false
        var prepared: PreparedLanguagePack?

        struct Offer {
            let entry: LanguagePackIndex.Entry
            let installed: LanguagePackRecord
        }

        enum Step {
            case stop(Outcome)
            case lookAgain
            case take(Offer)
        }

        private var store: LanguagePackStore { library.store }

        init(pack: LanguagePack, library: LanguagePackLibrary, shell: LanguagePackShell, config: Config, now: Date) {
            self.pack = pack
            self.library = library
            self.shell = shell
            self.config = config
            self.now = now
        }

        mutating func run() async -> Outcome {
            while true {
                var step = await look()
                if case let .take(offer) = step { step = await take(offer) }
                if case let .stop(outcome) = step { return outcome }
            }
        }

        private mutating func look() async -> Step {
            if hasWaited {
                guard let latest = await shell.config() else { return .stop(.off) }
                config = latest
            }
            do { try await LanguagePackSwitch(pack: pack, store: store, shell: shell).finishAnEarlierWayBack() } catch {
                return .stop(.failed)
            }
            guard config.checkForUpdates else { return .stop(.off) }
            guard let installed = store.installed(pack) else { return .stop(.notInstalled) }
            let kept = store.autoUpdateRecord(pack)
            if let kept, isRecent(kept.failed, now: now) { return .stop(.waiting) }
            let newest: LanguagePackIndex.Entry?
            do {
                newest = library.newest(pack, in: try await library.fetchIndex())
            } catch {
                return .stop(indexUnread(error))
            }
            if let newest, kept?.refuses(newest.version) == true { return .stop(.upToDate) }
            guard let entry = newest, SemVer.compare(entry.version, installed.version) > 0 else {
                if kept != nil { store.keepAutoUpdate(pack, nil) }
                return .stop(.upToDate)
            }
            if shell.atNextStart, let prepared = store.preparedForNextStart(pack), prepared.version == entry.version {
                return .stop(.prepared(prepared))
            }
            return hasRoom(for: entry) ? .take(Offer(entry: entry, installed: installed)) : .stop(.waiting)
        }

        private mutating func hasRoom(for entry: LanguagePackIndex.Entry) -> Bool {
            if prepared?.isStill(entry) == true { return true }
            prepared?.discard()
            prepared = nil
            return shell.hasRoom(toDownload: entry, in: store.directory)
        }

        private func indexUnread(_ error: Error) -> Outcome {
            guard !Task.isCancelled else { return .failed }
            guard store.installed(pack) != nil else { return .notInstalled }
            if !hasWaited {
                var record = store.autoUpdateRecord(pack) ?? Record(failures: 0, failed: now)
                record.failed = now
                store.keepAutoUpdate(pack, record)
            }
            log.error(
                "language pack \(pack.id): automatic update: the index couldn't be read: \(type(of: error)), \(private: describe(error))")
            return .failed
        }

        private mutating func take(_ offer: Offer) async -> Step {
            do {
                if try await waitedForQuiet() { return .lookAgain }
                let ready: PreparedLanguagePack
                if let prepared { ready = prepared } else { ready = try await library.prepare(offer.entry, pack: pack) }
                prepared = ready
                if try await waitedForQuiet() { return .lookAgain }
                return .stop(try await putInPlace(ready, offer))
            } catch {
                return .stop(failed(error, offer))
            }
        }

        private mutating func waitedForQuiet() async throws -> Bool {
            let start = Date()
            do {
                guard try await shell.untilQuiet() else { return false }
            } catch {
                throw LanguagePackError.cancelled
            }
            hasWaited = true
            now += max(0, Date().timeIntervalSince(start))
            return true
        }

        private func putInPlace(_ ready: PreparedLanguagePack, _ offer: Offer) async throws -> Outcome {
            let (pack, store, shell, now) = (pack, store, shell, now)
            return try await LanguagePackTurn.take(pack, in: store) {
                if store.autoUpdateRecord(pack)?.refuses(offer.entry.version) == true { return .upToDate }
                guard shell.hasRoom(toSwitchTo: ready, in: store.directory) else { return .waiting }
                if shell.atNextStart {
                    try store.keepForNextStart(ready, pack: pack)
                    return .prepared(ready.record)
                }
                let record = try await LanguagePackSwitch(pack: pack, store: store, shell: shell)
                    .putInPlace(ready, asUpgrade: true, now: now)
                store.keepAutoUpdate(pack, nil)
                log.notice("language pack \(pack.id) \(record.version) installed by the automatic update (was \(offer.installed.version))")
                return .installed(record)
            }
        }

        private func failed(_ error: Error, _ offer: Offer) -> Outcome {
            let (entry, installed) = (offer.entry, offer.installed)
            let known = error as? LanguagePackError
            if known == .doesNotType(pack.id) {
                log.error(
                    "language pack \(pack.id): \(entry.version) didn't type on trial, \(installed.version) kept; it isn't tried again")
                return .failed
            }
            if Task.isCancelled || known == .cancelled { return .failed }
            if known == .noNewerVersion(pack.id) { return .upToDate }
            if known == .removed(pack.id) || store.installed(pack) == nil {
                log.notice("language pack \(pack.id): automatic update to \(entry.version) stopped: the pack was removed")
                return .notInstalled
            }
            let kept = store.autoUpdateRecord(pack)
            let failures = kept?.target == entry.version ? (kept?.failures ?? 0) + 1 : 1
            let refused = kept?.refuses(entry.version) == true ? true : nil
            store.keepAutoUpdate(
                pack,
                Record(
                    target: entry.version, failures: failures, failed: now, refused: refused,
                    refusedBefore: kept?.refusals(besides: entry.version)))
            let failed = "language pack \(pack.id): automatic update to \(entry.version) failed (\(failures) in a row)"
            log.error("\(failed), \(installed.version) kept: \(type(of: error)), \(private: describe(error))")
            return .failed
        }
    }
}
