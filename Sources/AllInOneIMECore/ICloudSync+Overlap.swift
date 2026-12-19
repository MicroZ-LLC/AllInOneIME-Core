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
    /// not on top of it: the latest stamp of the uploader in its line, `Entry.seen`, is older than the upload, or there
    /// is none). One that doesn't say (nil) is never taken so. The uploader is the Mac id the upload was made under
    /// (`sent.stamp.by`), not `mac`: a Mac moved to new hardware gets a new id, and what the other Mac saw of the
    /// upload is under the old one. An entry by either id is this Mac's own.
    static func overwritten(_ sent: Entry, by theirs: Entry?, mac: String) -> Bool {
        let uploader = sent.stamp.by
        guard let theirs, theirs.stamp != sent.stamp, theirs.stamp.by != mac, theirs.stamp.by != uploader,
              let seen = theirs.seen else { return false }
        return (seen[uploader] ?? .distantPast) < sent.stamp.modified
    }

    /// The records of the lists this Mac uploaded in an earlier run (`beforeKey`), settled by what iCloud holds now
    /// (`remote`; nil when it can't be read: they wait). Only iCloud's entry by another Mac settles one: iCloud holding
    /// none for the key, or still this Mac's own entry (its upload not overwritten yet, or not carried yet), says
    /// nothing, and the marker stays as it is, run after run, until another Mac's entry shows. That one, made on top of the upload (it may have
    /// deleted what was uploaded, which stays so) or by an older version or a join's merge that says nothing (`Entry.seen`: it
    /// can't be judged, taken as settled), settles it: the record is the upload. One made without it (`overwritten`) is not: the
    /// record is the list as it was before the upload, and the upload's change, as it stands in the config and `waited`
    /// (its items' times), is a change made here since, which the run merges with iCloud's item by item (`listMerge`).
    /// A marker is dropped or checked only where its key is synced in this run (`normal`; a joining one, which merges
    /// whole, drops it), kept as it is where its category isn't (`synced`: switched off alone), and dropped with its key's
    /// record (a list that is gone). A single Mac's list keeps one marker, until another Mac's entry shows.
    static func settleUploads(known: inout [String: Entry], waited: inout [String: Entry], remote: [String: Entry]?, normal: (String) -> Bool,
                              synced: (String) -> Bool, mac: String) {
        for (marker, before) in known where marker.hasSuffix("#before") {
            let key = String(marker.dropLast("#before".count))
            guard listItemKey(key) != nil else { continue }
            guard let sent = known[key] else { known[marker] = nil; continue }
            guard let remote, synced(key) else { continue }
            guard normal(key) else { known[marker] = nil; continue }
            guard let theirs = remote[key], theirs.stamp.by != mac, theirs.stamp.by != sent.stamp.by,
                  theirs.stamp != sent.stamp else { continue }
            known[marker] = nil
            guard overwritten(sent, by: theirs, mac: mac) else { continue }
            waited[key] = waited[key] ?? sent
            known[key] = before
        }
    }

    /// What `plan` has this Mac upload (`outgoing`) of the lists, noted for the next run (`settleUploads`): the record each
    /// was made from (`known`). An upload on top of one still unsettled (its marker stands) keeps that marker, the older
    /// `before`, not the unsettled upload: were that overwritten, the upload's items would pass for ones another Mac
    /// removed. Known limit: an item can come back once in two ways (nothing is lost, the conservative direction):
    /// another Mac's removal of an item this Mac added in such an intermediate upload, and this Mac's own removal made in
    /// an unsettled upload when another Mac overwrites with an entry made on the earlier upload. Accepted. A list with no
    /// record (a join's) is left to its own merge.
    static func noteUploads(_ plan: inout Plan, known: [String: Entry]) {
        for key in plan.outgoing.keys where listItemKey(key) != nil {
            guard let before = known[beforeKey(key)] ?? known[key].flatMap({ $0.stamp.isJoining ? nil : $0 }) else { continue }
            plan.entries[beforeKey(key)] = before
        }
    }
}
