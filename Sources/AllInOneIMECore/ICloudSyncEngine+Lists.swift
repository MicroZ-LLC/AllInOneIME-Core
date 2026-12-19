import Foundation

/// The collections in a run (`ICloudSyncEngine.run`): merged with iCloud's, what is recorded of one Settings saved
/// during the run, and when (and of a change whose upload another Mac's run made the run drop), and of one changed while
/// iCloud can't be reached.
extension ICloudSyncEngine {
    /// The collections of `plan.merges` (joining, changed here while off with no record, or changed on both Macs) merged
    /// with iCloud's: a list changed on both Macs as merged already, item by item (`Plan.listMerged`); else as on a join.
    /// The jargon list is merged apart (its file). `replaced`: this Mac's custom commands iCloud's replaced.
    static func mergedCollections(_ plan: ICloudSync.Plan, local: [String: AIConfig.JSONValue], theirs: [String: ICloudSync.Entry]?,
                                  replaced: inout [String]) -> [String: AIConfig.JSONValue] {
        var merged: [String: AIConfig.JSONValue] = [:]
        for (key, entry) in plan.merges where key != ICloudSync.jargonKey {
            guard let mine = local[key], let icloud = entry.value else { continue }
            if let result = plan.listMerged[key]?.value {
                merged[key] = result  // changed on both Macs: merged already, item by item
            } else if key == ICloudSync.commandsKey {
                let result = ICloudSync.mergedCommands(icloud, mine)
                merged[key] = result.value
                replaced = result.replaced
            } else if key == ICloudSync.englishWordsKey {
                // Those added on either Mac stay within the limit before the words learned.
                let addedKey = ICloudSync.addedEnglishWordsKey
                let added = (local[addedKey]?.strings ?? []) + (theirs?[addedKey]?.value?.strings ?? [])
                merged[key] = ICloudSync.mergedEnglishWords(icloud, mine, added: added)
            } else if key == ICloudSync.removedCandidatesKey {
                // Each as it was shown, removed on either Mac (within the limit as the config reads it, the newest kept).
                merged[key] = ICloudSync.mergedWords(icloud, mine, key: { $0 })
            } else {
                merged[key] = key == ICloudSync.addedEnglishWordsKey
                    ? ICloudSync.mergedWords(icloud, mine, key: EnglishWords.key) : ICloudSync.mergedWords(icloud, mine)
            }
        }
        return merged
    }

    /// The record and the upload of each key the run put in the config (`applied`), as this Mac writes them (`after`): a
    /// merge is a change of this Mac's, stamped `now` by `mac`, and goes up; a value taken whole is iCloud's entry.
    static func recordApplied(_ applied: [String], plan: inout ICloudSync.Plan, after: [String: AIConfig.JSONValue],
                              incoming: [String: ICloudSync.Entry], local: [String: AIConfig.JSONValue], now: Date, mac: String) {
        for key in applied {
            if let entry = plan.merges[key] {
                if after[key] == entry.value, plan.listMerged[key] == nil {
                    // iCloud's already holds all of this Mac's: taken as it is (a join's merge is settled).
                    plan.entries[key] = entry
                } else {
                    // Each item of iCloud's it took as it is as old as it is there (`joinMerge`), up and recorded.
                    let mine = plan.listMerged[key].map { $0.with(value: after[key]) }
                        ?? ICloudSync.joinMerge(key, after[key], stamp: .init(modified: now, by: mac), with: entry)
                    plan.outgoing[key] = mine
                    // A join's merge stays provisional (merged again, not replaced) until iCloud carries it; its
                    // `base` is the stamp it goes up with (a change made on top of it isn't merged again).
                    plan.entries[key] = plan.provisional.contains(key) ? mine.provisional(on: mac) : mine
                }
            } else if let entry = incoming[key] {
                // With the merge it derives from (`Entry.base`) and its items' times, for a change made here on top.
                plan.entries[key] = entry.with(value: after[key])
            }
            // The English words given back those added (`ICloudSync.applying`): a change made here on top of what the
            // run had, stamped now, and up, so that every Mac offers them.
            if key == ICloudSync.englishWordsKey, plan.merges[key] == nil,
               ICloudSync.addsWords(after[key], to: incoming[key]?.value ?? local[key]) {
                let mine = ICloudSync.change(key, after[key], stamp: .init(modified: now, by: mac),
                                             on: incoming[key] ?? plan.entries[key])
                plan.outgoing[key] = mine
                plan.entries[key] = mine
            }
        }
    }

