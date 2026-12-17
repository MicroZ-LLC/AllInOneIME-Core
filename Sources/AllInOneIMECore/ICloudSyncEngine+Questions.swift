import Foundation

/// The recent questions in a run (`ICloudSyncEngine.run`), merged with iCloud's.
extension ICloudSyncEngine {
    /// How the recent questions went.
    enum QuestionsResult {
        /// Merged: whether this Mac's list changed, and `questions.json` put up (nil: iCloud's is the same).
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
    /// the merge goes up; one stamped but not here is waited for.
    ///
    /// Each commit (`commitQuestions`) is made only if this Mac's file is still byte for byte what the run read (or last
    /// wrote itself) and "Remember recent questions" is still on: otherwise the run commits nothing more and waits.
    func syncQuestions(remote: Bool, entry: ICloudSync.Entry?, state: inout ICloudSync.State, now: Date,
                       report: inout Report) -> QuestionsResult {
        let url = questionsURL
        let found = QuestionHistory.fileLock.withLock { StoreFile.read(url) }
        var history = QuestionHistory()
        switch found {
        case .missing: break
        default:
            guard let data = found.value, let read = Self.decodedQuestions(data) else {
                let folder = ICloudSyncFolder(url: url.deletingLastPathComponent())
                report.questionsSetAside = try? folder.setAside(url.lastPathComponent, now: now)
                state.questionsSeen = [:]
                return .skipped
            }
            history = read.history
        }
        // Deleted without a Clear, or set aside unreadable when a question was saved (`QuestionHistory.write`): the marks
        // are read after the file, so a deletion this run saw is always marked.
        for mark in marks {
            if let data = try? Data(contentsOf: mark) {
                state.questionsSeen = [:]
                if (try? Data(contentsOf: mark)) == data { try? FileManager.default.removeItem(at: mark) }
            }
        }
        // What a commit refused leaves (`refused`).
        let before = (seen: state.questionsSeen, cleared: state.questionsCleared)
        let mine = Dictionary(history.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
        var cleared = state.questionsCleared
        let gone = state.questionsSeen.filter { mine[$0.key] == nil }
        if let newest = gone.values.max(), !Self.pushedOut(gone.values, by: history) { cleared = max(cleared ?? newest, newest) }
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
        let data = Self.encodedQuestions(merged, cleared: allCleared)
        let unchanged = icloud.map { $0.data == data } ?? (merged.entries.isEmpty && allCleared == nil && entry == nil)
        let result = commitMerge(merged, read: (found.value, history), upload: unchanged ? nil : data, state: &state, before: before)
        if case .done = result { state.questionsCleared = allCleared }
        return result
    }

    /// The merge committed: written here when it changes this Mac's file (as `read`), then put up (`upload`), each
    /// through `commitQuestions`, against what this Mac's file holds as far as the run knows: what it read, then what it
    /// wrote. Done: the questions merged are seen.
    private func commitMerge(_ merged: QuestionHistory, read: (data: Data?, history: QuestionHistory), upload data: Data?,
                             state: inout ICloudSync.State, before: (seen: [String: Date], cleared: Date?)) -> QuestionsResult {
        let url = questionsURL, folder = folder
        var (expected, had) = read
        do {
            if merged != read.history {
                switch try commitQuestions(.local, over: expected, { _ = try merged.writeHeld(to: url) }) {
                case let .refused(now, remember): return refused(&state, before, had: had, now: now, remember: remember)
                case let .done(written): (expected, had) = (written, merged)
                }
            }
            if let data {
                switch try commitQuestions(.upload, over: expected, { try folder.write(ICloudSync.questionsFile, data, private: true) }) {
                case let .refused(now, remember): return refused(&state, before, had: had, now: now, remember: remember)
                case .done: break
                }
            }
        } catch {
            return .failed(error)
        }
        state.questionsSeen = Dictionary(merged.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
        return .done(changed: merged != read.history, upload: data)
    }

    /// How a commit went: done (this Mac's file as it is after it), or refused (the file as found, and whether
    /// "Remember recent questions" is on).
    enum QuestionsCommitted {
        case done(Data?)
        case refused(StoreFile.Found<Data>, remember: Bool?)
    }

    /// `write` done under `QuestionHistory.fileLock`, held through it, only when this Mac's questions file is still byte
    /// for byte `expected` (nil: no file) and "Remember recent questions" is on in the config file now (not as the run
    /// read it at the start). The rule asks nothing about what changed: a Clear, "Remember" turned off and a question
    /// simply asked during the run all change the file, and no attempt is made to tell them apart, which is what let
    /// earlier designs bring deleted questions back. A question asked during a run makes it wait; runs are short, and
    /// the next one syncs it.
    private func commitQuestions(_ commit: QuestionsCommit, over expected: Data?,
                                 _ write: () throws -> Void) throws -> QuestionsCommitted {
        beforeQuestionsCommit(commit)
        let url = questionsURL, configURL = configURL
        return try QuestionHistory.fileLock.withLock {
            let found = StoreFile.read(url)
            let remember = (try? Config.load(from: configURL))?.rememberQuestions
            let same: Bool
            switch found {
            case .missing: same = expected == nil
            case let .value(data): same = expected == data
            case .unreadable, .undecodable: same = false
            }
            guard same, remember == true else { return .refused(found, remember: remember) }
            try write()
            return .done(StoreFile.read(url).value)
        }
    }

    /// A commit refused: the run commits nothing more, and waits. The record of the questions seen is left as the run
    /// found it (`before`), so the next run tells what happened as for a change made between two runs; with one
    /// exception, the base's own rule applied at once: questions this run had in the file (`had`) or had seen that are gone
    /// from it now (`now`), not pushed out, are a Clear dated by the newest of them, and are seen no more (a Clear made
    /// during a run survives a quit before the app records it). Never with "Remember recent questions" off, a mark of a
    /// deletion without a Clear (`marks`), or no record yet (the app's own Clear and the marks are made only where there
    /// is one): those are no Clear, and nothing is seen.
    private func refused(_ state: inout ICloudSync.State, _ before: (seen: [String: Date], cleared: Date?), had: QuestionHistory,
                         now: StoreFile.Found<Data>, remember: Bool?) -> QuestionsResult {
        (state.questionsSeen, state.questionsCleared) = before
        guard remember != nil else { return .waiting }  // the config couldn't be read: nothing told
        guard remember == true, FileManager.default.fileExists(atPath: stateURL.path),
              !marks.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            state.questionsSeen = [:]
            return .waiting
        }
        var left = QuestionHistory()
        switch now {
        case .missing: break
        case let .value(data): left = Self.decodedQuestions(data)?.history ?? QuestionHistory()
        case .unreadable, .undecodable: return .waiting
        }
        let there = Set(left.entries.map { Self.questionHash($0.question) })
        var gone = state.questionsSeen.filter { !there.contains($0.key) }
        for entry in had.entries where !there.contains(Self.questionHash(entry.question)) {
            gone[Self.questionHash(entry.question)] = max(gone[Self.questionHash(entry.question)] ?? entry.date, entry.date)
        }
        guard let newest = gone.values.max(), !Self.pushedOut(gone.values, by: left) else { return .waiting }
        state.questionsCleared = max(state.questionsCleared ?? newest, newest)
        state.questionsSeen = state.questionsSeen.filter { there.contains($0.key) }
        return .waiting
    }

    /// The marks of questions deleted without a Clear: `forgetQuestionsSeen`'s, and `QuestionHistory.write`'s when it
    /// set an unreadable file aside.
    var marks: [URL] { [forgottenURL, QuestionHistory.setAsideMark(of: questionsURL)] }

    /// Whether questions dated `gone` left `history` only because newer ones pushed them out (it is full, and all of them
    /// are older than every question in it).
    static func pushedOut(_ gone: some Collection<Date>, by history: QuestionHistory) -> Bool {
        history.entries.count >= QuestionHistory.limit && gone.allSatisfy { date in history.entries.allSatisfy { $0.date > date } }
    }

    /// The questions as `questions.json` holds them (the same on every Mac for the same questions), with the newest Clear.
    static func encodedQuestions(_ history: QuestionHistory, cleared: Date?) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(history),
              case var .object(fields)? = (try? JSONSerialization.jsonObject(with: data)).flatMap(AIConfig.JSONValue.init) else { return Data() }
        if let cleared { fields["cleared"] = .string(ICloudSync.dateText(cleared)) }
        let out = JSONEncoder()
        out.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? out.encode(AIConfig.JSONValue.object(fields))) ?? Data()
    }

    static func decodedQuestions(_ data: Data) -> (history: QuestionHistory, cleared: Date?)? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let history = try? decoder.decode(QuestionHistory.self, from: data) else { return nil }
        var cleared: Date?
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = object["cleared"] as? String {
            cleared = ICloudSync.date(text)
        }
        return (QuestionHistory(entries: history.entries), cleared)
    }
}
