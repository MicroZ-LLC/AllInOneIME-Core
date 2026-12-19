import Foundation

/// The jargon list in a run (`ICloudSyncEngine.run`): one here that can't be read, and one saved while the run goes on.
extension ICloudSyncEngine {
    /// This Mac's jargon list, while jargon is synced (nil: none). One here that can't be read (permissions, a folder that
    /// can't be searched, a file not downloaded) is never taken for none, which iCloud's would replace: the list alone is
    /// left out of this run (its key out of `theirs` and `known`, so the plan neither takes iCloud's nor sends one), the
    /// file left as it is; the category waits (not recorded as synced) and the rest of it, the custom commands, syncs.
    /// The list is the user's file at `url`, maybe a link to their dotfiles: followed once, read there, and given back
    /// with where it was read (`SystemFileOps.LinkTarget`: its folder and the file, by identity), for a list written
    /// back (`writeFollowingLinks`' `readFrom`). A folder link on the path switched as it is read makes it unreadable.
    static func localJargon(at url: URL, in categories: Set<ICloudSync.Category>, waiting: inout Set<ICloudSync.Category>,
                            theirs: inout [String: ICloudSync.Entry]?,
                            known: inout [String: ICloudSync.Entry]) -> (Data?, SystemFileOps.LinkTarget) {
        var file = SystemFileOps.LinkTarget((try? SystemFileOps.linkedFile(url)) ?? url)
        guard categories.contains(.jargon) else { return (nil, file) }
        let found: StoreFile.Found<Data>
        do { found = .value(try file.read()) } catch { found = StoreFile.isNoSuchFile(error) ? .missing : .unreadable }
        if case .unreadable = found {
            waiting.insert(.jargon)
            theirs?[ICloudSync.jargonKey] = nil
            known[ICloudSync.jargonKey] = nil
            StoreFile.log.error("iCloud sync: jargon file not readable; kept as it is, not synced this run")
        }
        return (found.value, file)
    }

    /// The most checks of this Mac's jargon file before it is replaced (`takeJargon`): a file that changes before each
    /// of them is left as it is this run.
    static let jargonChecks = 10

    /// iCloud's jargon list (`icloud`, the file its `entry` stamps) taken in: in a join or a rejoin (`Plan.merges`) merged
    /// with this Mac's (`mergedJargon`), else as it is, and written over this Mac's file (`url`) when that differs. The
    /// run read the file once (`read`, nil: none), long before: just before the write the file is read again
    /// (`beforeJargonCheck` first), and it is written only while it still holds those bytes. A file changed since (the
    /// user's editor saved it) is merged again as it is now: in a join, `mergedJargon` with it; else line by line with
    /// what iCloud's changed from the bytes the run read (`jargonMerged`). A result the file already holds isn't written;
    /// one iCloud's lacks is this Mac's change, stamped now and put up (`out`). A file deleted meanwhile is as one the run
    /// never had: iCloud's list comes in, nothing of the older read goes back or up. One that can't be read now, or keeps
    /// changing (`jargonChecks`), is left as it is and out of this run (its record as it was, the category waiting), so
    /// that the next run reads it again. Whether the file was written.
    func takeJargon(_ icloud: Data, entry: ICloudSync.Entry, read: Data?, from link: SystemFileOps.LinkTarget, at url: URL, plan: inout ICloudSync.Plan,
                    state: ICloudSync.State, now: Date, waiting: inout Set<ICloudSync.Category>, out: inout Data?) throws -> Bool {
        let key = ICloudSync.jargonKey, merging = plan.merges[key] != nil, planned = plan.entries[key]
        func record(_ list: Data) {
            guard list != icloud else {
                (plan.entries[key], plan.outgoing[key], out) = (merging ? entry : planned, nil, nil)
                return
            }
            let mine = ICloudSync.Entry(value: ICloudSync.fileValue(list), stamp: .init(modified: now, by: state.macID))
            plan.entries[key] = plan.provisional.contains(key) ? mine.provisional(on: state.macID) : mine
            (plan.outgoing[key], out) = (mine, list)
        }
        var list = icloud
        if merging, let read {
            list = Data(ICloudSync.mergedJargon(String(decoding: icloud, as: UTF8.self), String(decoding: read, as: UTF8.self)).utf8)
            record(list)
        }
        var (expected, source) = (read, link)
        for attempt in 1...Self.jargonChecks {
            beforeJargonCheck(attempt)
            let found: StoreFile.Found<Data>
            do { found = .value(try source.read()) } catch { found = StoreFile.isNoSuchFile(error) ? .missing : .unreadable }
            switch found {
            case .missing where expected == nil, .value where found.value == expected:
                guard list != expected else { return false }
                try writeJargon(list, to: url, readFrom: source)
                return true
            case .missing:
                // Deleted meanwhile: as a run that starts without it, iCloud's list comes in (checked again first).
                // Bound again to where none is now, so that the write makes the file and still refuses one made since (the
                // link's target read earlier holds the deleted file's identity).
                (list, expected, source) = (icloud, nil, SystemFileOps.LinkTarget(source.url))
                record(list)
            case let .value(file):
                list = merging ? Data(ICloudSync.mergedJargon(String(decoding: icloud, as: UTF8.self), String(decoding: file, as: UTF8.self)).utf8)
                    : ICloudSync.jargonMerged(file: file, old: read ?? Data(), new: icloud)
                record(list)
                if list == file { return false }
                expected = file
            case .unreadable, .undecodable:
                StoreFile.log.error("iCloud sync: jargon file not readable before it was replaced; kept as it is, not synced this run")
                return leaveJargonOut(&plan, state: state, waiting: &waiting, out: &out)
            }
        }
        StoreFile.log.error("iCloud sync: jargon file kept changing during the run; kept as it is, synced next run")
        return leaveJargonOut(&plan, state: state, waiting: &waiting, out: &out)
    }

