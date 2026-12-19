import Foundation

/// Parts of `ICloudSync.plan`, key by key: the mode a key syncs in, this Mac's value as an entry, and what a run that
/// can't read iCloud records.
extension ICloudSync {
    /// The mode `key` syncs in this run, its category being in `categoryMode`.
    ///
    /// A key every Mac of this version has (`defaults`) that this Mac has no record of, in a category it synced: the
    /// record was made by an older version, which didn't sync it (0.6.5: the English words, the switch that learns them).
    /// Its value here at the default (never set here), or a collection iCloud has, joins as a joining Mac's values do:
    /// never over a change made elsewhere (this version's defaults over the words another Mac added, or its learning
    /// turned off), the collection merged. Any other value set here since is a change, and the newer wins, as for a key
    /// both Macs set for the first time (an app's settings, the jargon list).
    ///
    /// A synced list (`listItemKey`) rejoining with a record: the record is the list as both Macs last had it in common
    /// (kept while sync was off), so it syncs as in a normal run: changed on both Macs meanwhile, it is merged item by
    /// item (`listMerge`): what each Mac added stays, what each removed stays removed.
    static func mode(of key: String, _ categoryMode: Mode, record: Entry?, value: AIConfig.JSONValue?, theirs: Entry?,
                     defaults: [String: AIConfig.JSONValue]) -> Mode {
        if categoryMode != .joining, record == nil, let value, let unset = defaults[key],
           value == unset || mergedOnJoin.contains(key) && theirs != nil {
            return .joining
        }
        if categoryMode == .rejoining, record != nil, listItemKey(key) != nil { return .normal }
        return categoryMode
    }

    /// This Mac's `value` of `key` in a normal run, as an entry: its `record` when it hasn't changed (or is `absent` and
    /// that is ignored), else a change stamped by `mac` when its file changed (`changedAt`, if known), never later than
    /// `now` nor before the value it replaces; a list's items it added or changed as old as that (`change`), but those
    /// a run that couldn't reach iCloud found changed already (`waited`, `State.pending`): as old as they are there.
    /// With no record, every item is as old as the value (`change` on none). Nil: no value and no record.
    static func localEntry(_ key: String, _ value: AIConfig.JSONValue?, record: Entry?, absent: Bool, mac: String, now: Date,
                           changedAt: Date?, waited: Entry? = nil) -> Entry? {
        guard let record else {
            return value.map { change(key, $0, stamp: Stamp(modified: min(changedAt ?? now, now), by: mac), on: nil) }
        }
        if record.value == value || absent { return record }
        let at = max(min(changedAt ?? now, now), record.stamp.modified.addingTimeInterval(0.001))
        return change(key, value, stamp: Stamp(modified: at, by: mac), on: record, waited: waited)
    }

    /// What a normal run that can't read iCloud (`settings.json` not downloaded) records of `key`: this Mac's entry
    /// (`mine`), but for a synced list with a record, the record: the list as it last synced stays the base of the merge
    /// with iCloud's (`listMerge`) until this Mac's change has gone up. The change itself is stamped again in the run
    /// that can read iCloud (its file's date), however many runs waited; its items' times are kept (`pending`, a list
    /// changed here whose items have times: `State.pending`), so an item is as old as when a run first found it changed,
    /// not as the file's last save, which may be of something else.
    static func waitingRecord(_ key: String, mine: Entry?, record: Entry?) -> (record: Entry?, pending: Entry?) {
        guard listItemKey(key) != nil, let record else { return (mine, nil) }
        return (record, itemTimedKeys.contains(key) && mine != record ? mine : nil)
    }

    /// What a run that can't reach iCloud at all (iCloud Drive off, signed out: `ICloudSyncEngine`) keeps of this Mac's
    /// values `local` (`State.pending`), as one that can't read `settings.json` does (`waitingRecord`): its changes of the
    /// lists whose items have times since `known` (its record), made when the config file changed (`changedAt`), those
    /// found before (`waited`) as old as they were found; the items it removed as well (`removals`).
    static func pending(local: [String: AIConfig.JSONValue], known: [String: Entry], waited: [String: Entry], mac: String,
                        now: Date, changedAt: Date?) -> [String: Entry] {
        var out: [String: Entry] = [:]
        for key in itemTimedKeys {
            guard let value = local[key], let record = known[key] else { continue }
            let mine = localEntry(key, value, record: record, absent: false, mac: mac, now: now, changedAt: changedAt, waited: waited[key])
            out[key] = waitingRecord(key, mine: mine, record: record).pending
            out[key]?.removed = removals(key, record: record, value: value, waited: waited[key], at: mine?.stamp.modified)
        }
        return out
    }
}
