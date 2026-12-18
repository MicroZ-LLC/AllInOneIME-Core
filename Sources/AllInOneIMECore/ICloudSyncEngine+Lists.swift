import Foundation

/// The collections in a run (`ICloudSyncEngine.run`): merged with iCloud's, and what is recorded of one Settings saved
/// during the run.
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

    /// The record of `key` after Settings saved it in the config file during the run (the run's value not written as
    /// planned): the save stays, and goes up as this Mac's change next run. A synced list with a record is recorded as
    /// the list of iCloud's the run took into the file (`snapshot`), in any mode: Settings' save, and whatever else the
    /// file holds that iCloud's lacks, is then this Mac's change, and the next run merges it with iCloud's item by item
    /// (`ICloudSync.listMerge`), whoever changed what since. Never the record from before the run: what the run brought
    /// would pass for this Mac's own change, and come back after another Mac deleted it. A list the run took nothing of
    /// keeps its record. Else in a join, as the join keeps this Mac's value (`Plan.kept`: a joining stamp, never over
    /// iCloud's real ones); a collection, joining or rejoining, as this Mac's list with its joining stamp, so that the
    /// next run merges it with iCloud's again (never replaces it whole); anything else as it was recorded before.
    func savedRecord(_ key: String, mode: ICloudSync.Mode, plan: ICloudSync.Plan, after: [String: AIConfig.JSONValue],
                     read config: Config, in categories: Set<ICloudSync.Category>, local: [String: AIConfig.JSONValue],
                     state: ICloudSync.State) -> ICloudSync.Entry? {
        if ICloudSync.listItemKey(key) != nil, let record = state.entries[key] {
            return snapshot(key, plan: plan, after: after, read: config, in: categories) ?? record
        }
        if mode != .normal, ICloudSync.mergedOnJoin.contains(key), let value = local[key] {
            return ICloudSync.Entry(value: value, stamp: .joining(state.macID))
        }
        return mode == .joining ? plan.kept[key] : state.entries[key]
    }

    /// iCloud's list `key` as the run took it into the config file (`config` as the run read it, `after` as it wrote it):
    /// iCloud's entry, with its value as this Mac writes it (a name this version doesn't know left out), as it is recorded
    /// when nothing is saved during the run. Taken whole (`Plan.incoming`), or merged with this Mac's change item by item
    /// (`Plan.listMerged`: iCloud's part of the merge). Nil when the run took none of it (a join's merge is merged again).
    func snapshot(_ key: String, plan: ICloudSync.Plan, after: [String: AIConfig.JSONValue], read config: Config,
                  in categories: Set<ICloudSync.Category>) -> ICloudSync.Entry? {
        if let theirs = plan.incoming[key] { return ICloudSync.Entry(value: after[key], stamp: theirs.stamp, base: theirs.base) }
        guard plan.listMerged[key] != nil, let theirs = plan.merges[key] else { return nil }
        let taken = ICloudSync.applying([key: theirs.value], to: config, environment: environment)
        guard taken.applied.contains(key) else { return nil }
        return ICloudSync.Entry(value: ICloudSync.values(of: taken.config, in: categories)[key], stamp: theirs.stamp, base: theirs.base)
    }
}
