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

    struct JargonRun {
        let sides: ICloudSync.JargonSides
        let read: Data?
        let link: SystemFileOps.LinkTarget
        let url: URL
        var cloud: Data?
        var out: Data?
        var waits = false
        var refused: ICloudSync.State.Rejection?

        var taken: ICloudSync.JargonVersion? {
            guard let cloud, let theirs = sides.theirs else { return nil }
            return ICloudSync.JargonVersion(theirs, text: cloud)
        }

        func merged(_ file: Data, with icloud: Data, of entry: ICloudSync.Entry) -> Data {
            guard let base = sides.versions.first(where: { entry.contains($0.upload) }) else { return ICloudSync.joinedJargon(icloud, file) }
            let list = ICloudSync.jargonMerged(file: file, old: base.text, new: icloud)
            return sides.isUnchangedHere && file == read && ICloudSync.sameJargonLines(list, icloud) ? icloud : list
        }

        func isOwnUploadCutShort(_ entry: ICloudSync.Entry, found: ICloudSyncFolder.Contents?) -> Bool {
            guard entry.stamp.by == sides.mac, !entry.stamp.isJoining, read != nil, let found, found != .placeholder else { return false }
            return !sides.isUnchangedHere || isListOfRecord(found)
        }

        private func isListOfRecord(_ found: ICloudSyncFolder.Contents) -> Bool {
            guard case let .data(data) = found else { return false }
            return ICloudSync.fileValue(data) == sides.record?.value
        }
    }

    func syncJargon(_ run: inout JargonRun, plan: inout ICloudSync.Plan) throws -> Bool {
        let key = ICloudSync.jargonKey
        if let entry = plan.incoming[key] ?? plan.merges[key] {
            let found = try? folder.read(ICloudSync.jargonFile)
            if case let .data(data)? = found, ICloudSync.fileValue(data) == entry.value,
               ICloudSync.problem(key, entry.value, environment: environment) == nil {
                run.cloud = data
                return try takeJargon(data, entry: entry, run: &run, plan: &plan)
            }
            if run.isOwnUploadCutShort(entry, found: found) {
                plan.setJargon(record: run.sides.ownChange, outgoing: run.sides.ownChange)
                run.out = run.read
            } else {
                run.waits = true
                plan.entries[key] = plan.kept[key] ?? run.sides.record
                plan.outgoing[key] = nil
            }
        } else if let entry = plan.outgoing[key] {
            run.out = run.read.flatMap { ICloudSync.fileValue($0) == entry.value ? $0 : nil }
            if run.out == nil { plan.outgoing[key] = nil }
        } else if let entry = run.sides.theirs, let read = run.read, ICloudSync.fileValue(read) == entry.value {
            try repairJargon(read, entry: entry)
        }
        return false
    }

    func upload(_ entries: [String: ICloudSync.Entry], to remote: ICloudSync.RemoteSettings, jargon: Data?) throws {
        let isFirst = try jargon != nil && (remote.entries[ICloudSync.jargonKey] == nil || folder.read(ICloudSync.jargonFile) == .missing)
        if isFirst, let jargon { try folder.write(ICloudSync.jargonFile, jargon) }
        try folder.write(ICloudSync.settingsFile, remote.patched(with: entries))
        if !isFirst, let jargon { try folder.write(ICloudSync.jargonFile, jargon) }
    }

    private func repairJargon(_ read: Data, entry: ICloudSync.Entry) throws {
        guard case let .data(data)? = try? folder.read(ICloudSync.jargonFile), ICloudSync.fileValue(data) != entry.value else { return }
        try folder.write(ICloudSync.jargonFile, read)
    }

    private func takeJargon(_ icloud: Data, entry: ICloudSync.Entry, run: inout JargonRun, plan: inout ICloudSync.Plan) throws -> Bool {
        let key = ICloudSync.jargonKey, merging = plan.merges[key] != nil, planned = plan.entries[key], sides = run.sides
        func record(_ list: Data) {
            guard list != icloud else {
                (plan.entries[key], plan.outgoing[key], run.out) = (merging ? entry : planned, nil, nil)
                return
            }
            let mine = ICloudSync.Entry(value: ICloudSync.fileValue(list), stamp: sides.newStamp(at: sides.now), base: entry.joinedUpload)
            plan.entries[key] = plan.provisional.contains(key) ? mine.provisional(on: sides.mac) : mine
            (plan.outgoing[key], run.out) = (mine, list)
        }
        var list = icloud
        if merging, let read = run.read {
            list = run.merged(read, with: icloud, of: entry)
            record(list)
        }
        var (expected, source) = (run.read, run.link)
        for attempt in 1...Self.jargonChecks {
            beforeJargonCheck(attempt)
            let found: StoreFile.Found<Data>
            do { found = .value(try source.read()) } catch { found = StoreFile.isNoSuchFile(error) ? .missing : .unreadable }
            switch found {
            case .missing where expected == nil, .value where found.value == expected:
                guard list != expected else { return false }
                if list != icloud, list.count > JargonLibrary.maxFileBytes {
                    refuseJargon(entry, run: &run, plan: &plan)
                    return false
                }
                try writeJargon(list, to: run.url, readFrom: source)
                return true
            case .missing:
                (list, expected, source) = (icloud, nil, SystemFileOps.LinkTarget(source.url))
                record(list)
            case let .value(file):
                list = merging ? run.merged(file, with: icloud, of: entry)
                    : ICloudSync.jargonMerged(file: file, old: run.read ?? Data(), new: icloud)
                record(list)
                if list == file { return false }
                expected = file
            case .unreadable, .undecodable:
                StoreFile.log.error("iCloud sync: jargon file not readable before it was replaced; kept as it is, not synced this run")
                leaveJargonOut(&run, plan: &plan)
                return false
            }
        }
        StoreFile.log.error("iCloud sync: jargon file kept changing during the run; kept as it is, synced next run")
        leaveJargonOut(&run, plan: &plan)
        return false
    }

    private func leaveJargonOut(_ run: inout JargonRun, plan: inout ICloudSync.Plan) {
        run.waits = true
        (run.cloud, run.out) = (nil, nil)
        Self.keepJargonRecord(true, in: &plan, as: run.sides.record)
    }

    private func refuseJargon(_ entry: ICloudSync.Entry, run: inout JargonRun, plan: inout ICloudSync.Plan) {
        StoreFile.log.error("iCloud sync: the jargon lists of both Macs are too large together; each stays as it is")
        run.refused = .init(stamp: entry.stamp, problem: .outOfRange)
        (run.cloud, run.out) = (nil, nil)
        Self.keepJargonRecord(true, in: &plan, as: run.sides.record)
    }

    var jargonCopyURL: URL { stateURL.deletingLastPathComponent().appendingPathComponent(ICloudSync.JargonCopy.fileName) }

    func agreedJargon(with record: ICloudSync.Entry?) -> [ICloudSync.JargonVersion] {
        guard let data = try? Data(contentsOf: jargonCopyURL) else { return [] }
        return ICloudSync.JargonCopy(data: data)?.versions(upTo: record) ?? []
    }

    func keepAgreedJargon(_ run: JargonRun, record: ICloudSync.Entry?) {
        guard let record, let text = [run.out, run.read, run.cloud].compactMap({ $0 }).first(where: { ICloudSync.fileValue($0) == record.value })
        else { return }
        let version = ICloudSync.JargonVersion(record, text: text), known = run.sides.versions
        let taken = run.taken.flatMap { $0 == version ? nil : $0 }
        guard taken != nil || known.first != version else { return }
        do {
            try writeJargonCopy(ICloudSync.JargonCopy(versions: [version] + [taken].compactMap { $0 } + known))
        } catch {
            StoreFile.log.error("iCloud sync: the copy of the agreed jargon list couldn't be written; the next merge joins both lists")
        }
    }

    func removeJargonCopy() {
        try? FileManager.default.removeItem(at: jargonCopyURL)
    }

    static func planJoinedCommands(_ plan: inout ICloudSync.Plan, state: ICloudSync.State, categories: Set<ICloudSync.Category>,
                                   local: [String: AIConfig.JSONValue], known: [String: ICloudSync.Entry],
                                   remote: [String: ICloudSync.Entry]?, now: Date, changedAt: Date?) {
        let key = ICloudSync.commandsKey
        guard categories.contains(.jargon), !state.joined.contains(.jargon), known[key] != nil else { return }
        let apart = ICloudSync.plan(local: local.filter { $0.key == key }, known: known.filter { $0.key == key },
                                    remote: remote.map { $0.filter { $0.key == key } }, categories: [.jargon],
                                    modes: [.jargon: state.paused.contains(.jargon) ? .rejoining : .normal], mac: state.macID, now: now, changedAt: { _ in changedAt },
                                    refused: state.rejected.mapValues(\.stamp).filter { $0.key == key })
        (plan.incoming[key], plan.outgoing[key], plan.entries[key]) = (apart.incoming[key], apart.outgoing[key], apart.entries[key])
        (plan.kept[key], plan.merges[key], plan.listMerged[key]) = (apart.kept[key], apart.merges[key], apart.listMerged[key])
        plan.replaced = apart.replaced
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
