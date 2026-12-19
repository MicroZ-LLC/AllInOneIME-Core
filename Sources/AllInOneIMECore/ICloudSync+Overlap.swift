import Foundation

/// Uploads that another Mac's run overwrote: iCloud Drive has no compare-and-swap between Macs, so two runs that both
/// read `settings.json` before either wrote it leave the last write, and the first Mac's change gone from iCloud while
/// its record says it is synced. A later run finds out instead (`overwritten`) and merges the change in again.
extension ICloudSync {
    /// The key under which this Mac's record keeps a list as it was before the first of its uploads (or entries it took from another Mac) still unsettled:
    /// the fallback common copy those uploads' changes are merged from (`commonCopy`), until another Mac's entry for
    /// the list shows (`settleUploads`). Not a sync key (`category(of:)` knows none): a record `plan` leaves as it is.
    static func beforeKey(_ key: String) -> String { key + "#before" }

    static func tookKey(_ key: String) -> String { key + "#took" }

    static let markerSuffixes = ["#before", "#took"]

    static func marker(of key: String, in known: [String: Entry]) -> Entry? { known[beforeKey(key)] ?? known[tookKey(key)] }

    /// How many of this Mac's recent uploads (or entries taken from another Mac) of a list it keeps while unsettled (`uploadKey`).
    static let keptUploadCount = 4

    /// The key under which this Mac's record keeps its `rank`th latest unsettled upload of a list (1 is the latest), in
    /// full: the common copies an overwrite made on an older view is merged from (`settleUploads`). Like `beforeKey`, a
    /// note in this Mac's state.json only, never sent to iCloud and not a sync key.
    static func uploadKey(_ key: String, _ rank: Int) -> String { key + "#up\(rank)" }

    /// This Mac's kept unsettled uploads of the list `key` in `known`, the latest first.
    static func keptUploads(of key: String, in known: [String: Entry]) -> [Entry] {
        (1...keptUploadCount).compactMap { known[uploadKey(key, $0)] }
    }

    /// All the bookkeeping of the list `key` (its marker and kept uploads) dropped from `known`, together.
    static func dropBookkeeping(of key: String, from known: inout [String: Entry]) {
        known[beforeKey(key)] = nil
        known[tookKey(key)] = nil
        for rank in 1...keptUploadCount { known[uploadKey(key, rank)] = nil }
    }

    /// The record the other Mac's entry `theirs` was made on, as far as this Mac can tell: the latest of its kept
    /// `uploads` (latest first) that `theirs` saw, by the uploader's id (`Entry.seen`; the id the upload was made
    /// under, as in `overwritten`), else `before`, the list before the first of them. One it saw that the bound
    /// dropped is not known: `before` stands for it, and an item can come back once, never lost.
    static func commonCopy(of uploads: [Entry], before: Entry, theirs: Entry) -> Entry {
        let seen = theirs.seen ?? [:]
        return uploads.first { (seen[$0.stamp.by] ?? .distantPast) >= $0.stamp.modified } ?? before
    }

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