    /// When this Mac's changes in the config file were made, as its date says (`ICloudSync.localEntry`): nil when that
    /// is the date of sync's own write (`State.ownConfigWrite`), which dates no change.
    func configChangeDate(_ state: ICloudSync.State) -> Date? {
        guard let date = Self.modificationDate(configURL) else { return nil }
        return state.ownConfigWrite.map { abs(date.timeIntervalSince($0)) < 0.002 } == true ? nil : date
    }

    /// A run while sync is off (the app runs one after every config change): nothing of iCloud read or written. What it
    /// had synced rejoins when it is turned on again (`State.paused`), and this Mac's changes of the lists whose items
    /// have times are kept as the run finds them, as when iCloud can't be reached (`unavailable`, `State.pending`), with
    /// the items removed (`ICloudSync.removals`): the rejoin merges each item by the time it was edited or removed here,
    /// not by the config file's last save, which may be of anything else, nor as of the turn-on.
    func off(_ config: Config, now: Date) -> Report {
        var state = ICloudSync.State.load(from: stateURL)
        let pending = notedPending(config, in: state.synced, state: state, now: now)
        if !state.synced.isEmpty, state.paused != state.synced || pending.mapValues(\.stateJSON) != state.pending.mapValues(\.stateJSON) {
            state.paused = state.synced
            state.pending = pending
            try? state.write(to: stateURL)
        }
        return Report(outcome: .off)
    }

    /// This Mac's changes since its record of the lists of `categories` (those not synced by the run: sync off, or only
    /// their switch), as `off` keeps them (`ICloudSync.pending`): merged with those noted before (`State.pending`).
    func notedPending(_ config: Config, in categories: Set<ICloudSync.Category>, state: ICloudSync.State, now: Date) -> [String: ICloudSync.Entry] {
        ICloudSync.pending(local: ICloudSync.values(of: config, in: categories), known: state.entries, waited: state.pending,
                           mac: state.macID, now: now, changedAt: configChangeDate(state))
    }

    /// Whether the key `key` is synced in a normal run (`modes`, by category): a list with a record in a rejoining category
    /// is, as `ICloudSync.mode(of:)` has it (`records`: the record of each key).
    static func syncsNormally(_ key: String, modes: [ICloudSync.Category: ICloudSync.Mode], records: [String: ICloudSync.Entry]) -> Bool {
        let mode = ICloudSync.category(of: key).flatMap { modes[$0] }
        return mode == .normal || mode == .rejoining && records[key] != nil
    }

    /// `ICloudSync.settleUploads` for a run's `modes`: a key is checked where it syncs normally, and kept as it is where its
    /// category isn't synced at all.
    static func settleUploads(_ known: inout [String: ICloudSync.Entry], _ waited: inout [String: ICloudSync.Entry],
                              remote: [String: ICloudSync.Entry]?, modes: [ICloudSync.Category: ICloudSync.Mode],
                              records: [String: ICloudSync.Entry], mac: String) {
        ICloudSync.settleUploads(known: &known, waited: &waited, remote: remote,
                                 normal: { syncsNormally($0, modes: modes, records: records) },
                                 synced: { ICloudSync.category(of: $0).map { modes[$0] != nil } ?? false }, mac: mac)
    }

    /// A run that can't reach iCloud Drive (`Report.Outcome.unavailable`: turned off, signed out): nothing of iCloud read
    /// or written, but this Mac's changes of the lists whose items have times kept as the run finds them
    /// (`ICloudSync.pending`, `State.pending`), each item as old as when a run first found it changed (the config file's
    /// date then): a save of something else before iCloud is back never makes that change newer than it is.
    func unavailable(_ config: Config, now: Date) -> Report {
        var state = ICloudSync.State.load(from: stateURL)
        let pending = ICloudSync.pending(local: ICloudSync.values(of: config, in: config.iCloudSync.categories), known: state.entries,
                                         waited: state.pending, mac: state.macID, now: now, changedAt: configChangeDate(state))
        if pending.mapValues(\.stateJSON) != state.pending.mapValues(\.stateJSON) {
            state.pending = pending
            try? state.write(to: stateURL)
        }
        return Report(outcome: .unavailable)
    }

