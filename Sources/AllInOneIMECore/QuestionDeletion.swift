import Foundation

/// The record of the last deletion of the recent questions here (`QuestionHistory.write` of none: Clear, or the questions
/// deleted as "Remember recent questions" was turned off), kept in a file beside them (`QuestionHistory.deletionsURL`,
/// "recent-questions-deleted": JSON, the user's only). Written under `QuestionHistory.fileLock` with the removal, so it
/// holds across a quit and on a Mac that never synced, with no callback from the shell.
///
/// Two uses. Its bytes are what a sync run compares before each commit of questions (`Snapshot`): any deletion since the
/// run's first look stops the run's commits. And while it is `pending`, it is a Clear every Mac must apply: the next run
/// that syncs the questions drops what was asked up to `date` and each question it removed (`removed`, by identity: what
/// was in the file, whatever its date says, a question dated by another Mac's fast clock too), puts that in iCloud, then
/// marks it
/// done. A run that doesn't sync the questions marks it done unapplied: a Clear made then is this Mac's alone, and the
/// questions deleted as "Remember" was turned off are no Clear.
struct QuestionDeletion: Codable, Equatable, Sendable {
    var id = UUID().uuidString
    /// What was asked up to it goes: the newest question deleted that this Mac's clock doesn't put in the future (as a
    /// Clear between runs is dated from the questions seen go), or the start of a sync run it interrupted (that run's
    /// clock: `date(_:notBefore:at:)`). Never later than the Clear, so a question asked after it is never taken; nil: none.
    var date: Date?
    /// Each question deleted, by its hash (`ICloudSyncEngine.questionHash`), with the date it was asked.
    var removed: [String: Date] = [:]
    /// Not yet in iCloud: applied by the next run that syncs the questions.
    var pending = true

    /// What a run sees of the record: the record's bytes (or that there is none), or `unknown` when they can't be read
    /// or a deletion in this process couldn't be recorded. Unknown is never equal to anything: a run that sees it
    /// commits no questions.
    enum Snapshot: Equatable, Sendable {
        case none, record(Data), unknown

        static func == (lhs: Snapshot, rhs: Snapshot) -> Bool {
            switch (lhs, rhs) {
            case (.none, .none): return true
            case let (.record(a), .record(b)): return a == b
            default: return false
            }
        }

        /// The record it holds, if it decodes (one of an earlier build, a bare id, holds no Clear).
        var deletion: QuestionDeletion? {
            guard case let .record(data) = self else { return nil }
            return try? QuestionDeletion.decoder.decode(QuestionDeletion.self, from: data)
        }
    }

    /// The questions files whose last deletion couldn't be recorded in this process (a full disk): fail closed, every
    /// run in this process sees `unknown` for them until a later deletion is recorded. Nothing carries this over a
    /// relaunch (the disk wouldn't take it either): the next launch's run sees the record as it was, and tells the
    /// deletion only from the questions it had seen go (`State.questionsSeen`), as for a Clear made between runs.
    static let unrecorded = Locked<Set<String>>(initialState: [])

    /// The record of the questions file at `url` as it is now. Call under `QuestionHistory.fileLock`.
    static func snapshot(of url: URL) -> Snapshot {
        if unrecorded.withLock({ $0.contains(url.path) }) { return .unknown }
        switch StoreFile.read(QuestionHistory.deletionsURL(of: url)) {
        case .missing: return .none
        case let .value(data): return .record(data)
        case .unreadable, .undecodable: return .unknown
        }
    }

    /// The questions in `deleted` (the file at `url` as it was) deleted now: recorded, with a Clear still pending folded
    /// in. Call under `QuestionHistory.fileLock`, before the file goes. Not recorded (a full disk): `unrecorded`, logged.
    static func record(_ deleted: QuestionHistory, at url: URL) {
        let now = Platform.current.clock.now
        var record = QuestionDeletion(date: deleted.entries.map(\.date).filter { $0 <= now }.max())
        if let earlier = snapshot(of: url).deletion, earlier.pending {
            record.removed = earlier.removed
            record.date = [record.date, earlier.date].compactMap { $0 }.max()
        }
        for entry in deleted.entries {
            let hash = ICloudSyncEngine.questionHash(entry.question)
            record.removed[hash] = max(record.removed[hash] ?? entry.date, entry.date)
        }
        do {
            try Platform.current.files.writePrivate(try encoder.encode(record), to: QuestionHistory.deletionsURL(of: url))
            unrecorded.withLock { _ = $0.remove(url.path) }
        } catch {
            unrecorded.withLock { _ = $0.insert(url.path) }
            StoreFile.log.error("recent questions: deletion not recorded; no questions synced until one is")
        }
    }

    /// The pending Clear in `snapshot` marked done (applied, or this Mac's alone), if the record is still that one;
    /// `snapshot` becomes the record as written. Call under `QuestionHistory.fileLock`.
    static func settle(_ snapshot: inout Snapshot, at url: URL) {
        guard var record = snapshot.deletion, record.pending, Self.snapshot(of: url) == snapshot else { return }
        record.pending = false
        // Not written (a full disk): it stays pending, and a later run applies it again, which changes nothing.
        guard let data = try? encoder.encode(record),
              (try? Platform.current.files.writePrivate(data, to: QuestionHistory.deletionsURL(of: url))) != nil else { return }
        snapshot = .record(data)
    }

    /// The pending Clear in `snapshot` dated no earlier than `date` (the start of the sync run it interrupted, by the
    /// run's clock), if the record is still that one. Call under `QuestionHistory.fileLock`.
    static func date(_ snapshot: inout Snapshot, notBefore date: Date, at url: URL) {
        guard var record = snapshot.deletion, record.pending, record.date.map({ $0 < date }) ?? true,
              Self.snapshot(of: url) == snapshot else { return }
        record.date = date
        guard let data = try? encoder.encode(record),
              (try? Platform.current.files.writePrivate(data, to: QuestionHistory.deletionsURL(of: url))) != nil else { return }
        snapshot = .record(data)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
