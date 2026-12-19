import Foundation

/// One sync through iCloud on this Mac (`ICloudSync`): the config's synced keys, the jargon list and the recent questions
/// merged with `settings.json` and the files beside it in `folder`, both ways. Everything it touches is given (`folder`,
/// `configURL`, `stateURL`, `questionsURL`): the app passes iCloud Drive and the user's files; the tests, two "Macs" in
/// temporary folders sharing one. The learned words are Rime's own sync (`RimeSync`), run by the app.
///
/// A run reads nothing but the config while sync is off, and nothing of iCloud while iCloud Drive isn't there. A
/// `settings.json` not downloaded yet stops what comes in and goes out (local changes are stamped meanwhile); one that
/// isn't JSON is set aside under a new name, never overwritten, and a new one written. The config file is written only
/// when a value from iCloud changes it, key by key (`AIConfig.writing`: its other keys, those this version doesn't know
/// too, keep their text), so the input method and Settings read it again as after any change.
public struct ICloudSyncEngine: @unchecked Sendable {  // used from one queue at a time (the app's sync queue)
    public var folder: ICloudSyncFolder
    public var configURL: URL
    public var stateURL: URL
    public var questionsURL: URL
    public var environment: ICloudSync.Environment
    public var now: () -> Date
    /// This Mac's hardware (a hash of its platform UUID, `ICloudSync.machineID(platformUUID:)`): a record made on another
    /// Mac (copied by Migration Assistant) gets a Mac id of its own. The app gives it (the core can't read the hardware);
    /// the tests give their own. Nil: not known, and the record is taken as this Mac's.
    public var machineID: () -> String?
    /// How the config file is written (`ICloudSync.writeConfig`: a key changed in the file since the run read it is
    /// skipped); the keys written. The app writes it on the main thread, as Settings does, and tells Settings at once.
    /// Called while the file the run read is held for `ICloudSync.writeConfig` (`ICloudSync.whileWriting`), whatever
    /// thread calls that: its write is bound to that file, so a profile switched during the run refuses it.
    public var writeConfig: (_ config: Config, _ old: Config, _ keys: Set<String>, _ url: URL) throws -> Set<String> = { config, old, keys, url in
        try ICloudSync.writeConfig(config, readAs: old, keys: keys, at: url)
    }
    /// Called on the run's thread (the app's sync queue) just before each commit of the recent questions, `.local`,
    /// `.upload` or `.setAside` (`commitQuestions`), before the lock is taken: the tests' seam to change them at that
    /// point. Nothing in the app.
    public var beforeQuestionsCommit: (_ commit: QuestionsCommit) -> Void = { _ in }
    /// Called on the run's thread just after it read this Mac's questions file (`syncQuestions`, the lock released), before
    /// it reads the forgotten marks: the tests' seam to turn "Remember" off at that point. Nothing in the app.
    public var afterQuestionsRead: () -> Void = {}
    /// Called on the run's thread in each commit of the recent questions, with `QuestionHistory.fileLock` held, once every
    /// check passed, just before the write (`commitQuestions`): the tests' seam to turn "Remember" off while a commit is
    /// past its checks. Nothing in the app.
    public var questionsCommitChecked: (_ commit: QuestionsCommit) -> Void = { _ in }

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

    /// What a run did.
    public struct Report: Equatable, Sendable {
        public enum Outcome: Equatable, Sendable {
            /// Sync is off on this Mac: nothing of iCloud was read or written (this Mac's record notes it, so that turning
            /// it on again rejoins).
            case off
            /// iCloud Drive isn't there (or can't be written): turned off in System Settings, or signed out.
            case unavailable
            case synced
            /// Something another Mac wrote isn't downloaded yet (iCloud was asked to): what could be done was.
            case waiting
            case failed(String)
        }

