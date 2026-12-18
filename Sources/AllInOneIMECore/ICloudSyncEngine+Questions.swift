import Foundation

/// The recent questions in a run (`ICloudSyncEngine.run`), merged with iCloud's.
extension ICloudSyncEngine {
    /// How the recent questions went.
    enum QuestionsResult {
        /// Merged: whether this Mac's list changed, and `questions.json` put up (nil: iCloud's is the same).
        case done(changed: Bool, upload: Data?)
        case waiting
        /// This Mac's file isn't a questions file: set aside, nothing merged this time.
        case skipped
        case failed(Error)
    }

    /// A commit of the recent questions in a run (`beforeQuestionsCommit`): the merge written into this Mac's file,
    /// `questions.json` put up in iCloud, or this Mac's file, which isn't a questions file, set aside.
    public enum QuestionsCommit: Sendable { case local, upload, setAside }

    /// The recent questions merged with iCloud's `questions.json` (`{ "entries": […], "cleared": ISO 8601 }`): the
    /// questions of both, newest first, a question once (its newest wording), at most `QuestionHistory.limit`, less every
    /// one asked before the newest Clear.
    ///
    /// A Clear is recorded when the user clears them (`recordQuestionsClear`); one made while the input method wasn't
    /// running is told from this Mac's record (`State.questionsSeen`): questions it had when it last synced that are gone
    /// now, not pushed out by newer ones, dated by the newest of them. Questions deleted because "Remember recent
    /// questions" was turned off are no Clear (`forgetQuestionsSeen`), nor those of a file set aside unreadable when a
    /// question was saved (`QuestionHistory.write`, which marks it). A file here that isn't a questions file is set aside
    /// and nothing is merged this time (it is never taken as no questions); one that can't be read now is left as it is
    /// and waited for; one in iCloud that can't be read is set aside as `settings.json` is. iCloud's file, readable, is
    /// merged whatever its entry says (two Macs' files may have met), and the merge goes up; one stamped but not here is
    /// waited for.
    ///
    /// Each commit (`commitQuestions`), setting this Mac's file aside too, is made only if this Mac's file is still byte
    /// for byte what the run read (or last wrote itself), "Remember recent questions" is still on and it isn't being
    /// turned off (`QuestionsSwitchOff`): otherwise the run commits nothing more and waits.
    func syncQuestions(remote: Bool, entry: ICloudSync.Entry?, state: inout ICloudSync.State, now: Date,
                       report: inout Report) -> QuestionsResult {
        let url = questionsURL
        let found = QuestionHistory.fileLock.withLock { StoreFile.read(url) }
        afterQuestionsRead()
        var history = QuestionHistory()
        switch found {
        case .missing: break
        // There but not readable now: left as it is, the record too, and waited for (`StoreFile.Found.unreadable`).
        case .unreadable: return .waiting
        default:
            guard let data = found.value, let read = Self.decodedQuestions(data) else {
                return setAsideQuestions(read: found.value, state: &state, now: now, report: &report)
            }
            history = read.history
        }
        // Deleted without a Clear, or set aside unreadable when a question was saved (`QuestionHistory.write`): the marks
        // are read after the file, so a deletion this run saw is always marked; a switch-off going on in this process
        // too, whose mark may not be written yet (`forgetQuestionsSeen`). Reading a mark ends no switch-off.
        var marked = QuestionsSwitchOff.isOn(url)
        if marked { state.questionsSeen = [:] }
        for mark in marks {
            if let data = try? Data(contentsOf: mark) {
                (state.questionsSeen, marked) = ([:], true)
                if (try? Data(contentsOf: mark)) == data { try? FileManager.default.removeItem(at: mark) }
            }
        }
        let mine = Dictionary(history.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
        // What a commit refused before the local write leaves (`refused`): the record as the run found it, with the
        // questions this Mac's file had as the run read it seen too (none when the run read a mark). A Clear made during
        // the run, whose own record the app makes only after it (or never: a quit), is then told by the next run from
        // them, as one made between two runs is. Nothing else: they are only seen, never taken for a Clear here.
        let before = (seen: state.questionsSeen.merging(mine, uniquingKeysWith: max), cleared: state.questionsCleared, marked: marked)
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
        return commitMerge((merged, allCleared), read: (found.value, history), upload: unchanged ? nil : data, state: &state,
                           before: before)
    }

    /// This Mac's file, which isn't a questions file (`read`: its bytes as the run read them), set aside through
    /// `commitQuestions`: only while it still holds those bytes, so that a question saved since (which sets them aside
    /// itself and writes a new file) is never moved with them. Refused: nothing is moved, and the run waits with the
    /// record as it found it (none seen when "Remember recent questions" is off now, as in `refused`); the next run reads
    /// what is there then. A move that fails (the folder can't be written) is no set-aside: the questions wait, with its
    /// error in the report (`questionsError`), the file and the record left as they were, for the next run; the other
    /// categories sync as in any run (one file of this Mac's never stops the rest).
    private func setAsideQuestions(read: Data?, state: inout ICloudSync.State, now: Date, report: inout Report) -> QuestionsResult {
        let url = questionsURL
        let folder = ICloudSyncFolder(url: url.deletingLastPathComponent())
        var aside: String?
        let committed: QuestionsCommitted
        do {
            committed = try commitQuestions(.setAside, over: read) { aside = try folder.setAside(url.lastPathComponent, now: now) }
        } catch {
            report.questionsError = Self.describe(error)
            return .waiting
        }
        if case let .refused(remember) = committed {
            if remember == false { state.questionsSeen = [:] }
            return .waiting
        }
        report.questionsSetAside = aside
        state.questionsSeen = [:]
        return .skipped
    }

    /// The merge committed: written here when it changes this Mac's file (as `read`), then put up (`upload`), each
    /// through `commitQuestions`, against what this Mac's file holds as far as the run knows: what it read, then what it
    /// wrote. Done: the questions merged are seen, none when the run read a mark or a switch-off was going on
    /// (`before.marked`) and committed nothing: the file it read may be from before their deletion, which is no Clear.
    /// Done with a commit made, the file was what the run read (or wrote) after the mark, with "Remember" on and no
    /// switch-off: what it merged is seen, so a deletion before the next run is a Clear, as after any run. Refused, none
    /// is seen when it read a mark (`refused`).
    private func commitMerge(_ merge: (history: QuestionHistory, cleared: Date?), read: (data: Data?, history: QuestionHistory),
                             upload data: Data?, state: inout ICloudSync.State,
                             before: (seen: [String: Date], cleared: Date?, marked: Bool)) -> QuestionsResult {
        let url = questionsURL, folder = folder, merged = merge.history
        // The record as of the last commit: as the run found it, then as after its local write (the merge seen, as the
        // base records it after that write).
        var expected = read.data, record = (seen: before.seen, cleared: before.cleared), committed = false
        let seen = Dictionary(merged.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
        do {
            if merged != read.history {
                switch try commitQuestions(.local, over: expected, { _ = try merged.writeHeld(to: url) }) {
                case let .refused(remember): return refused(&state, record, forget: before.marked || remember == false)
                case let .done(written): (expected, record, committed) = (written, (seen, merge.cleared), true)
                }
            }
            if let data {
                switch try commitQuestions(.upload, over: expected, { try folder.write(ICloudSync.questionsFile, data, private: true) }) {
                case let .refused(remember): return refused(&state, record, forget: before.marked || remember == false)
                case .done: committed = true
                }
            }
        } catch {
            return .failed(error)
        }
        (state.questionsSeen, state.questionsCleared) = (before.marked && !committed ? [:] : seen, merge.cleared)
        return .done(changed: merged != read.history, upload: data)
    }

    /// How a commit went: done (this Mac's file as it is after it), or refused (whether "Remember recent questions" is
    /// on: nil when the config couldn't be read).
    enum QuestionsCommitted {
        case done(Data?)
        case refused(remember: Bool?)
    }

    /// `write` done under `QuestionHistory.fileLock`, held through it, only when this Mac's questions file is still byte
    /// for byte `expected` (nil: no file), "Remember recent questions" is on in the config file now (not as the run
    /// read it at the start), and it isn't being turned off (`QuestionsSwitchOff`). The rule asks nothing about what
    /// changed: a Clear, "Remember" turned off and a question simply asked during the run all change the file, and no
    /// attempt is made to tell them apart, which is what let earlier designs bring deleted questions back. A question
    /// asked during a run makes it wait; runs are short, and the next one syncs it.
    ///
    /// The switch-off: turning "Remember" off begins it (`forgetQuestionsSeen`), then clears the file (queued: it waits
    /// for this lock), then saves the switch, so a commit can come while the file and the config are both still as the
    /// run read them, or the file cleared and the config not saved yet. Refused as "Remember" off (none seen) until it is
    /// over, whatever the run did with the forgotten mark. A commit past these checks when it begins completes.
    private func commitQuestions(_ commit: QuestionsCommit, over expected: Data?,
                                 _ write: () throws -> Void) throws -> QuestionsCommitted {
        beforeQuestionsCommit(commit)
        let url = questionsURL, configURL = configURL
        return try QuestionHistory.fileLock.withLock {
            let found = StoreFile.read(url)
            let config = (try? Config.load(from: configURL))?.rememberQuestions
            let remember = switchOffHolds(found, remember: config) ? false : config
            let same: Bool
            switch found {
            case .missing: same = expected == nil
            case let .value(data): same = expected == data
            case .unreadable, .undecodable: same = false
            }
            guard same, remember == true else { return .refused(remember: remember) }
            questionsCommitChecked(commit)
            try write()
            return .done(StoreFile.read(url).value)
        }
    }

    /// Whether a switch-off of "Remember recent questions" holds (`QuestionsSwitchOff`), with `QuestionHistory.fileLock`
    /// held: ended once complete, this Mac's file (`found`) without a question and "Remember" off in the config
    /// (`remember`), both as they are now, and every write queued for the file before it began done. A file that can't be
    /// read may hold questions: it holds.
    func switchOffHolds(_ found: StoreFile.Found<Data>, remember: Bool?) -> Bool {
        guard QuestionsSwitchOff.isOn(questionsURL) else { return false }
        let none: Bool
        switch found {
        case .missing: none = true
        case let .value(data): none = Self.decodedQuestions(data)?.history.entries.isEmpty == true
        case .unreadable, .undecodable: none = false
        }
        return QuestionsSwitchOff.holds(questionsURL, complete: none && remember == false)
    }

    /// The recent questions not synced in a run (not remembered, or the switch off): what went from here meanwhile is no
    /// Clear (none seen), and a switch-off of "Remember" that is complete ends, as a commit ends it (`switchOffHolds`):
    /// turned on again later, with no question asked meanwhile, they sync at once.
    func questionsNotSynced(_ state: inout ICloudSync.State) {
        state.questionsSeen = [:]
        guard QuestionsSwitchOff.isOn(questionsURL) else { return }
        let url = questionsURL, configURL = configURL
        QuestionHistory.fileLock.withLock {
            _ = switchOffHolds(StoreFile.read(url), remember: (try? Config.load(from: configURL))?.rememberQuestions)
        }
    }

    /// A commit refused: the run commits nothing more, and waits, with the record of the questions seen as of its last
    /// commit (`record`: as the run found it, or as after its local write). Nothing is told from what changed: the next
    /// run applies the rule for a change made between two runs. None is seen (`forget`) when "Remember recent questions"
    /// is off now, or the run read a mark of a deletion without a Clear (`marks`): those are no Clear, as in a run that
    /// doesn't sync the questions.
    private func refused(_ state: inout ICloudSync.State, _ record: (seen: [String: Date], cleared: Date?),
                         forget: Bool) -> QuestionsResult {
        (state.questionsSeen, state.questionsCleared) = record
        if forget { state.questionsSeen = [:] }
        return .waiting
    }

    /// The marks of questions deleted without a Clear: `forgetQuestionsSeen`'s, and `QuestionHistory.write`'s when it
    /// set an unreadable file aside.
    var marks: [URL] { [forgottenURL, QuestionHistory.setAsideMark(of: questionsURL)] }

    /// The recent questions are about to be deleted here without a Clear ("Remember recent questions" turned off): what
    /// goes isn't cleared elsewhere, and nothing of them goes up meanwhile. Called before the file is cleared, from any
    /// thread: it waits for no lock. Before it returns, the switch-off holds in this process (`QuestionsSwitchOff`): no
    /// run's commit writes or uploads the questions, or merges iCloud's into this Mac's file, until it is over (its own
    /// clear, queued after this, and the config saved with "Remember" off), whatever a run does with the mark and whatever
    /// was queued on the file queue before it. Then, on the questions' file queue (`QuestionHistory.fileQueue`: before a
    /// clear the caller queues there after this), the mark next to the record (`forgottenURL`) that a run reads after it
    /// reads the questions file, so no run, in this process or after a relaunch, takes the deletion for a Clear. `marked`
    /// is called once, on that queue: nil when the mark was written (or none is needed: sync off and no record yet), or
    /// the error. Nothing is read or written on the caller's thread (the shell's main thread).
    public func forgetQuestionsSeen(marked: @escaping @Sendable (Error?) -> Void) {
        QuestionsSwitchOff.begin(questionsURL, config: configURL)
        let mark = forgottenURL, stateURL = stateURL, configURL = configURL, now = Platform.current.clock.now
        QuestionHistory.fileQueue.async {
            // Also before the first sync has made a record, while sync is on: a run going on may be making it.
            guard FileManager.default.fileExists(atPath: stateURL.path) || (try? Config.load(from: configURL))?.iCloudSync.enabled == true
            else { return marked(nil) }
            do {
                try FileManager.default.createDirectory(at: mark.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(ICloudSync.dateText(now).utf8).write(to: mark, options: .atomic)
                marked(nil)
            } catch {
                marked(error)
            }
        }
    }

    /// `forgetQuestionsSeen(marked:)`, a mark that couldn't be written logged.
    public func forgetQuestionsSeen() {
        forgetQuestionsSeen { error in
            if let error { StoreFile.log.error("recent questions: the mark of their deletion wasn't written: \(type(of: error)), \(private: String(describing: error))") }
        }
    }

    /// The mark `forgetQuestionsSeen` leaves.
    var forgottenURL: URL { stateURL.deletingLastPathComponent().appendingPathComponent("questions-forgotten") }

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
              case var .object(fields)? = (try? OutsideJSON.object(with: data)).flatMap(AIConfig.JSONValue.init) else { return Data() }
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
        if let object = try? OutsideJSON.object(with: data) as? [String: Any], let text = object["cleared"] as? String {
            cleared = ICloudSync.date(text)
        }
        return (QuestionHistory(entries: history.entries), cleared)
    }
}