    /// The jargon list left out of this run after it was planned (`takeJargon`): not written, nothing up, its record as it
    /// was, the category waiting.
    private func leaveJargonOut(_ plan: inout ICloudSync.Plan, state: ICloudSync.State, waiting: inout Set<ICloudSync.Category>,
                                out: inout Data?) -> Bool {
        waiting.insert(.jargon)
        Self.keepJargonRecord(true, in: &plan, as: state.entries[ICloudSync.jargonKey])
        out = nil
        return false
    }

    /// The custom commands, when they joined while the jargon list waited (it couldn't be read, or hadn't come down):
    /// the category isn't joined, but the commands have a record (`State.entries`, made only by a run that planned them
    /// with iCloud readable, so only by that join). They are planned again on their own as a joined category's are
    /// (normal: each change wins or loses by the normal rule; rejoining after the category was switched off, `State.synced`),
    /// while the list still joins: a second join would merge them
    /// again, which brings back a command another Mac deleted since. Only while the run syncs the category: one switched
    /// off is never planned. No field of its own in the record, so a record of 0.7.8 in this state (its list waited) is
    /// read the same way: its commands did join once, and their record is what that join left.
    static func planJoinedCommands(_ plan: inout ICloudSync.Plan, state: ICloudSync.State, categories: Set<ICloudSync.Category>,
                                   local: [String: AIConfig.JSONValue], known: [String: ICloudSync.Entry],
                                   remote: [String: ICloudSync.Entry]?, now: Date, changedAt: Date?) {
        let key = ICloudSync.commandsKey
        guard categories.contains(.jargon), !state.joined.contains(.jargon), known[key] != nil else { return }
        let apart = ICloudSync.plan(local: local.filter { $0.key == key }, known: known.filter { $0.key == key },
                                    remote: remote.map { $0.filter { $0.key == key } }, categories: [.jargon],
                                    modes: [.jargon: state.paused.contains(.jargon) ? .rejoining : .normal], mac: state.macID, now: now, changedAt: { _ in changedAt },
                                    refused: state.rejected.mapValues(\.stamp).filter { $0.key == key }, waited: state.pending.filter { $0.key == key })
        (plan.incoming[key], plan.outgoing[key], plan.entries[key]) = (apart.incoming[key], apart.outgoing[key], apart.entries[key])
        plan.pending[key] = apart.pending[key]
        (plan.kept[key], plan.merges[key], plan.listMerged[key]) = (apart.kept[key], apart.merges[key], apart.listMerged[key])
        if apart.provisional.contains(key) { plan.provisional.insert(key) } else { plan.provisional.remove(key) }
    }

    /// The list left out (`leftOut`, `localJargon`): its record as it was (`recorded`), nothing of it in or out.
    static func keepJargonRecord(_ leftOut: Bool, in plan: inout ICloudSync.Plan, as recorded: ICloudSync.Entry?) {
        guard leftOut else { return }
        let key = ICloudSync.jargonKey
        plan.entries[key] = recorded
        plan.outgoing[key] = nil
        plan.incoming[key] = nil
        plan.merges[key] = nil
    }
}

extension ICloudSync.State {
    /// The categories this Mac has synced: those joined, and the jargon category whose commands joined while its list
    /// waited (they have a record: `ICloudSyncEngine.planJoinedCommands`). Switched off, they are paused, and rejoin.
    var synced: Set<ICloudSync.Category> {
        entries[ICloudSync.commandsKey] != nil ? joined.union([.jargon]) : joined
    }

    /// After a run that read iCloud: the categories `done` (joined or rejoined) no longer paused; nor the jargon category
    /// synced (in `categories`) but not joined yet (its list waits), whose commands rejoined this run if it was paused:
    /// they are planned as joined from now on (`ICloudSyncEngine.planJoinedCommands`).
    mutating func unpause(_ done: Set<ICloudSync.Category>, of categories: Set<ICloudSync.Category>) {
        paused.subtract(done)
        if categories.contains(.jargon), !joined.contains(.jargon) { paused.remove(.jargon) }
    }
}
