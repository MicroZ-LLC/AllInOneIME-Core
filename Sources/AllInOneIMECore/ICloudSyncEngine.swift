import Foundation

public struct ICloudSyncEngine: @unchecked Sendable {
    public var folder: ICloudSyncFolder
    public var configURL: URL
    public var stateURL: URL
    public var questionsURL: URL
    public var environment: ICloudSync.Environment
    public var now: () -> Date
    public var machineID: () -> String?
    public var writeConfig: (_ config: Config, _ old: Config, _ keys: Set<String>, _ url: URL) throws -> Set<String> = { config, old, keys, url in
        try ICloudSync.writeConfig(config, readAs: old, keys: keys, at: url)
    }
    public var beforeQuestionsCommit: (_ commit: QuestionsCommit) -> Void = { _ in }
    public var afterQuestionsRead: () -> Void = {}
    public var questionsCommitChecked: (_ commit: QuestionsCommit) -> Void = { _ in }
    public var beforeJargonCheck: (_ attempt: Int) -> Void = { _ in }

    public init(folder: ICloudSyncFolder, configURL: URL = Config.defaultURL, stateURL: URL = ICloudSync.State.defaultURL,
                questionsURL: URL = QuestionHistory.defaultURL, environment: ICloudSync.Environment = .init(),
                now: @escaping () -> Date = Date.init, machineID: @escaping () -> String? = { nil }) {
        self.folder = folder
        self.machineID = machineID
        self.configURL = configURL
        self.stateURL = stateURL
        self.questionsURL = questionsURL
        self.environment = environment
        self.now = now
    }

    public struct Report: Equatable, Sendable {
        public enum Outcome: Equatable, Sendable {
            case off
            case unavailable
            case synced
            case waiting
            case failed(String)
        }

        public var outcome: Outcome
        public var applied: [String] = []
        public var uploaded: [String] = []
        public var rejected: [String: ICloudSync.Problem] = [:]
        public var refused: [String: ICloudSync.Problem] = [:]
        public var setAside: String?
        public var configKeys: Set<String> = []
        public var jargonChanged = false
        public var questionsChanged = false
        public var joining: Set<ICloudSync.Category> = []
        public var waitingFor: Set<ICloudSync.Category> = []
        public var newMachine = false
        public var questionsSetAside: String?
        public var questionsError: String?
        public var replacedCommands: [String] = []
        public var unconfirmedCommands: [String] = []

        public init(outcome: Outcome) { self.outcome = outcome }
    }