        public var outcome: Outcome
        /// The keys whose value from iCloud went into the config.
        public var applied: [String] = []
        /// The entries written into `settings.json`.
        public var uploaded: [String] = []
        /// Values from iCloud refused this run for the first time (each logged once), and why.
        public var rejected: [String: ICloudSync.Problem] = [:]
        /// All the values from iCloud refused now (Settings → Assistant's checks list them).
        public var refused: [String: ICloudSync.Problem] = [:]
        /// An unreadable `settings.json` set aside this run, by its new name.
        public var setAside: String?
        /// The config's top-level keys written (what to apply at once: the menu bar icon, fuzzy pinyin …).
        public var configKeys: Set<String> = []
        public var jargonChanged = false
        public var questionsChanged = false
        /// The categories that joined (their first sync here) this run.
        public var joining: Set<ICloudSync.Category> = []
        /// The categories still waiting for a file from iCloud (the others synced).
        public var waitingFor: Set<ICloudSync.Category> = []
        /// This Mac's record was made on another Mac (Migration Assistant): it got a Mac id of its own, and Rime's
        /// installation id should be made anew too.
        public var newMachine = false
        /// The recent-questions file on this Mac couldn't be read: set aside under this name, the questions not merged.
        public var questionsSetAside: String?
        /// Why that file, which isn't a questions file, couldn't be set aside this run (the folder can't be written): the
        /// questions wait (`waitingFor`), the other categories synced, and the next run tries again.
        public var questionsError: String?
        /// This Mac's custom commands that iCloud's of the same name replaced when they were merged (logged).
        public var replacedCommands: [String] = []
        /// The custom `suggestions` commands that came from another Mac this run with a program this Mac doesn't run yet,
        /// by name (`Config.unconfirmedCommands`, decision 26): the notice that says there's one to look at in Settings →
        /// Custom Commands, once (one that stays unconfirmed isn't here again).
        public var unconfirmedCommands: [String] = []

        public init(outcome: Outcome) { self.outcome = outcome }
    }

