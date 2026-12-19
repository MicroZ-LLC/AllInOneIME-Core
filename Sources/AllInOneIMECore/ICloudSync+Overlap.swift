import Foundation

/// Uploads that another Mac's run overwrote: iCloud Drive has no compare-and-swap between Macs, so two runs that both
/// read `settings.json` before either wrote it leave the last write, and the first Mac's change gone from iCloud while
/// its record says it is synced. A later run finds out instead (`overwritten`) and merges the change in again.
extension ICloudSync {
    /// The key under which this Mac's record keeps a list as it was before its last upload of it: the common copy that
    /// upload's change is merged from, until iCloud carries the upload (`unconfirmed`). Not a sync key (`category(of:)`
    /// knows none): a record `plan` leaves as it is.
    static func beforeKey(_ key: String) -> String { key + "#before" }

    /// For a list (`Entry.seen`): the latest stamp of each Mac in the line of entries `entry` is, its own and those it was
    /// made on, by Mac id. A joining stamp dates nothing, the merge it went up with does (`Entry.base`). Nil for a key that
    /// isn't a list.
    static func lineage(_ key: String, _ entry: Entry?) -> [String: Date]? {
        guard listItemKey(key) != nil, let entry else { return nil }
        let own = entry.stamp.isJoining ? entry.base ?? entry.stamp : entry.stamp
        return seen([[own.by: own.modified], entry.seen ?? [:]])
    }

    /// The lines `lines` (`lineage`) as one: the latest stamp of each Mac in any of them. Nil when there are none.
    static func seen(_ lines: [[String: Date]?]) -> [String: Date]? {
        let all = lines.compactMap { $0 }
        return all.isEmpty ? nil : all.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: max) }
    }

    /// Whether iCloud's entry `theirs` of a list is another Mac's, made without this Mac's upload `sent` (a later one,
    /// not on top of it: the latest stamp of this Mac in its line, `Entry.seen`, is older than the upload, or there is
    /// none). One that doesn't say (nil) is never taken so.
    static func overwritten(_ sent: Entry, by theirs: Entry?, mac: String) -> Bool {
        guard let theirs, theirs.stamp != sent.stamp, theirs.stamp.by != mac, let seen = theirs.seen else { return false }
        return (seen[mac] ?? .distantPast) < sent.stamp.modified
    }

    /// The records of the lists this Mac uploaded in an earlier run (`beforeKey`), settled by what iCloud holds now
    /// (`remote`; nil when it can't be read: they wait). An upload iCloud carries, or another Mac's entry was made on top
    /// of (it may have deleted what was uploaded, which stays so), is settled: the record is the upload. One another
    /// Mac's entry was made without (`overwritten`) is not: the record is the list as it was before it, and the upload's
    /// change, as it stands in the config and `waited` (its items' times), is a change made here since, which the run
    /// merges with iCloud's item by item (`listMerge`). `normal`: the keys synced in a normal run (any other is settled).
    static func settleUploads(known: inout [String: Entry], waited: inout [String: Entry], remote: [String: Entry]?, normal: (String) -> Bool,
                              mac: String) {
        for (marker, before) in known where marker.hasSuffix("#before") {
            let key = String(marker.dropLast("#before".count))
            guard listItemKey(key) != nil else { continue }
            if remote == nil, normal(key) { continue }
            known[marker] = nil
            guard normal(key), let sent = known[key], overwritten(sent, by: remote?[key], mac: mac) else { continue }
            waited[key] = waited[key] ?? sent
            known[key] = before
        }
    }

    /// What `plan` has this Mac upload (`outgoing`) of the lists, noted for the next run (`settleUploads`): the record each
    /// was made from (`known`). A list with none (a join's) is left to its own merge.
    static func noteUploads(_ plan: inout Plan, known: [String: Entry]) {
        for key in plan.outgoing.keys where listItemKey(key) != nil {
            guard let before = known[key], !before.stamp.isJoining else { continue }
            plan.entries[beforeKey(key)] = before
        }
    }
}