    public func run() -> Report {
        let now = self.now()
        let config: Config, configFile: SystemFileOps.LinkTarget?
        do {
            (config, configFile) = try Config.loadFollowingLinks(configURL)
        } catch {
            return Report(outcome: .failed(Self.describe(error)))
        }
        let settings = config.iCloudSync
        guard settings.enabled else { return off(config, now: now) }
        guard folder.isAvailable else { return unavailable(config, now: now) }
        var state = ICloudSync.State.load(from: stateURL)
        var report = Report(outcome: .synced)
        if let machine = machineID() {
            if let made = state.machine, made != machine {
                state.macID = UUID().uuidString
                report.newMachine = true
            }
            state.machine = machine
        }
        func fail(_ error: Error) -> Report {
            state.lastError = Self.describe(error)
            try? state.write(to: stateURL)
            return Report(outcome: .failed(state.lastError ?? ""))
        }

        var remote: ICloudSync.RemoteSettings?
        do {
            switch try folder.read(ICloudSync.settingsFile) {
            case .missing: remote = ICloudSync.RemoteSettings()
            case .placeholder: break
            case let .data(data):
                do {
                    remote = try ICloudSync.RemoteSettings.parse(data)
                } catch {
                    let aside = try folder.setAside(ICloudSync.settingsFile, now: now)
                    report.setAside = aside
                    state.setAside = aside
                    remote = ICloudSync.RemoteSettings()
                }
            }
        } catch {
            return fail(error)
        }
        if remote != nil, !state.pendingRemovals.isEmpty {
            for category in state.pendingRemovals.sorted(by: { $0.rawValue < $1.rawValue }) {
                if settings.categories.contains(category) {
                    state.pendingRemovals.remove(category)
                } else if (try? removing(category, state: &state)) == true {
                    state.pendingRemovals.remove(category)
                    if case let .data(data)? = try? folder.read(ICloudSync.settingsFile) { remote = try? ICloudSync.RemoteSettings.parse(data) }
                }
            }
        }
        var waiting = Set<ICloudSync.Category>()

        var categories = settings.categories
        if !config.rememberQuestions { categories.remove(.recentQuestions) }
        state.paused.formUnion(state.synced.subtracting(categories))
        if !categories.contains(.recentQuestions) { questionsNotSynced(&state) }
        var modes: [ICloudSync.Category: ICloudSync.Mode] = [:]
        for category in categories {
            modes[category] = !state.joined.contains(category) ? .joining : state.paused.contains(category) ? .rejoining : .normal
        }
        report.joining = Set(modes.filter { $0.value == .joining }.keys)

        var local = ICloudSync.values(of: config, in: categories)
        let q = ICloudSync.questionsKey, jargonURL = config.jargonURL
        var theirs = remote.map { ICloudSync.collapsingAppKeys($0.entries) }
        let questionsEntry = theirs?[q]
        theirs?[q] = nil
        var known = state.entries
        known[q] = nil
        var waited = state.pending
        Self.settleUploads(&known, &waited, remote: theirs, modes: modes, records: state.entries, mac: state.macID)
        let uploaded = known
        let (jargon, jargonFile) = Self.localJargon(at: jargonURL, in: categories, waiting: &waiting, theirs: &theirs, known: &known)
        if let jargon { local[ICloudSync.jargonKey] = ICloudSync.fileValue(jargon) }
        local = ICloudSync.matchingAppKeys(local, to: Array(known.keys) + (theirs.map { Array($0.keys) } ?? []))
        let dates = (config: configChangeDate(state), jargon: Self.modificationDate(jargonURL))
        var plan = ICloudSync.plan(local: local, known: known, remote: theirs, categories: categories, modes: modes, mac: state.macID,
                                   now: now, changedAt: { $0 == ICloudSync.jargonKey ? dates.jargon : dates.config },
                                   ignoringLocalAbsence: [ICloudSync.jargonKey], refused: state.rejected.mapValues(\.stamp), waited: waited)
        Self.planJoinedCommands(&plan, state: state, categories: categories, local: local, known: known, remote: theirs, now: now,
                                changedAt: dates.config)
        Self.keepJargonRecord(waiting.contains(.jargon), in: &plan, as: state.entries[ICloudSync.jargonKey])

        let merged = Self.mergedCollections(plan, local: local, theirs: theirs, replaced: &report.replacedCommands)

        let incoming = plan.incoming.filter { $0.key != ICloudSync.jargonKey }
        var refused: [String: ICloudSync.State.Rejection] = [:], dropping: [String: ICloudSync.Entry?] = [:]
        if !incoming.isEmpty || !merged.isEmpty {
            var values = incoming.mapValues(\.value)
            for (key, value) in merged { values[key] = value }
            let result = ICloudSync.applying(values, to: config, environment: environment)
            for (key, problem) in result.rejected {
                plan.entries[key] = plan.kept[key] ?? state.entries[key]
                if plan.listMerged[key] != nil, let mine = plan.kept[key], let theirs = plan.merges[key], mine.stamp > theirs.stamp,
                   ICloudSync.problem(key, theirs.value, environment: environment, in: config) == nil {
                    plan.outgoing[key] = mine
                    continue
                }
                guard let stamp = (incoming[key] ?? plan.merges[key])?.stamp else { continue }
                refused[key] = .init(stamp: stamp, problem: problem)
                if state.rejected[key]?.stamp != stamp { report.rejected[key] = problem }
            }
            let after = ICloudSync.matchingAppKeys(ICloudSync.values(of: result.config, in: categories), to: Array(values.keys))
            Self.recordApplied(result.applied, plan: &plan, after: after, incoming: incoming, local: local, now: now, mac: state.macID)
            let keys = AIConfig.changedKeys(config, result.config)
            var written = Set<String>()
            var skipped = Set<String>()
            if !keys.isEmpty {
                do {
                    written = try ICloudSync.whileWriting(configURL, readFrom: configFile) { try writeConfig(result.config, config, keys, configURL) }
                } catch {
                    return fail(error)
                }
                if !written.isEmpty { state.ownConfigWrite = Self.modificationDate(configURL) }
                let file = try? Config.load(from: configURL)
                let current = file.map { ICloudSync.matchingAppKeys(ICloudSync.values(of: $0, in: categories), to: Array(after.keys)) }
                for key in result.applied where keys.contains(Self.topKey(key)) {
                    let record = savedRecord(key, mode: ICloudSync.category(of: key).flatMap { modes[$0] } ?? .normal, plan: plan,
                                             after: after, read: config, in: categories, local: local, state: state)
                    if current.map({ $0[key] == after[key] }) ?? written.contains(Self.topKey(key)) {
                        dropping[key] = record
                        continue
                    }
                    skipped.insert(key)
                    plan.outgoing[key] = nil
                    plan.entries[key] = record
                }
                dateSavedFile(met: !skipped.isEmpty || current.map { $0 != after } == true, now: now, state: &state)
                if written.contains(ICloudSync.marksKey) { report.unconfirmedCommands = (file ?? result.config).marked(since: config) }
            }
            report.applied = result.applied.filter { incoming[$0] != nil && written.contains(Self.topKey($0)) && !skipped.contains($0) }
            report.configKeys = written
        }

        var jargonOut: Data?
        if let entry = plan.incoming[ICloudSync.jargonKey] ?? plan.merges[ICloudSync.jargonKey] {
            if case let .data(data)? = try? folder.read(ICloudSync.jargonFile), ICloudSync.fileValue(data) == entry.value,
               ICloudSync.problem(ICloudSync.jargonKey, entry.value, environment: environment) == nil {
                do {
                    report.jargonChanged = try takeJargon(data, entry: entry, read: jargon, from: jargonFile, at: jargonURL, plan: &plan,
                                                          state: state, now: now, waiting: &waiting, out: &jargonOut)
                } catch {
                    return fail(error)
                }
            } else {
                waiting.insert(.jargon)
                plan.entries[ICloudSync.jargonKey] = plan.kept[ICloudSync.jargonKey] ?? state.entries[ICloudSync.jargonKey]
                plan.outgoing[ICloudSync.jargonKey] = nil
            }
        } else if let entry = plan.outgoing[ICloudSync.jargonKey] {
            if let jargon, ICloudSync.fileValue(jargon) == entry.value {
                jargonOut = jargon
            } else {
                plan.outgoing[ICloudSync.jargonKey] = nil
            }
        } else if let entry = theirs?[ICloudSync.jargonKey], let jargon, ICloudSync.fileValue(jargon) == entry.value {
            var again = false
            if case let .data(data)? = try? folder.read(ICloudSync.jargonFile) { again = ICloudSync.fileValue(data) != entry.value }
            if again {
                do { try folder.write(ICloudSync.jargonFile, jargon) } catch { return fail(error) }
            }
        }

        if categories.contains(.recentQuestions) {
            switch syncQuestions(remote: remote != nil, entry: questionsEntry, state: &state, now: now, report: &report) {
            case .skipped: break
            case let .done(changed, upload):
                report.questionsChanged = changed
                if let upload {
                    plan.outgoing[q] = ICloudSync.Entry(value: ICloudSync.fileValue(upload), stamp: .init(modified: now, by: state.macID))
                }
            case .waiting: waiting.insert(.recentQuestions)
            case let .failed(error): return fail(error)
            }
        }

        if let remote = remote.map({ settingsNow($0, plan: &plan, records: dropping, settled: uploaded, now: now, state: &state) }), !plan.outgoing.isEmpty {
            do {
                if let jargonOut, plan.outgoing[ICloudSync.jargonKey] != nil { try folder.write(ICloudSync.jargonFile, jargonOut) }
                try folder.write(ICloudSync.settingsFile, remote.patched(with: plan.outgoing))
                report.uploaded = plan.outgoing.keys.sorted()
                ICloudSync.noteUploads(&plan, known: uploaded)
            } catch {
                return fail(error)
            }
        }

        let switchedOff = notedPending(config, in: state.synced.subtracting(categories), state: state, now: now)
        (state.entries, state.pending) = (plan.entries, plan.pending.merging(switchedOff) { planned, _ in planned })
        if let entry = plan.outgoing[q] ?? questionsEntry { state.entries[q] = entry }
        state.rejected = remote == nil ? state.rejected : refused
        report.refused = state.rejected.mapValues(\.problem)
        report.waitingFor = waiting
        if remote == nil || !waiting.isEmpty {
            report.outcome = .waiting
        }
        if remote != nil {
            let done = categories.subtracting(waiting)
            state.joined.formUnion(done)
            state.unpause(done, of: categories)
            state.lastSync = now
            state.lastError = nil
        }
        do {
            try state.write(to: stateURL)
        } catch {
            return Report(outcome: .failed(Self.describe(error)))
        }
        return report
    }

