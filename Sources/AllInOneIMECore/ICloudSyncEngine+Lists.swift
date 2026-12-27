import Foundation

extension ICloudSyncEngine {
    static func recordApplied(
        _ applied: [String], plan: inout ICloudSync.Plan, after: [String: AIConfig.JSONValue],
        incoming: [String: ICloudSync.Entry], local: [String: AIConfig.JSONValue], now: Date, mac: String
    ) {
        for key in applied {
            guard let planned = plan.listMerged[key] ?? incoming[key] ?? plan.entries[key] else { continue }
            var entry = planned.with(value: after[key])
            let added =
                key == ICloudSync.englishWordsKey
                && ICloudSync.addsWords(after[key], to: plan.listMerged[key]?.value ?? incoming[key]?.value ?? local[key])
            if added {
                let stamp = ICloudSync.Stamp(modified: max(now, planned.stamp.modified.addingTimeInterval(0.001)), by: mac)
                entry = ICloudSync.change(
                    key, after[key], stamp: stamp, on: planned, added: ICloudSync.addedWords(after.merging(local) { new, _ in new }))
            }
            if added || plan.listMerged[key] != nil { plan.outgoing[key] = entry }
            plan.entries[key] = entry
        }
    }

    static func refusedRecord(_ key: String, plan: ICloudSync.Plan, state: ICloudSync.State) -> ICloudSync.Entry? {
        let kept = plan.kept[key], record = state.entries[key]
        return ICloudSync.itemTimedKeys.contains(key) && record == nil && kept?.stamp.isJoining == true ? nil : kept ?? record
    }

    func configChangeDate(_ state: ICloudSync.State) -> Date? {
        guard let date = Self.modificationDate(configURL) else { return nil }
        return state.ownConfigWrite.map { abs(date.timeIntervalSince($0)) < 0.002 } == true ? nil : date
    }

    func off(_ config: Config, now: Date) -> Report {
        removeJargonCopy()
        var state = ICloudSync.State.load(from: stateURL)
        let changed = changedLists(config, in: state.synced, state: state, now: now)
        if !state.synced.isEmpty, state.paused != state.synced || !changed.isEmpty {
            state.paused = state.synced
            state.entries.merge(changed) { _, new in new }
            try? state.write(to: stateURL)
        }
        return Report(outcome: .off)
    }

    func changedLists(_ config: Config, in categories: Set<ICloudSync.Category>, state: ICloudSync.State, now: Date) -> [String: ICloudSync
        .Entry]
    {
        ICloudSync.changedLists(
            ICloudSync.values(of: config, in: categories), known: state.entries, mac: state.macID, now: now,
            changedAt: configChangeDate(state))
    }

    func unavailable(_ config: Config, now: Date) -> Report {
        var state = ICloudSync.State.load(from: stateURL)
        let changed = changedLists(config, in: config.iCloudSync.categories, state: state, now: now)
        if !changed.isEmpty {
            state.entries.merge(changed) { _, new in new }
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
            let latest = dropped.map(\.stamp).filter({ !$0.isJoining }).map(\.modified).max()
        else { return }
        try? FileManager.default.setAttributes([.modificationDate: min(latest, now)], ofItemAtPath: configURL.path)
        state.ownConfigWrite = nil
    }

    func savedRecord(
        _ key: String, mode: ICloudSync.Mode, plan: ICloudSync.Plan, written: Bool,
        state: ICloudSync.State
    ) -> ICloudSync.Entry? {
        if ICloudSync.itemTimedKeys.contains(key) { return written ? plan.entries[key] : plan.kept[key] ?? state.entries[key] }
        return mode == .joining ? plan.kept[key] : state.entries[key]
    }
}