    /// One run, now.
    public func run() -> Report {
        let now = self.now()
        // Read as a save reads it: the run's write is bound to the file read (`ICloudSync.whileWriting`).
        let config: Config, configFile: SystemFileOps.LinkTarget?
        do {
            (config, configFile) = try Config.loadFollowingLinks(configURL)
        } catch {
            return Report(outcome: .failed(Self.describe(error)))
        }
        let settings = config.iCloudSync
        guard settings.enabled else {
            // Off: what it had synced rejoins when it is turned on again.
            var state = ICloudSync.State.load(from: stateURL)
            if !state.synced.isEmpty, state.paused != state.synced {
                state.paused = state.synced
                try? state.write(to: stateURL)
            }
            return Report(outcome: .off)
        }
        guard folder.isAvailable else { return unavailable(config, now: now) }
        var state = ICloudSync.State.load(from: stateURL)
        var report = Report(outcome: .synced)
        // A record copied from another Mac (Migration Assistant): this Mac gets an id of its own.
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

        // settings.json: here, coming down, or not there yet.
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
        // A "Remove from iCloud…" that waited for settings.json: done now that it is here (unless turned on again).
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
        // The categories that are waiting for a file from iCloud (they don't count as synced yet).
        var waiting = Set<ICloudSync.Category>()

        // The categories synced now, each in its mode; those turned off since they synced rejoin later.
        var categories = settings.categories
        // Questions only where they are remembered at all.
        if !config.rememberQuestions { categories.remove(.recentQuestions) }
        state.paused.formUnion(state.synced.subtracting(categories))
        // Recent questions not synced now (not remembered, or the switch off): what went from here meanwhile is no Clear.
        if !categories.contains(.recentQuestions) { questionsNotSynced(&state) }
        var modes: [ICloudSync.Category: ICloudSync.Mode] = [:]
        for category in categories {
            modes[category] = !state.joined.contains(category) ? .joining : state.paused.contains(category) ? .rejoining : .normal
        }
        report.joining = Set(modes.filter { $0.value == .joining }.keys)

        // This Mac's values: the config's synced keys, and the jargon list as its hash. The recent questions are merged
        // on their own (below). The list is the user's file, maybe a link to their dotfiles: followed once (`jargonFile`),
        // read there, and a list written below goes there, or nowhere if a link was re-pointed meanwhile (a folder's on
        // the path too: the folder and the file read are kept by identity, `SystemFileOps.LinkTarget`).
        var local = ICloudSync.values(of: config, in: categories)
        let q = ICloudSync.questionsKey, jargonURL = config.jargonURL
        var theirs = remote.map { ICloudSync.collapsingAppKeys($0.entries) }
        let questionsEntry = theirs?[q]
        theirs?[q] = nil
        var known = state.entries
        known[q] = nil
        let (jargon, jargonFile) = Self.localJargon(at: jargonURL, in: categories, waiting: &waiting, theirs: &theirs, known: &known)
        if let jargon { local[ICloudSync.jargonKey] = ICloudSync.fileValue(jargon) }
        local = ICloudSync.matchingAppKeys(local, to: Array(known.keys) + (theirs.map { Array($0.keys) } ?? []))
        // A change is stamped when its file changed, at most now (`configChangeDate`).
        let dates = (config: configChangeDate(state), jargon: Self.modificationDate(jargonURL))
        var plan = ICloudSync.plan(local: local, known: known, remote: theirs, categories: categories, modes: modes, mac: state.macID,
                                   now: now, changedAt: { $0 == ICloudSync.jargonKey ? dates.jargon : dates.config },
                                   ignoringLocalAbsence: [ICloudSync.jargonKey], refused: state.rejected.mapValues(\.stamp), waited: state.pending)
        Self.planJoinedCommands(&plan, state: state, categories: categories, local: local, known: known, remote: theirs, now: now,
                                changedAt: dates.config)
        Self.keepJargonRecord(waiting.contains(.jargon), in: &plan, as: state.entries[ICloudSync.jargonKey])

        // Collections to merge with iCloud's (joining, or changed here while off).
        let merged = Self.mergedCollections(plan, local: local, theirs: theirs, replaced: &report.replacedCommands)

        // Values from iCloud (and merged ones) into the config, each checked as Settings checks it.
        let incoming = plan.incoming.filter { $0.key != ICloudSync.jargonKey }
        // `dropping`: the record of each key the run put in the config file as planned, should its upload be dropped
        // (`settingsNow`), as one a save met is recorded (`savedRecord`; nil: none).
        var refused: [String: ICloudSync.State.Rejection] = [:], dropping: [String: ICloudSync.Entry?] = [:]
        if !incoming.isEmpty || !merged.isEmpty {
            var values = incoming.mapValues(\.value)
            for (key, value) in merged { values[key] = value }
            let result = ICloudSync.applying(values, to: config, environment: environment)
            for (key, problem) in result.rejected {
                plan.entries[key] = plan.kept[key] ?? state.entries[key]
                // Both lists merged too long (the languages): the newer whole, as before; never over a list of iCloud's
                // refused here itself (a command this Mac can't run): that one waits, as any refused value does.
                if plan.listMerged[key] != nil, let mine = plan.kept[key], let theirs = plan.merges[key], mine.stamp > theirs.stamp,
                   ICloudSync.problem(key, theirs.value, environment: environment, in: config) == nil {
                    plan.outgoing[key] = mine
                    continue
                }
                guard let stamp = (incoming[key] ?? plan.merges[key])?.stamp else { continue }
                refused[key] = .init(stamp: stamp, problem: problem)
                if state.rejected[key]?.stamp != stamp { report.rejected[key] = problem }
            }
            // Recorded as this Mac writes them (a name this version doesn't know left out), with iCloud's stamps; a merge
            // is a change of this Mac's, stamped now, and goes up.
            let after = ICloudSync.matchingAppKeys(ICloudSync.values(of: result.config, in: categories), to: Array(values.keys))
            for key in result.applied {
                if let entry = plan.merges[key] {
                    if after[key] == entry.value {
                        // iCloud's already holds all of this Mac's: taken as it is (a join's merge is settled).
                        plan.entries[key] = entry
                    } else {
                        // Each item of iCloud's it took as it is as old as it is there (`joinMerge`), up and recorded.
                        let mine = plan.listMerged[key].map { $0.with(value: after[key]) }
                            ?? ICloudSync.joinMerge(key, after[key], stamp: .init(modified: now, by: state.macID), with: entry)
                        plan.outgoing[key] = mine
                        // A join's merge stays provisional (merged again, not replaced) until iCloud carries it; its
                        // `base` is the stamp it goes up with (a change made on top of it isn't merged again).
                        plan.entries[key] = plan.provisional.contains(key) ? mine.provisional(on: state.macID) : mine
                    }
                } else if let entry = incoming[key] {
                    // With the merge it derives from (`Entry.base`) and its items' times, for a change made here on top.
                    plan.entries[key] = entry.with(value: after[key])
                }
                // The English words given back those added (`ICloudSync.applying`): a change made here on top of what the
                // run had, stamped now, and up, so that every Mac offers them.
                if key == ICloudSync.englishWordsKey, plan.merges[key] == nil,
                   ICloudSync.addsWords(after[key], to: incoming[key]?.value ?? local[key]) {
                    let mine = ICloudSync.change(key, after[key], stamp: .init(modified: now, by: state.macID),
                                                 on: incoming[key] ?? plan.entries[key])
                    plan.outgoing[key] = mine
                    plan.entries[key] = mine
                }
            }
            let keys = AIConfig.changedKeys(config, result.config)
            var written = Set<String>()
            // The sync keys Settings changed in the file meanwhile: not written, Settings' save kept.
            var skipped = Set<String>()
            if !keys.isEmpty {
                do {
                    written = try ICloudSync.whileWriting(configURL, readFrom: configFile) { try writeConfig(result.config, config, keys, configURL) }
                } catch {
                    return fail(error)
                }
                if !written.isEmpty { state.ownConfigWrite = Self.modificationDate(configURL) }
                // Read back, sync key by sync key: `writeConfig` writes every item Settings didn't change (another app's
                // settings, a redaction switch, the hidden words are each their own), so a key the file doesn't hold as
                // the run wrote it is one Settings changed itself. That save stays, and goes up as this Mac's change next
                // run, recorded as the run found it (`savedRecord`).
                // A synced list saved meanwhile holds the run's items too, Settings' version of an item both changed
                // (`ICloudSync.writeConfig`), and goes up next run merged with iCloud's, item by item, on the list of
                // iCloud's the run took (`savedRecord`). Known limit: an object-valued key (the presets, the keyboard layouts, an app's
                // settings) changed on two Macs between syncs is still the newer one's whole.
                let file = try? Config.load(from: configURL)
                let current = file.map { ICloudSync.matchingAppKeys(ICloudSync.values(of: $0, in: categories), to: Array(after.keys)) }
                for key in result.applied where keys.contains(Self.topKey(key)) {
                    let record = savedRecord(key, mode: ICloudSync.category(of: key).flatMap { modes[$0] } ?? .normal, plan: plan,
                                             after: after, read: config, in: categories, local: local, state: state)
                    // As written (unreadable now: taken as written): recorded as planned, unless its upload is dropped.
                    if current.map({ $0[key] == after[key] }) ?? written.contains(Self.topKey(key)) {
                        dropping[key] = record
                        continue
                    }
                    skipped.insert(key)
                    plan.outgoing[key] = nil
                    plan.entries[key] = record
                }
                // A save met the write: what it changed is as old as the run, not the next one (`dateSavedFile`).
                dateSavedFile(met: !skipped.isEmpty || current.map { $0 != after } == true, now: now, state: &state)
                // The notice of the commands this run marked, as the file has them (Settings may have saved meanwhile).
                if written.contains(ICloudSync.marksKey) { report.unconfirmedCommands = (file ?? result.config).marked(since: config) }
            }
            report.applied = result.applied.filter { incoming[$0] != nil && written.contains(Self.topKey($0)) && !skipped.contains($0) }
            report.configKeys = written
        }

        // The jargon list: a newer one (or a merge) once its file is here and is the one stamped.
        var jargonOut: Data?
        if let entry = plan.incoming[ICloudSync.jargonKey] ?? plan.merges[ICloudSync.jargonKey] {
            if case let .data(data)? = try? folder.read(ICloudSync.jargonFile), ICloudSync.fileValue(data) == entry.value,
               ICloudSync.problem(ICloudSync.jargonKey, entry.value, environment: environment) == nil {
                var list = data
                if plan.merges[ICloudSync.jargonKey] != nil, let jargon {
                    list = Data(ICloudSync.mergedJargon(String(decoding: data, as: UTF8.self), String(decoding: jargon, as: UTF8.self)).utf8)
                    let mine = ICloudSync.Entry(value: ICloudSync.fileValue(list), stamp: .init(modified: now, by: state.macID))
                    plan.entries[ICloudSync.jargonKey] = list == data ? entry
                        : plan.provisional.contains(ICloudSync.jargonKey) ? mine.provisional(on: state.macID) : mine
                    if list != data {
                        plan.outgoing[ICloudSync.jargonKey] = mine
                        jargonOut = list
                    }
                }
                if list != jargon {
                    do {
                        try SystemFileOps.createPrivateFolder(at: jargonURL.deletingLastPathComponent())
                        try SystemFileOps.writeFollowingLinks(list, to: jargonURL, readFrom: jargonFile)
                        report.jargonChanged = true
                    } catch {
                        return fail(error)
                    }
                }
            } else {
                // Not here yet: this Mac's own list stays, and nothing goes over iCloud's.
                waiting.insert(.jargon)
                plan.entries[ICloudSync.jargonKey] = plan.kept[ICloudSync.jargonKey] ?? state.entries[ICloudSync.jargonKey]
                plan.outgoing[ICloudSync.jargonKey] = nil
            }
        } else if let entry = plan.outgoing[ICloudSync.jargonKey] {
            if let jargon, ICloudSync.fileValue(jargon) == entry.value {
                jargonOut = jargon
            } else {
                plan.outgoing[ICloudSync.jargonKey] = nil  // no list here to send (deleted on this Mac only)
            }
        } else if let entry = theirs?[ICloudSync.jargonKey], let jargon, ICloudSync.fileValue(jargon) == entry.value {
            // iCloud's jargon.txt isn't the list its entry stamps (two Macs' files met), and this Mac has that one: it
            // goes up again, so that no Mac waits for it forever.
            // (A missing one may just not be listed here yet: waited for.)
            var again = false
            if case let .data(data)? = try? folder.read(ICloudSync.jargonFile) { again = ICloudSync.fileValue(data) != entry.value }
            if again {
                do { try folder.write(ICloudSync.jargonFile, jargon) } catch { return fail(error) }
            }
        }

        // Recent questions: always merged, both lists, newest first, a question once; a Clear anywhere drops every
        // question asked before it.
        if categories.contains(.recentQuestions) {
            switch syncQuestions(remote: remote != nil, entry: questionsEntry, state: &state, now: now, report: &report) {
            case .skipped: break
            case let .done(changed, upload):
                report.questionsChanged = changed
                if let upload {  // put up already (`commitQuestions`): stamped with the rest
                    plan.outgoing[q] = ICloudSync.Entry(value: ICloudSync.fileValue(upload), stamp: .init(modified: now, by: state.macID))
                }
            case .waiting: waiting.insert(.recentQuestions)
            case let .failed(error): return fail(error)
            }
        }

        // Out: the files first, then the entries that stamp them, then only the entries this Mac writes, into the file as it
        // is now: what another Mac's run wrote since this run read it stays (`settingsNow`).
        if let remote = remote.map({ settingsNow($0, plan: &plan, records: dropping, now: now, state: &state) }), !plan.outgoing.isEmpty {
            do {
                if let jargonOut, plan.outgoing[ICloudSync.jargonKey] != nil { try folder.write(ICloudSync.jargonFile, jargonOut) }
                try folder.write(ICloudSync.settingsFile, remote.patched(with: plan.outgoing))
                report.uploaded = plan.outgoing.keys.sorted()
            } catch {
                return fail(error)
            }
        }

        // The changes not up yet, while iCloud can't be read (none once it can: they are in the record, or up).
        (state.entries, state.pending) = (plan.entries, plan.pending)
        if let entry = plan.outgoing[q] ?? questionsEntry { state.entries[q] = entry }
        // Refused values are checked again each run (a key saved since lets one in); while iCloud can't be read, the last
        // ones stand.
        state.rejected = remote == nil ? state.rejected : refused
        report.refused = state.rejected.mapValues(\.problem)
        report.waitingFor = waiting
        if remote == nil || !waiting.isEmpty {
            report.outcome = .waiting
        }
        if remote != nil {
            // Each category synced (none of its files still coming down) has joined, or rejoined; one waiting doesn't keep
            // the others from counting as synced.
            let done = categories.subtracting(waiting)
            state.joined.formUnion(done)
            state.unpause(done, of: categories)
            state.lastSync = now
            state.lastError = nil
        }
        // Known limit: a crash before this (config.json and settings.json written, the record not) leaves no record:
        // the next run joins again under a new Mac id, and what another Mac deleted meanwhile is merged back once.
        do {
            try state.write(to: stateURL)
        } catch {
            return Report(outcome: .failed(Self.describe(error)))
        }
        return report
    }