    /// The config file after the run's write met a save in Settings (`met`: the file doesn't hold the synced values as
    /// the run wrote them): dated when the save was made, and not taken for the run's own write (`State.ownConfigWrite`).
    /// The next run then stamps what changed here (the save, and an edit made before the run that the run merged in) as
    /// made then, as the file's date says: an edit of the same item made on another Mac after the save wins, and one
    /// made before it loses (`ICloudSync.listMerge`). The save's time is the file's date as the run's write found it
    /// under the lock (`ICloudSync.saveMet(at:)`: the write dates the file later), or, saved after the write, the file's
    /// date now; never before the run (`now`). Taken for the run's own write, it would be stamped with the next run's
    /// time. A file that can't be dated keeps its own date (the write's or the save's), which is then taken as the
    /// change's.
    func dateSavedFile(met: Bool, now: Date, state: inout ICloudSync.State) {
        let saved = ICloudSync.saveMet(at: configURL)
        guard met else { return }
        let date = max(now, saved ?? Self.modificationDate(configURL) ?? now)
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: configURL.path)
        state.ownConfigWrite = nil
    }

    /// The config file after `settingsNow` dropped this Mac's changes `dropped` (another Mac's run wrote their keys
    /// meanwhile), which go up next run. While its date is sync's own write (`State.ownConfigWrite`: this run's, or an
    /// earlier one's), which dates no change, the next run would stamp them with its own time, and an older change would
    /// win over an edit another Mac made after it: the file is dated as the latest of them (never after the run, `now`),
    /// and no longer taken for sync's own write. A save the run's write met dated it already (`dateSavedFile`: the save's
    /// time, never before the run), and keeps that date. A joining stamp dates nothing.
    func dateDropped(_ dropped: [ICloudSync.Entry], now: Date, state: inout ICloudSync.State) {
        guard state.ownConfigWrite != nil, configChangeDate(state) == nil,
              let latest = dropped.map(\.stamp).filter({ !$0.isJoining }).map(\.modified).max() else { return }
        try? FileManager.default.setAttributes([.modificationDate: min(latest, now)], ofItemAtPath: configURL.path)
        state.ownConfigWrite = nil
    }

    /// The record of `key` after Settings saved it in the config file during the run (the run's value not written as
    /// planned): the save stays, and goes up as this Mac's change next run. A synced list is recorded as the list of
    /// iCloud's the run took into the file (`snapshot`), in any mode, with a record or none (a join, a rejoin with none):
    /// Settings' save, and whatever else the file holds that iCloud's lacks (a joining Mac's own items, merged in), is
    /// then this Mac's change, and the next run merges it with iCloud's item by item (`ICloudSync.listMerge`), whoever
    /// changed what since. Never the record from before the run, nor this Mac's list from before a join: what the run
    /// brought would pass for this Mac's own change (or be merged in again, as on a join), and come back after another
    /// Mac deleted it. A list the run took nothing of keeps its record. Else in a join, as the join keeps this Mac's
    /// value (`Plan.kept`: a joining stamp, never over iCloud's real ones); a collection, joining or rejoining, as this
    /// Mac's list with its joining stamp, so that the next run merges it with iCloud's again (never replaces it whole);
    /// anything else as it was recorded before.
    func savedRecord(_ key: String, mode: ICloudSync.Mode, plan: ICloudSync.Plan, after: [String: AIConfig.JSONValue],
                     read config: Config, in categories: Set<ICloudSync.Category>, local: [String: AIConfig.JSONValue],
                     state: ICloudSync.State) -> ICloudSync.Entry? {
        if ICloudSync.listItemKey(key) != nil, let taken = snapshot(key, plan: plan, after: after, read: config, in: categories) {
            return taken
        }
        if ICloudSync.listItemKey(key) != nil, let record = state.entries[key] { return record }
        if mode != .normal, ICloudSync.mergedOnJoin.contains(key), let value = local[key] {
            return ICloudSync.Entry(value: value, stamp: .joining(state.macID))
        }
        return mode == .joining ? plan.kept[key] : state.entries[key]
    }

    /// iCloud's list `key` as the run took it into the config file (`config` as the run read it, `after` as it wrote it):
    /// iCloud's entry (its stamps, its items' times), with its value as this Mac writes it (a name this version doesn't
    /// know left out), as it is recorded when nothing is saved during the run. Taken whole (`Plan.incoming`: also a
    /// join's, of a list a join doesn't merge), or merged with this Mac's list (`Plan.merges`: iCloud's part of the merge,
    /// item by item, `Plan.listMerged`, or as on a join). iCloud's list refused here on its own while the merge passed
    /// (two commands of one name, which the merge makes one): its entry as it is, so that what the merge changed of it
    /// goes up as this Mac's change. Nil when the run took none of it.
    func snapshot(_ key: String, plan: ICloudSync.Plan, after: [String: AIConfig.JSONValue], read config: Config,
                  in categories: Set<ICloudSync.Category>) -> ICloudSync.Entry? {
        if let theirs = plan.incoming[key] { return theirs.with(value: after[key]) }
        guard let theirs = plan.merges[key] else { return nil }
        let taken = ICloudSync.applying([key: theirs.value], to: config, environment: environment)
        guard taken.applied.contains(key) else { return theirs }
        return theirs.with(value: ICloudSync.values(of: taken.config, in: categories)[key])
    }
}