    func settingsNow(_ read: ICloudSync.RemoteSettings, plan: inout ICloudSync.Plan, records: [String: ICloudSync.Entry?], settled: [String: ICloudSync.Entry], now: Date,
                     state: inout ICloudSync.State) -> ICloudSync.RemoteSettings {
        guard !plan.outgoing.isEmpty, case let .data(data)? = try? folder.read(ICloudSync.settingsFile),
              let current = try? ICloudSync.RemoteSettings.parse(data), current != read else { return read }
        var dropped: [ICloudSync.Entry] = []
        for key in plan.outgoing.keys where key != ICloudSync.questionsKey && current.entries[key] != read.entries[key] {
            if key != ICloudSync.jargonKey, let entry = plan.outgoing[key] {
                dropped.append(entry)
                if ICloudSync.itemTimedKeys.contains(key) { plan.pending[key] = entry }
            }
            plan.outgoing[key] = nil
            plan.entries[key] = records[key] ?? settled[key]
        }
        dateDropped(dropped, now: now, state: &state)
        return current
    }

    static func topKey(_ key: String) -> String {
        if key.hasPrefix(ICloudSync.appPrefix) { return "appProfiles" }
        if key == ICloudSync.hiddenWordsKey { return "redaction" }
        return key
    }

    public func recordQuestionsClear(at date: Date) {
        guard FileManager.default.fileExists(atPath: stateURL.path), let config = try? Config.load(from: configURL),
              config.iCloudSync.categories.contains(.recentQuestions), config.rememberQuestions else { return }
        var state = ICloudSync.State.load(from: stateURL)
        state.questionsCleared = max(state.questionsCleared ?? date, date)
        try? state.write(to: stateURL)
    }