    /// The records of the lists this Mac uploaded in an earlier run (`beforeKey`, `uploadKey`), settled by what
    /// iCloud holds now (`remote`; nil when it can't be read: they wait). Only iCloud's entry by another Mac settles
    /// one: iCloud holding none for the key, or still this Mac's own entry (its upload not overwritten yet, or not
    /// carried yet), says nothing, and the notes stay as they are, run after run, until another Mac's entry shows.
    /// That one, made on top of the upload (it may have deleted what was uploaded, which stays so) or by an older
    /// version or a join's merge that says nothing (`Entry.seen`: it can't be judged, taken as settled), settles it:
    /// the record is the upload. One made without it (`overwritten`) is not: the record is the common copy
    /// (`commonCopy`: the kept upload that Mac last saw, else the list as it was before the first unsettled upload),
    /// and what the uploads changed since, as it stands in the config and `waited` (its items' times), is a change
    /// made here since, which the run merges with iCloud's item by item (`listMerge`). The notes of a key go
    /// together: when settled, when an overwrite is handled, when the list is gone. They are dropped or checked only
    /// where the key is synced in this run (`normal`; a joining one, which merges whole, drops them), kept as they
    /// are where its category isn't (`synced`: switched off alone). A single Mac's list keeps one marker and its few
    /// uploads, until another Mac's entry shows.
    static func settleUploads(known: inout [String: Entry], waited: inout [String: Entry], remote: [String: Entry]?,
                              normal: (String) -> Bool, synced: (String) -> Bool, mac: String) {
        for (markerKey, before) in known {
            guard let suffix = markerSuffixes.first(where: markerKey.hasSuffix) else { continue }
            let key = String(markerKey.dropLast(suffix.count))
            guard listItemKey(key) != nil else { continue }
            guard let sent = known[key] else { dropBookkeeping(of: key, from: &known); continue }
            guard let remote, synced(key) else { continue }
            guard normal(key) else { dropBookkeeping(of: key, from: &known); continue }
            guard let theirs = remote[key], theirs.stamp.by != mac, theirs.stamp.by != sent.stamp.by,
                  theirs.stamp != sent.stamp else { continue }
            let uploads = keptUploads(of: key, in: known)
            dropBookkeeping(of: key, from: &known)
            guard overwritten(sent, by: theirs, mac: mac) else { continue }
            waited[key] = waited[key] ?? sent
            known[key] = commonCopy(of: uploads, before: before, theirs: theirs)
        }
    }

    /// What `plan` has this Mac upload (`outgoing`) or take from another Mac (`notingTakenLists`) of the lists, noted for the
    /// next run (`settleUploads`): the record each was made from (`known`), and it, among the last `keptUploadCount` unsettled. An
    /// upload on top of one still unsettled (its marker stands) keeps that marker, the oldest `before`, as the
    /// fallback: the list before the first unsettled upload, which advances only when another Mac settles them. A
    /// dropped upload doesn't advance it either: that would lose what the other Mac never saw. Limit: an item can
    /// come back once, when the other Mac's view was older than every kept upload but newer than that `before`
    /// (nothing is lost, the conservative direction). A list with no record (a join's) is left to its own merge.
    static func noteUploads(_ plan: inout Plan, known: [String: Entry]) {
        for (key, sent) in plan.outgoing where listItemKey(key) != nil {
            note(sent, ofList: key, known: known, into: &plan.entries, uploadedByThisMac: true)
        }
    }

    static func notingTakenLists(_ plan: Plan, known: [String: Entry], state: State) -> [String: Entry] {
        var entries = plan.entries
        for (key, taken) in plan.entries where isTakenFromAnotherMac(taken, ofList: key, plan: plan, known: known, state: state) {
            note(taken, ofList: key, known: known, into: &entries, uploadedByThisMac: false)
        }
        return entries
    }

    private static func isTakenFromAnotherMac(_ taken: Entry, ofList key: String, plan: Plan, known: [String: Entry], state: State) -> Bool {
        guard listItemKey(key) != nil, plan.outgoing[key] == nil, taken.value != nil, let record = known[key],
              let category = category(of: key), state.joined.contains(category) else { return false }
        return !record.stamp.isJoining && !taken.stamp.isJoining && taken.stamp.by != state.macID && taken.stamp != record.stamp
    }

    private static func note(_ upload: Entry, ofList key: String, known: [String: Entry], into entries: inout [String: Entry],
                             uploadedByThisMac: Bool) {
        let record = known[key].flatMap { $0.stamp.isJoining ? nil : $0 }
        guard let before = marker(of: key, in: known) ?? record else { return }
        let ownMarker = uploadedByThisMac || known[beforeKey(key)] != nil
        entries[beforeKey(key)] = ownMarker ? before : nil
        entries[tookKey(key)] = ownMarker ? nil : before
        let kept = keptUploads(of: key, in: known)
        let uploads = kept.first?.stamp == upload.stamp ? kept : [upload] + kept
        for (index, kept) in uploads.prefix(keptUploadCount).enumerated() {
            entries[uploadKey(key, index + 1)] = kept
        }
    }
}
