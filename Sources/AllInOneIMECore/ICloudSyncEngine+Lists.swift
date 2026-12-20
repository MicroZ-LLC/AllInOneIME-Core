import Foundation

extension ICloudSyncEngine {
    static func mergedCollections(_ plan: ICloudSync.Plan, local: [String: AIConfig.JSONValue], theirs: [String: ICloudSync.Entry]?,
                                  replaced: inout [String]) -> [String: AIConfig.JSONValue] {
        var merged: [String: AIConfig.JSONValue] = [:]
        for (key, entry) in plan.merges where key != ICloudSync.jargonKey {
            guard let mine = local[key], let icloud = entry.value else { continue }
            if let result = plan.listMerged[key]?.value {
                merged[key] = result
            } else if key == ICloudSync.commandsKey {
                let result = ICloudSync.mergedCommands(icloud, mine)
                merged[key] = result.value
                replaced = result.replaced
            } else if key == ICloudSync.englishWordsKey {
                let addedKey = ICloudSync.addedEnglishWordsKey
                let added = (local[addedKey]?.strings ?? []) + (theirs?[addedKey]?.value?.strings ?? [])
                merged[key] = ICloudSync.mergedEnglishWords(icloud, mine, added: added)
            } else if key == ICloudSync.removedCandidatesKey {
                merged[key] = ICloudSync.mergedWords(icloud, mine, key: { $0 })
            } else {
                merged[key] = key == ICloudSync.addedEnglishWordsKey
                    ? ICloudSync.mergedWords(icloud, mine, key: EnglishWords.key) : ICloudSync.mergedWords(icloud, mine)
            }
        }
        return merged
    }

    static func recordApplied(_ applied: [String], plan: inout ICloudSync.Plan, after: [String: AIConfig.JSONValue],
                              incoming: [String: ICloudSync.Entry], local: [String: AIConfig.JSONValue], now: Date, mac: String) {
        for key in applied {
            if let entry = plan.merges[key] {
                if after[key] == entry.value, plan.listMerged[key] == nil {
                    plan.entries[key] = entry
                } else {
                    let mine = plan.listMerged[key].map { $0.with(value: after[key]) }
                        ?? ICloudSync.joinMerge(key, after[key], stamp: .init(modified: now, by: mac), with: entry)
                    plan.outgoing[key] = mine
                    plan.entries[key] = plan.provisional.contains(key) ? mine.provisional(on: mac) : mine
                }
            } else if let entry = incoming[key] {
                plan.entries[key] = entry.with(value: after[key])
            }
            if key == ICloudSync.englishWordsKey, plan.merges[key] == nil,
               ICloudSync.addsWords(after[key], to: incoming[key]?.value ?? local[key]) {
                let mine = ICloudSync.change(key, after[key], stamp: .init(modified: now, by: mac),
                                             on: incoming[key] ?? plan.entries[key])
                plan.outgoing[key] = mine
                plan.entries[key] = mine
            }
        }
    }

    func configChangeDate(_ state: ICloudSync.State) -> Date? {
        guard let date = Self.modificationDate(configURL) else { return nil }
        return state.ownConfigWrite.map { abs(date.timeIntervalSince($0)) < 0.002 } == true ? nil : date
    }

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

    func notedPending(_ config: Config, in categories: Set<ICloudSync.Category>, state: ICloudSync.State, now: Date) -> [String: ICloudSync.Entry] {
        ICloudSync.pending(local: ICloudSync.values(of: config, in: categories), known: state.entries, waited: state.pending,
                           mac: state.macID, now: now, changedAt: configChangeDate(state))
    }

    static func syncsNormally(_ key: String, modes: [ICloudSync.Category: ICloudSync.Mode], records: [String: ICloudSync.Entry]) -> Bool {
        let mode = ICloudSync.category(of: key).flatMap { modes[$0] }
        return mode == .normal || mode == .rejoining && records[key] != nil
    }

    static func settleUploads(_ known: inout [String: ICloudSync.Entry], _ waited: inout [String: ICloudSync.Entry],
                              remote: [String: ICloudSync.Entry]?, modes: [ICloudSync.Category: ICloudSync.Mode],
                              records: [String: ICloudSync.Entry], mac: String) {
        ICloudSync.settleUploads(known: &known, waited: &waited, remote: remote,
                                 normal: { syncsNormally($0, modes: modes, records: records) },
                                 synced: { ICloudSync.category(of: $0).map { modes[$0] != nil } ?? false }, mac: mac)
    }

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

    func dateSavedFile(met: Bool, now: Date, state: inout ICloudSync.State) {
        let saved = ICloudSync.saveMet(at: configURL)
        guard met else { return }
        let date = max(now, saved ?? Self.modificationDate(configURL) ?? now)
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: configURL.path)
        state.ownConfigWrite = nil
    }

    func dateDropped(_ dropped: [ICloudSync.Entry], now: Date, state: inout ICloudSync.State) {
        guard state.ownConfigWrite != nil, configChangeDate(state) == nil,
              let latest = dropped.map(\.stamp).filter({ !$0.isJoining }).map(\.modified).max() else { return }
        try? FileManager.default.setAttributes([.modificationDate: min(latest, now)], ofItemAtPath: configURL.path)
        state.ownConfigWrite = nil
    }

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

    func snapshot(_ key: String, plan: ICloudSync.Plan, after: [String: AIConfig.JSONValue], read config: Config,
                  in categories: Set<ICloudSync.Category>) -> ICloudSync.Entry? {
        if let theirs = plan.incoming[key] { return theirs.with(value: after[key]) }
        guard let theirs = plan.merges[key] else { return nil }
        let taken = ICloudSync.applying([key: theirs.value], to: config, environment: environment)
        guard taken.applied.contains(key) else { return theirs }
        return theirs.with(value: ICloudSync.values(of: taken.config, in: categories)[key])
    }
}
