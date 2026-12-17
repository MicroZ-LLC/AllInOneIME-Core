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

    /// The recent questions merged with iCloud's `questions.json` (`{ "entries": […], "cleared": ISO 8601 }`): the
    /// questions of both, newest first, a question once (its newest wording), at most `QuestionHistory.limit`, less every
    /// one asked before the newest Clear.
    ///
    /// A Clear is recorded when the user clears them (`recordQuestionsClear`); one made while the input method wasn't
    /// running is told from this Mac's record (`State.questionsSeen`): questions it had when it last synced that are gone
    /// now, not pushed out by newer ones, dated by the newest of them. Questions deleted because "Remember recent
    /// questions" was turned off are no Clear (`forgetQuestionsSeen`), nor those of a file set aside unreadable when a
    /// question was saved (`QuestionHistory.write`, which marks it). A file here that can't be read is set aside and
    /// nothing is merged this time (it is never taken as no questions); one in iCloud that can't be read is set aside as
    /// `settings.json` is. iCloud's file, readable, is merged whatever its entry says (two Macs' files may have met), and
    /// the merge goes up; one stamped but not here is waited for. Nothing is committed once the questions were deleted
    /// here since the run began (`deletions`, `commitQuestions`).
    func syncQuestions(remote: Bool, entry: ICloudSync.Entry?, deletions: String?, state: inout ICloudSync.State, now: Date,
                       report: inout Report) -> QuestionsResult {
        var history = QuestionHistory()
        if FileManager.default.fileExists(atPath: questionsURL.path) {
            guard let data = try? Data(contentsOf: questionsURL), let read = Self.decodedQuestions(data) else {
                let folder = ICloudSyncFolder(url: questionsURL.deletingLastPathComponent())
                report.questionsSetAside = try? folder.setAside(questionsURL.lastPathComponent, now: now)
                state.questionsSeen = [:]
                return .skipped
            }
            history = read.history
        }
        // Deleted without a Clear, or set aside unreadable when a question was saved (`QuestionHistory.write`): the marks
        // are read after the file, so a deletion this run saw is always marked.
        for url in [forgottenURL, QuestionHistory.setAsideMark(of: questionsURL)] {
            if let mark = try? Data(contentsOf: url) {
                state.questionsSeen = [:]
                if (try? Data(contentsOf: url)) == mark { try? FileManager.default.removeItem(at: url) }
            }
        }
        let mine = Dictionary(history.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
        var cleared = state.questionsCleared
        let gone = state.questionsSeen.filter { mine[$0.key] == nil }
        let pushedOut = history.entries.count >= QuestionHistory.limit
            && gone.values.allSatisfy { date in history.entries.allSatisfy { $0.date > date } }
        if let newest = gone.values.max(), !pushedOut { cleared = max(cleared ?? newest, newest) }
        state.questionsCleared = cleared
        guard remote else { return .waiting }
        var icloud: (history: QuestionHistory, cleared: Date?, data: Data)?
        do {
            switch try folder.read(ICloudSync.questionsFile) {
            case let .data(data):
                if let read = Self.decodedQuestions(data) {
                    icloud = (read.history, read.cleared, data)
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
        let allCleared = [cleared, icloud?.cleared].compactMap { $0 }.max()
        let entries = (history.entries + (icloud?.history.entries ?? [])).filter { entry in allCleared.map { entry.date > $0 } ?? true }
        let merged = QuestionHistory(entries: entries.sorted { $0.date > $1.date })
        return commitQuestions(merged, readAs: history, cleared: allCleared, icloud: icloud?.data, entry: entry,
                               deletions: deletions, state: &state)
    }

    /// The merge committed: written over this Mac's file when it changes it (over what the file has now, so a question
    /// recorded meanwhile stays: `QuestionHistory.write(merge:readAs:at:since:)`), then put up as `questions.json` when
    /// iCloud's isn't the same. Each just after checking, under `QuestionHistory.fileLock`, that the questions weren't
    /// deleted here (Clear, "Remember recent questions" turned off) since the run began (`deletions`): told by the
    /// deletion itself, never guessed from which questions are there or from their times. Deleted: nothing more is
    /// committed anywhere, and the run waits; the next starts from what is there then.
    private func commitQuestions(_ merge: QuestionHistory, readAs history: QuestionHistory, cleared: Date?, icloud: Data?,
                                 entry: ICloudSync.Entry?, deletions: String?, state: inout ICloudSync.State) -> QuestionsResult {
        var merged = merge, changed = false
        do {
            if merged != history {
                beforeQuestionsCommit(.local)
                guard let written = try QuestionHistory.write(merge: merged, readAs: history, at: questionsURL, since: deletions) else {
                    return deletedMeanwhile(&state)
                }
                (merged, changed) = (written, true)
            }
            let data = Self.encodedQuestions(merged, cleared: cleared)
            let unchanged = icloud.map { $0 == data } ?? (merged.entries.isEmpty && cleared == nil && entry == nil)
            if !unchanged {
                beforeQuestionsCommit(.upload)
                let url = questionsURL, folder = folder
                let uploaded = try QuestionHistory.fileLock.withLock {
                    guard QuestionHistory.deletions(of: url) == deletions else { return false }
                    try folder.write(ICloudSync.questionsFile, data, private: true)
                    return true
                }
                guard uploaded else { return deletedMeanwhile(&state) }
            }
            state.questionsSeen = Dictionary(merged.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
            state.questionsCleared = cleared
            return .done(changed: changed, upload: unchanged ? nil : data)
        } catch {
            return .failed(error)
        }
    }

    /// The questions deleted here while the run went on: none committed. The record keeps no questions as seen, so the
    /// next run infers no Clear from them (one made is recorded as one: `recordQuestionsClear`, kept here if it already
    /// was, as this run writes the record over).
    private func deletedMeanwhile(_ state: inout ICloudSync.State) -> QuestionsResult {
        state.questionsSeen = [:]
        if let recorded = ICloudSync.State.load(from: stateURL).questionsCleared {
            state.questionsCleared = max(state.questionsCleared ?? recorded, recorded)
        }
        return .waiting
    }
}