    /// settings.json as it is now, for the run's entries (`plan.outgoing`) to go into; `read`, as the run read it, when it
    /// is the same or can't be read now. Another Mac's run that read it too wrote it meanwhile: its entries stay, and an
    /// entry of this run's of a key it changed isn't put over it, nor recorded as synced, so that the next run finds this
    /// Mac's change still to go up and merges it with that Mac's (a list item by item, `ICloudSync.listMerge`). Recorded
    /// as the run found it: a key the run put in the config file as one a save met is (`records`, `savedRecord`: a list as
    /// iCloud's the run took, never the record from before the run, on which what the run brought would pass for this
    /// Mac's own addition and come back after that Mac deleted it), any other as before the run (`state`); and dated when
    /// it was made (`dateDropped`). Not the recent questions: put up already, under their own lock.
    func settingsNow(_ read: ICloudSync.RemoteSettings, plan: inout ICloudSync.Plan, records: [String: ICloudSync.Entry?], now: Date,
                     state: inout ICloudSync.State) -> ICloudSync.RemoteSettings {
        guard !plan.outgoing.isEmpty, case let .data(data)? = try? folder.read(ICloudSync.settingsFile),
              let current = try? ICloudSync.RemoteSettings.parse(data), current != read else { return read }
        var dropped: [ICloudSync.Entry] = []
        for key in plan.outgoing.keys where key != ICloudSync.questionsKey && current.entries[key] != read.entries[key] {
            if key != ICloudSync.jargonKey, let entry = plan.outgoing[key] { dropped.append(entry) }  // the jargon: its own file's date
            plan.outgoing[key] = nil
            plan.entries[key] = records[key] ?? state.entries[key]
        }
        dateDropped(dropped, now: now, state: &state)
        return current
    }

