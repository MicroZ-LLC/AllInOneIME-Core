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
    /// the merge goes up; one stamped but not here is waited for.
    func syncQuestions(remote: Bool, entry: ICloudSync.Entry?, state: inout ICloudSync.State, now: Date,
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
        var merged = QuestionHistory(entries: entries.sorted { $0.date > $1.date })
        var changed = false
        if merged != history {
            do {
                guard let written = try writeMerge(merged, readAs: history, state: &state) else { return .waiting }
                merged = written
                changed = true
            } catch {
                return .failed(error)
            }
        }
        state.questionsSeen = Dictionary(merged.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
        state.questionsCleared = allCleared
        let data = Self.encodedQuestions(merged, cleared: allCleared)
        let unchanged = icloud.map { $0.data == data } ?? (merged.entries.isEmpty && allCleared == nil && entry == nil)
        return .done(changed: changed, upload: unchanged ? nil : data)
    }

    /// The merge written over the questions file (`QuestionHistory.write(merge:readAs:at:unless:)`): over what the file has
    /// now, not what it had, so a question recorded meanwhile stays (`keeping`). Not written at all (nil) when questions
    /// went from it meanwhile (a Clear), or "Remember recent questions" was turned off (its mark is there again, after the
    /// run took it away): what the run read must not come back. The next run merges again from what is there then.
    private func writeMerge(_ merged: QuestionHistory, readAs history: QuestionHistory, state: inout ICloudSync.State) throws
        -> QuestionHistory? {
        let forgotten = forgottenURL
        let written = try QuestionHistory.write(merge: merged, readAs: history, at: questionsURL,
                                                unless: { FileManager.default.fileExists(atPath: forgotten.path) })
        // A Clear recorded meanwhile went into the record on disk, which this run writes over later: kept.
        if written == nil, let recorded = ICloudSync.State.load(from: stateURL).questionsCleared {
            state.questionsCleared = max(state.questionsCleared ?? recorded, recorded)
        }
        return written
    }
}
