import Foundation

extension ICloudSyncEngine {
    enum QuestionsResult {
        case done(changed: Bool, upload: Data?)
        case waiting
        case skipped
        case failed(Error)
    }

    public enum QuestionsCommit: Sendable { case local, upload, setAside }

    func syncQuestions(remote: Bool, entry: ICloudSync.Entry?, state: inout ICloudSync.State, now: Date,
                       report: inout Report) -> QuestionsResult {
        let url = questionsURL
        let found = QuestionHistory.fileLock.withLock { StoreFile.read(url) }
        afterQuestionsRead()
        var history = QuestionHistory()
        switch found {
        case .missing: break
        case .unreadable: return .waiting
        default:
            guard let data = found.value, let read = Self.decodedQuestions(data) else {
                return setAsideQuestions(read: found.value, state: &state, now: now, report: &report)
            }
            history = read.history
        }
        var marked = QuestionsSwitchOff.isOn(url)
        if marked { state.questionsSeen = [:] }
        for mark in marks {
            if let data = try? Data(contentsOf: mark) {
                (state.questionsSeen, marked) = ([:], true)
                if (try? Data(contentsOf: mark)) == data { try? FileManager.default.removeItem(at: mark) }
            }
        }
        let mine = Dictionary(history.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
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

    private func commitMerge(_ merge: (history: QuestionHistory, cleared: Date?), read: (data: Data?, history: QuestionHistory),
                             upload data: Data?, state: inout ICloudSync.State,
                             before: (seen: [String: Date], cleared: Date?, marked: Bool)) -> QuestionsResult {
        let url = questionsURL, folder = folder, merged = merge.history
        var expected = read.data, record = (seen: before.seen, cleared: before.cleared), committed = false
        let seen = Dictionary(merged.entries.map { (Self.questionHash($0.question), $0.date) }, uniquingKeysWith: max)
        do {
            if merged != read.history {
                switch try commitQuestions(.local, over: expected, { _ = try merged.writeHeld(to: url, queued: QuestionsSwitchOff.mergeTicket) }) {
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

    enum QuestionsCommitted {
        case done(Data?)
        case refused(remember: Bool?)
    }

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

    func questionsNotSynced(_ state: inout ICloudSync.State) {
        state.questionsSeen = [:]
        guard QuestionsSwitchOff.isOn(questionsURL) else { return }
        let url = questionsURL, configURL = configURL
        QuestionHistory.fileLock.withLock {
            _ = switchOffHolds(StoreFile.read(url), remember: (try? Config.load(from: configURL))?.rememberQuestions)
        }
    }

    private func refused(_ state: inout ICloudSync.State, _ record: (seen: [String: Date], cleared: Date?),
                         forget: Bool) -> QuestionsResult {
        (state.questionsSeen, state.questionsCleared) = record
        if forget { state.questionsSeen = [:] }
        return .waiting
    }

    var marks: [URL] { [forgottenURL, QuestionHistory.setAsideMark(of: questionsURL)] }

    public func forgetQuestionsSeen(marked: @escaping @Sendable (Error?) -> Void) {
        QuestionsSwitchOff.begin(questionsURL, config: configURL)
        let mark = forgottenURL, stateURL = stateURL, configURL = configURL, now = Platform.current.clock.now
        QuestionHistory.fileQueue.async {
            guard FileManager.default.fileExists(atPath: stateURL.path) || (try? Config.load(from: configURL))?.iCloudSync.enabled == true
            else { return marked(nil) }
            do {
                try SystemFileOps.createPrivateFolder(at: mark.deletingLastPathComponent())
                try Data(ICloudSync.dateText(now).utf8).write(to: mark, options: .atomic)
                marked(nil)
            } catch {
                marked(error)
            }
        }
    }

    public func forgetQuestionsSeen() {
        forgetQuestionsSeen { error in
            if let error { StoreFile.log.error("recent questions: the mark of their deletion wasn't written: \(type(of: error))") }
        }
    }

    var forgottenURL: URL { stateURL.deletingLastPathComponent().appendingPathComponent("questions-forgotten") }

    static func pushedOut(_ gone: some Collection<Date>, by history: QuestionHistory) -> Bool {
        history.entries.count >= QuestionHistory.limit && gone.allSatisfy { date in history.entries.allSatisfy { $0.date > date } }
    }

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