    /// The config file's top-level key a sync key is in ("appProfiles" for "appProfiles.<id>", "redaction" for the hidden
    /// words).
    static func topKey(_ key: String) -> String {
        if key.hasPrefix(ICloudSync.appPrefix) { return "appProfiles" }
        if key == ICloudSync.hiddenWordsKey { return "redaction" }
        return key
    }

    /// The user cleared the recent questions at `date` ("Clear" in Settings, not turning "Remember recent questions"
    /// off): every Mac drops the questions asked before it. Noted in this Mac's record, if it has one, and only while
    /// this Mac syncs the recent questions: a Clear made while it doesn't is this Mac's alone (turned on later, the other
    /// Macs' questions come back here).
    public func recordQuestionsClear(at date: Date) {
        guard FileManager.default.fileExists(atPath: stateURL.path), let config = try? Config.load(from: configURL),
              config.iCloudSync.categories.contains(.recentQuestions), config.rememberQuestions else { return }
        var state = ICloudSync.State.load(from: stateURL)
        state.questionsCleared = max(state.questionsCleared ?? date, date)
        try? state.write(to: stateURL)
    }

    /// How "Remove from iCloud…" for the hidden words or the recent questions went.
    public enum Removal: Equatable, Sendable {
        case removed
        /// `settings.json` isn't downloaded yet: noted, and done by the next run that can read it.
        case waiting
    }

