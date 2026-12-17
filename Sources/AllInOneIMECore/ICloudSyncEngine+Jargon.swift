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
