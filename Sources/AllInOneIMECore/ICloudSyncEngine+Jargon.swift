import Foundation

extension ICloudSyncEngine {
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

    static let jargonChecks = 10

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

    private func leaveJargonOut(_ plan: inout ICloudSync.Plan, state: ICloudSync.State, waiting: inout Set<ICloudSync.Category>,
                                out: inout Data?) -> Bool {
        waiting.insert(.jargon)
        Self.keepJargonRecord(true, in: &plan, as: state.entries[ICloudSync.jargonKey])
        out = nil
        return false
    }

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
    var synced: Set<ICloudSync.Category> {
        entries[ICloudSync.commandsKey] != nil ? joined.union([.jargon]) : joined
    }

    mutating func unpause(_ done: Set<ICloudSync.Category>, of categories: Set<ICloudSync.Category>) {
        paused.subtract(done)
        if categories.contains(.jargon), !joined.contains(.jargon) { paused.remove(.jargon) }
    }
}