    /// "Remove from iCloud…" for the hidden words or the recent questions: their entry (and `questions.json`) taken out of
    /// iCloud, with the set-aside copies that hold them, every other entry as it is. Other Macs keep theirs; one still
    /// syncing them puts its own back. While `settings.json` isn't downloaded yet it waits (`State.pendingRemovals`).
    @discardableResult
    public func removeFromICloud(_ category: ICloudSync.Category) throws -> Removal {
        guard category == .hiddenWords || category == .recentQuestions else { return .removed }
        var state = ICloudSync.State.load(from: stateURL)
        let done = try removing(category, state: &state)
        if done { state.pendingRemovals.remove(category) } else { state.pendingRemovals.insert(category) }
        try? state.write(to: stateURL)
        return done ? .removed : .waiting
    }

    /// Takes `category` out of iCloud; false while `settings.json` isn't downloaded yet.
    func removing(_ category: ICloudSync.Category, state: inout ICloudSync.State) throws -> Bool {
        let key = category == .hiddenWords ? ICloudSync.hiddenWordsKey : ICloudSync.questionsKey
        let fm = FileManager.default
        if category == .recentQuestions, folder.exists {
            for name in [ICloudSync.questionsFile, ICloudSyncFolder.placeholderName(of: ICloudSync.questionsFile)] {
                let file = folder.url.appendingPathComponent(name)
                if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
            }
        }
        // The copies set aside when they couldn't be read may hold them too.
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

    /// A question's key (`QuestionHistory.key`) as this Mac's record keeps it: hashed, never the text.
    static func questionHash(_ question: String) -> String {
        if case let .object(fields) = ICloudSync.fileValue(Data(QuestionHistory.key(question).utf8)), case let .string(hash)? = fields["sha256"] {
            return hash
        }
        return ""
    }

    /// Forgets what this Mac synced (after "Remove from iCloud…"): turned on again, it joins as a Mac that never synced,
    /// under a new Mac id. Not the old one: a join's record is `Stamp.joining(macID)`, and another Mac's list still based
    /// on this Mac's earlier join (`Entry.base`), or stamped by it, would pass for a change made on top of the new join
    /// and replace it, losing what this Mac added while off.
    public func forget() {
        try? ICloudSync.State().write(to: stateURL)
    }

    /// The file's date, a link followed (a linked config.json is written where it leads; the link's own date stays).
    static func modificationDate(_ url: URL) -> Date? {
        SystemFileOps().modificationDate(atPath: url.path)
    }

    static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