    public enum Removal: Equatable, Sendable {
        case removed
        case waiting
    }

    @discardableResult
    public func removeFromICloud(_ category: ICloudSync.Category) throws -> Removal {
        guard category == .hiddenWords || category == .recentQuestions else { return .removed }
        var state = ICloudSync.State.load(from: stateURL)
        let done = try removing(category, state: &state)
        if done { state.pendingRemovals.remove(category) } else { state.pendingRemovals.insert(category) }
        try? state.write(to: stateURL)
        return done ? .removed : .waiting
    }

    func writeJargon(_ list: Data, to url: URL, readFrom file: SystemFileOps.LinkTarget) throws {
        try SystemFileOps.createPrivateFolder(at: url.deletingLastPathComponent())
        try SystemFileOps.writeFollowingLinks(list, to: url, readFrom: file)
    }

    func removing(_ category: ICloudSync.Category, state: inout ICloudSync.State) throws -> Bool {
        let key = category == .hiddenWords ? ICloudSync.hiddenWordsKey : ICloudSync.questionsKey
        let fm = FileManager.default
        if category == .recentQuestions, folder.exists {
            for name in [ICloudSync.questionsFile, ICloudSyncFolder.placeholderName(of: ICloudSync.questionsFile)] {
                let file = folder.url.appendingPathComponent(name)
                if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
            }
        }
        for name in (try? fm.contentsOfDirectory(atPath: folder.url.path)) ?? [] {
            let file = folder.url.appendingPathComponent(name)
            if category == .recentQuestions, name.hasPrefix("questions (unreadable ") {
                try fm.removeItem(at: file)
            } else if category == .hiddenWords, name.hasPrefix("settings (unreadable "),
                      let data = try? Data(contentsOf: file), String(decoding: data, as: UTF8.self).contains(ICloudSync.hiddenWordsKey) {
                try fm.removeItem(at: file)
            }
        }
        switch try folder.read(ICloudSync.settingsFile) {
        case .placeholder: return false
        case .missing: break
        case let .data(data):
            if let remote = try? ICloudSync.RemoteSettings.parse(data), remote.entries[key] != nil || data.range(of: Data(key.utf8)) != nil {
                try folder.write(ICloudSync.settingsFile, remote.removing([key]))
            }
        }
        state.entries[key] = nil
        if category == .recentQuestions { state.questionsSeen = [:] }
        return true
    }

    static func questionHash(_ question: String) -> String {
        if case let .object(fields) = ICloudSync.fileValue(Data(QuestionHistory.key(question).utf8)), case let .string(hash)? = fields["sha256"] {
            return hash
        }
        return ""
    }

    public func forget() {
        try? ICloudSync.State().write(to: stateURL)
    }

    static func modificationDate(_ url: URL) -> Date? {
        SystemFileOps().modificationDate(atPath: url.path)
    }

    static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
