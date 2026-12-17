import Foundation

/// The recent questions in a run (`ICloudSyncEngine.run`), merged with iCloud's.
extension ICloudSyncEngine {
    /// How the recent questions went.
    enum QuestionsResult {
        /// Merged: whether this Mac's list changed, and `questions.json` to put up (nil: iCloud's is the same).
        case done(changed: Bool, upload: Data?)
        case waiting
        /// This Mac's file couldn't be read: set aside, nothing merged this time.
        case skipped
        case failed(Error)
    }

    /// A commit of the recent questions in a run (`beforeQuestionsCommit`): the merge written into this Mac's file, or
    /// `questions.json` put up in iCloud.
    public enum QuestionsCommit: Sendable { case local, upload }

    /// The recent questions merged with iCloud's `questions.json` (`{ "entries": […], "cleared": ISO 8601, "removed":
    /// {hash: ISO 8601} }`): the questions of both, newest first, a question once (its newest wording), at most
    /// `QuestionHistory.limit`, less every one asked before the newest Clear and every one a Clear removed by identity
    /// (`removed`: a question dated after the Clear by another Mac's clock, which a time alone would let back).
    ///
    /// A Clear made here is recorded with the deletion (`QuestionDeletion`, pending until a run puts it in iCloud; the
    /// shell's `recordQuestionsClear` adds its time); one made while the input method wasn't running is told from this
    /// Mac's record (`State.questionsSeen`): questions it had when it last synced that are gone now, not pushed out by
    /// newer ones, dated by the newest of them. Questions deleted because "Remember recent questions" was turned off are
    /// no Clear (`forgetQuestionsSeen`), nor those of a file set aside unreadable when a question was saved
    /// (`QuestionHistory.write`, which marks it). A file here that can't be read is set aside and nothing is merged this
    /// time (it is never taken as no questions); one in iCloud that can't be read is set aside as `settings.json` is.
    /// iCloud's file, readable, is merged whatever its entry says (two Macs' files may have met), and the merge goes up;
    /// one stamped but not here is waited for. Nothing is committed once the questions were deleted here since the run's
    /// first look (`deletions`, taken with its first look at the config: `firstLook`; `commitQuestions`).
    func syncQuestions(remote: Bool, entry: ICloudSync.Entry?, deletions: inout QuestionDeletion.Snapshot,
                       state: inout ICloudSync.State, now: Date, report: inout Report) -> QuestionsResult {
        // The file read with the record, under the lock: a deletion is seen whole or not at all.
        let url = questionsURL
        let look = QuestionHistory.fileLock.withLock { (QuestionDeletion.snapshot(of: url), StoreFile.read(url)) }
        // Not read (`unknown`): the run goes on, and commits nothing (no check passes).
        guard look.0 == deletions || !deletions.isKnown else { return deletedMeanwhile(&state, look.0, now) }
        var history = QuestionHistory()
        switch look.1 {
        case .missing: break
        default:
            guard let data = look.1.value, let read = Self.decodedQuestions(data) else {
                let folder = ICloudSyncFolder(url: url.deletingLastPathComponent())
                report.questionsSetAside = try? folder.setAside(url.lastPathComponent, now: now)
                state.questionsSeen = [:]
                return .skipped
            }
            history = read.history
        }
        var merge = QuestionsMerge(history: history, entry: entry, cleared: state.questionsCleared)
        readMarks(&state, &deletions)
        let mine = Dictionary(history.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
        let gone = state.questionsSeen.filter { mine[$0.key] == nil }
        let pushedOut = history.entries.count >= QuestionHistory.limit
            && gone.values.allSatisfy { date in history.entries.allSatisfy { $0.date > date } }
        merge.clear(at: gone.values.max().flatMap { pushedOut ? nil : $0 })
        // A Clear made here and not yet in iCloud, from its record: after a quit too.
        if let pending = deletions.deletion, pending.pending { merge.clear(at: pending.date, removing: pending.removed) }
        state.questionsCleared = merge.cleared
        guard remote else { return .waiting }
        do {
            switch try folder.read(ICloudSync.questionsFile) {
            case let .data(data):
                if let read = Self.decodedQuestions(data) {
                    merge.icloud = data
                    merge.clear(at: read.cleared, removing: read.removed)
                    merge.theirs = read.history
                } else {
                    report.setAside = try folder.setAside(ICloudSync.questionsFile, now: now)
                }
            case .placeholder: return .waiting
            case .missing:
                // Stamped, not here (maybe not listed here yet): waited for.
                if entry != nil { return .waiting }
            }
        } catch {
            return .failed(error)
        }
        return commitQuestions(merge, deletions: &deletions, state: &state, now: now)
    }

    /// The marks read after the file (so a deletion this run saw is always marked): questions deleted without a Clear
    /// (`forgetQuestionsSeen`: a pending record of that deletion is no Clear, marked done unapplied), or set aside
    /// unreadable when a question was saved (`QuestionHistory.write`).
    private func readMarks(_ state: inout ICloudSync.State, _ deletions: inout QuestionDeletion.Snapshot) {
        for url in [forgottenURL, QuestionHistory.setAsideMark(of: questionsURL)] {
            guard let mark = try? Data(contentsOf: url) else { continue }
            state.questionsSeen = [:]
            if url == forgottenURL {
                let questions = questionsURL
                QuestionHistory.fileLock.withLock { QuestionDeletion.settle(&deletions, at: questions) }
            }
            if (try? Data(contentsOf: url)) == mark { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// The merge committed: written over this Mac's file when it changes it (over what the file has now, so a question
    /// recorded meanwhile stays: `QuestionHistory.write(merge:readAs:at:since:)`), then put up as `questions.json` when
    /// iCloud's isn't the same. Each just after checking, under `QuestionHistory.fileLock`, that the questions weren't
    /// deleted here (Clear, "Remember recent questions" turned off) since the run's first look (`deletions`): told by the
    /// deletion's record, never guessed from which questions are there or from their times. Deleted: nothing more is
    /// committed anywhere, and the run waits; the next starts from what is there then. Done: a pending Clear, now in
    /// iCloud, is marked done.
    private func commitQuestions(_ merge: QuestionsMerge, deletions: inout QuestionDeletion.Snapshot,
                                 state: inout ICloudSync.State, now: Date) -> QuestionsResult {
        var merged = merge.merged, changed = false
        let url = questionsURL, folder = folder
        do {
            if merged != merge.history {
                beforeQuestionsCommit(.local)
                guard let written = try QuestionHistory.write(merge: merged, readAs: merge.history, at: url, since: deletions) else {
                    return deletedMeanwhile(&state, nil, now)
                }
                (merged, changed) = (written, true)
            }
            let data = Self.encodedQuestions(merged, cleared: merge.cleared, removed: merge.removedAfterCleared)
            let unchanged = merge.icloud.map { $0 == data } ?? (merged.entries.isEmpty && merge.cleared == nil && merge.entry == nil)
            if !unchanged {
                beforeQuestionsCommit(.upload)
                let uploaded = try QuestionHistory.fileLock.withLock { [deletions, merged] in
                    guard QuestionHistory.unchanged(at: url, since: deletions, holding: merged) else { return false }
                    try folder.write(ICloudSync.questionsFile, data, private: true)
                    return true
                }
                guard uploaded else { return deletedMeanwhile(&state, nil, now) }
            }
            QuestionHistory.fileLock.withLock { QuestionDeletion.settle(&deletions, at: url) }
            state.questionsSeen = Dictionary(merged.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
            state.questionsCleared = merge.cleared
            return .done(changed: changed, upload: unchanged ? nil : data)
        } catch {
            return .failed(error)
        }
    }

    /// The questions deleted here since the run's first look: none committed, and the run waits. A deletion recorded
    /// (`QuestionDeletion`) carries its Clear to the next run, dated no earlier than this run began (`now`: it was made
    /// during the run, by this run's clock too), so the record keeps no questions as seen (none is guessed cleared from
    /// them). One that couldn't be recorded (unknown: a full disk) leaves them as they were: after a relaunch, the
    /// questions seen and gone are all that tells it.
    private func deletedMeanwhile(_ state: inout ICloudSync.State, _ seen: QuestionDeletion.Snapshot?, _ now: Date) -> QuestionsResult {
        let url = questionsURL
        let current = QuestionHistory.fileLock.withLock {
            var current = seen ?? QuestionDeletion.snapshot(of: url)
            QuestionDeletion.date(&current, notBefore: now, at: url)
            return current
        }
        if current.isKnown { state.questionsSeen = [:] }
        if let recorded = ICloudSync.State.load(from: stateURL).questionsCleared {
            state.questionsCleared = max(state.questionsCleared ?? recorded, recorded)
        }
        return .waiting
    }

    /// The record of the questions' last deletion as a run first sees it, with its first look at the config: a pending
    /// Clear marked done unapplied first when this run doesn't sync the questions (`syncs` false: a Clear made then is
    /// this Mac's alone). Taken under `QuestionHistory.fileLock`, so never between a deletion's record and its removal.
    func firstLook(for config: Config) -> QuestionDeletion.Snapshot {
        firstLook(syncing: config.iCloudSync.enabled && config.iCloudSync.categories.contains(.recentQuestions) && config.rememberQuestions)
    }

    func firstLook(syncing syncs: Bool) -> QuestionDeletion.Snapshot {
        let url = questionsURL
        return QuestionHistory.fileLock.withLock {
            var snapshot = QuestionDeletion.snapshot(of: url)
            if !syncs { QuestionDeletion.settle(&snapshot, at: url) }
            return snapshot
        }
    }
}

extension ICloudSyncEngine {
    /// The questions as `questions.json` holds them (the same on every Mac for the same questions), with the newest Clear
    /// and the questions a Clear removed that are dated after it (`QuestionsMerge.removed`; an older version ignores them).
    static func encodedQuestions(_ history: QuestionHistory, cleared: Date?, removed: [String: Date] = [:]) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(history),
              case var .object(fields)? = (try? JSONSerialization.jsonObject(with: data)).flatMap(AIConfig.JSONValue.init) else { return Data() }
        if let cleared { fields["cleared"] = .string(ICloudSync.dateText(cleared)) }
        if !removed.isEmpty { fields["removed"] = .object(removed.mapValues { .string(ICloudSync.dateText($0)) }) }
        let out = JSONEncoder()
        out.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? out.encode(AIConfig.JSONValue.object(fields))) ?? Data()
    }

    static func decodedQuestions(_ data: Data) -> (history: QuestionHistory, cleared: Date?, removed: [String: Date])? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let history = try? decoder.decode(QuestionHistory.self, from: data) else { return nil }
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let cleared = (object?["cleared"] as? String).flatMap(ICloudSync.date)
        let removed = ((object?["removed"] as? [String: Any]) ?? [:]).compactMapValues { ($0 as? String).flatMap(ICloudSync.date) }
        return (QuestionHistory(entries: history.entries), cleared, removed)
    }
}

/// The recent questions of a run being merged (`ICloudSyncEngine.syncQuestions`): this Mac's as read, iCloud's, and the
/// Clears to apply.
struct QuestionsMerge {
    var history: QuestionHistory
    var entry: ICloudSync.Entry?
    var theirs = QuestionHistory()
    /// iCloud's `questions.json` as read (nil: none, or not readable).
    var icloud: Data?
    /// The newest Clear: every question asked up to it goes.
    var cleared: Date?
    /// The questions a Clear removed, by hash, with the newest date removed: those go whatever their dates.
    var removed: [String: Date] = [:]

    mutating func clear(at date: Date?, removing questions: [String: Date] = [:]) {
        if let date { cleared = max(cleared ?? date, date) }
        removed.merge(questions, uniquingKeysWith: max)
    }

    /// Both lists, less what the Clears took.
    var merged: QuestionHistory {
        let entries = (history.entries + theirs.entries).filter { entry in
            if let cleared, entry.date <= cleared { return false }
            return removed[ICloudSyncEngine.questionHash(entry.question)].map { entry.date > $0 } ?? true
        }
        return QuestionHistory(entries: entries.sorted { $0.date > $1.date })
    }

    /// `removed`, less those `cleared` covers (dated up to it): what iCloud's file must carry on.
    var removedAfterCleared: [String: Date] {
        removed.filter { _, date in cleared.map { date > $0 } ?? true }
    }
}

extension QuestionDeletion.Snapshot {
    /// Whether it was read: not `unknown`.
    var isKnown: Bool {
        if case .unknown = self { return false }
        return true
    }
}
