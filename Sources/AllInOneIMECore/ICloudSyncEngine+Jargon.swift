import Foundation

/// The jargon list in a run (`ICloudSyncEngine.run`): one here that can't be read.
extension ICloudSyncEngine {
    /// This Mac's jargon list, while jargon is synced (nil: none). One here that can't be read (permissions, a folder that
    /// can't be searched, a file not downloaded) is never taken for none, which iCloud's would replace: the list alone is
    /// left out of this run (its key out of `theirs` and `known`, so the plan neither takes iCloud's nor sends one), the
    /// file left as it is; the category waits (not recorded as synced) and the rest of it, the custom commands, syncs.
    static func localJargon(at url: URL, in categories: Set<ICloudSync.Category>, waiting: inout Set<ICloudSync.Category>,
                            theirs: inout [String: ICloudSync.Entry]?, known: inout [String: ICloudSync.Entry]) -> Data? {
        guard categories.contains(.jargon) else { return nil }
        let found = StoreFile.read(url)
        if case .unreadable = found {
            waiting.insert(.jargon)
            theirs?[ICloudSync.jargonKey] = nil
            known[ICloudSync.jargonKey] = nil
            StoreFile.log.error("iCloud sync: jargon file not readable; kept as it is, not synced this run")
        }
        return found.value
    }

    /// The custom commands, when they joined while the jargon list waited (`State.partlyJoined`): planned again on their
    /// own, as rejoining (each side's change told against the record), while the list still joins. Never merged as in a
    /// join again, which would bring back a command another Mac deleted since.
    static func planCommandsApart(_ plan: inout ICloudSync.Plan, state: ICloudSync.State, local: [String: AIConfig.JSONValue],
                                  known: [String: ICloudSync.Entry], remote: [String: ICloudSync.Entry]?, now: Date,
                                  changedAt: Date?) {
        let key = ICloudSync.commandsKey
        guard state.partlyJoined.contains(.jargon) else { return }
        let mac = state.macID, refused = state.rejected.mapValues(\.stamp)
        let apart = ICloudSync.plan(local: local.filter { $0.key == key }, known: known.filter { $0.key == key },
                                    remote: remote.map { $0.filter { $0.key == key } }, categories: [.jargon],
                                    modes: [.jargon: .rejoining], mac: mac, now: now, changedAt: { _ in changedAt },
                                    refused: refused.filter { $0.key == key })
        (plan.incoming[key], plan.outgoing[key], plan.entries[key]) = (apart.incoming[key], apart.outgoing[key], apart.entries[key])
        (plan.kept[key], plan.merges[key]) = (apart.kept[key], apart.merges[key])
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
    /// iCloudSync/state.json in the app's data folder (`CorePaths.dataDir`: ~/Library/Application Support/AllInOneIME
    /// on a Mac).
    public static var defaultURL: URL {
        CorePaths.dataDir.appendingPathComponent("iCloudSync/state.json")
    }

    /// How `category` syncs this run: joining (its first sync here; a partly joined one's values that joined are planned
    /// apart: `ICloudSyncEngine.planCommandsApart`), rejoining (synced before and stopped), or normal.
    func mode(of category: ICloudSync.Category) -> ICloudSync.Mode {
        guard joined.contains(category) else { return .joining }
        return paused.contains(category) ? .rejoining : .normal
    }

    /// A run that could read iCloud: the categories `done` joined (or rejoined); the jargon category waiting for its list
    /// (`waiting`) partly joined, its custom commands synced.
    mutating func settleJoins(_ done: Set<ICloudSync.Category>, waiting: Set<ICloudSync.Category>) {
        joined.formUnion(done)
        paused.subtract(done)
        partlyJoined = partlyJoined.union(waiting.intersection([.jargon]).subtracting(joined)).subtracting(done)
    }
}
