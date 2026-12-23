import Foundation
@testable import AllInOneIMECore

final class OlderJargonMac078 {
    typealias Entry = ICloudSync.Entry
    typealias Stamp = ICloudSync.Stamp

    struct Outcome: Equatable {
        var uploaded = false, changed = false, waiting = false
    }

    private struct Plan {
        var entry: Entry?, incoming: Entry?, outgoing: Entry?, merges: Entry?, kept: Entry?
        var provisional = false

        mutating func take(_ theirs: Entry, over value: AIConfig.JSONValue?, keeping: Entry?) {
            entry = theirs
            guard theirs.value != value else { return }
            (incoming, kept) = (theirs, keeping)
        }

        mutating func put(_ mine: Entry) { (entry, outgoing) = (mine, mine) }

        mutating func merge(_ theirs: Entry, keeping: Entry?, provisional: Bool) {
            (merges, kept, self.provisional) = (theirs, keeping, provisional)
        }
    }

    let id: String
    let file: URL
    var folder: ICloudSyncFolder
    var isOn = true
    private(set) var record: Entry?
    private(set) var hasJoined = false
    private(set) var isPaused = false

    init(id: String, file: URL, folder: ICloudSyncFolder) {
        (self.id, self.file, self.folder) = (id, file, folder)
    }

    private static func asRead(_ entry: Entry) -> Entry { Entry(value: entry.value, stamp: entry.stamp, base: entry.base) }

    private func real(_ entry: Entry, _ now: Date) -> Entry {
        entry.stamp.isJoining ? Entry(value: entry.value, stamp: Stamp(modified: now, by: id)) : entry
    }

    private func plan(_ value: AIConfig.JSONValue?, _ theirs: Entry?, now: Date, changedAt: Date?) -> Plan {
        if !hasJoined { return joining(value, theirs) }
        return isPaused ? rejoining(value, theirs, now) : normal(value, theirs, now, changedAt)
    }

    private func joining(_ value: AIConfig.JSONValue?, _ theirs: Entry?) -> Plan {
        var plan = Plan()
        let mine = value.map { Entry(value: $0, stamp: .joining(id)) }
        if let theirs {
            if let value, theirs.value != nil, value != theirs.value {
                plan.merge(theirs, keeping: mine, provisional: true)
            } else {
                plan.take(theirs, over: value, keeping: mine)
            }
        } else if let mine {
            plan.outgoing = mine
            plan.entry = Entry(value: mine.value, stamp: mine.stamp, base: mine.stamp)
        }
        return plan
    }

    private func rejoining(_ value: AIConfig.JSONValue?, _ theirs: Entry?, _ now: Date) -> Plan {
        var plan = Plan()
        let changedHere = value != nil && record?.value != value
        let filler = theirs.map { $0.stamp.isJoining && $0.stamp.by != id && record != nil && $0.stamp != record?.stamp } ?? false
        let changedThere = theirs.map { $0.stamp != record?.stamp } ?? false && !filler
        let held = value.map { Entry(value: $0, stamp: record?.stamp ?? .joining(id)) }
        if changedHere, let theirs, theirs.value != nil, value != theirs.value {
            plan.merge(theirs, keeping: held, provisional: false)
        } else if let theirs, changedThere {
            plan.take(theirs, over: value, keeping: held ?? record)
        } else if changedHere {
            plan.put(Entry(value: value, stamp: Stamp(modified: now, by: id), base: record.map { $0.base ?? $0.stamp }))
        } else if let record {
            plan.entry = theirs == nil || filler ? real(record, now) : record
            if theirs == nil || filler, plan.entry != theirs { plan.outgoing = plan.entry }
        }
        return plan
    }

    private func normal(_ value: AIConfig.JSONValue?, _ theirs: Entry?, _ now: Date, _ changedAt: Date?) -> Plan {
        var plan = Plan()
        let mine = changedEntry(value, now, changedAt)
        guard let theirs else {
            if let mine { plan.put(real(mine, now)) }
            return plan
        }
        if let record, record.stamp.isJoining, record.stamp.by == id, theirs.stamp.by != id, theirs.stamp != record.stamp,
           let value, theirs.value != nil, value != theirs.value, theirs.base == nil || theirs.base != record.base {
            plan.merge(theirs, keeping: mine, provisional: true)
        } else if let mine, let record, theirs.stamp.isJoining, theirs.stamp != record.stamp {
            plan.entry = real(mine, now)
            if plan.entry != theirs { plan.outgoing = plan.entry }
        } else if let mine, mine.stamp >= theirs.stamp {
            plan.entry = mine
            if mine.stamp > theirs.stamp { plan.outgoing = mine }
        } else {
            plan.take(theirs, over: value, keeping: mine)
        }
        return plan
    }

    private func changedEntry(_ value: AIConfig.JSONValue?, _ now: Date, _ changedAt: Date?) -> Entry? {
        let saved = min(changedAt ?? now, now)
        guard let record else { return value.map { Entry(value: $0, stamp: Stamp(modified: saved, by: id)) } }
        guard value != nil, record.value != value else { return record }
        let at = max(saved, record.stamp.modified.addingTimeInterval(0.001))
        return Entry(value: value, stamp: Stamp(modified: at, by: id), base: record.base ?? record.stamp)
    }

    @discardableResult
    func run(at now: Date) throws -> Outcome {
        var outcome = Outcome()
        guard isOn else {
            if hasJoined { isPaused = true }
            return outcome
        }
        var remote = ICloudSync.RemoteSettings()
        if case let .data(data) = try folder.read(ICloudSync.settingsFile) { remote = try .parse(data) }
        let key = ICloudSync.jargonKey, name = ICloudSync.jargonFile
        let mine = try? Data(contentsOf: file), value = mine.map(ICloudSync.fileValue)
        let theirs = remote.entries[key].map(Self.asRead)
        var plan = plan(value, theirs, now: now, changedAt: ICloudSyncEngine.modificationDate(file))
        var out: Data?
        let icloud = try folder.read(name)
        if let entry = plan.incoming ?? plan.merges {
            if case let .data(data) = icloud, ICloudSync.fileValue(data) == entry.value {
                var list = data
                if plan.merges != nil, let mine {
                    list = Data(ICloudSync.mergedJargon(String(decoding: data, as: UTF8.self), String(decoding: mine, as: UTF8.self)).utf8)
                    let merged = Entry(value: ICloudSync.fileValue(list), stamp: Stamp(modified: now, by: id))
                    plan.entry = list == data ? entry : plan.provisional
                        ? Entry(value: merged.value, stamp: .joining(id), base: merged.stamp) : merged
                    if list != data { (plan.outgoing, out) = (merged, list) }
                }
                if list != mine {
                    try list.write(to: file, options: .atomic)
                    outcome.changed = true
                }
            } else {
                outcome.waiting = true
                (plan.entry, plan.outgoing) = (plan.kept ?? record, nil)
            }
        } else if let entry = plan.outgoing {
            if let mine, ICloudSync.fileValue(mine) == entry.value { out = mine } else { plan.outgoing = nil }
        } else if let theirs, let mine, value == theirs.value, case let .data(data) = icloud, ICloudSync.fileValue(data) != theirs.value {
            try folder.write(name, mine)
        }
        if let entry = plan.outgoing {
            if let out { try folder.write(name, out) }
            try folder.write(ICloudSync.settingsFile, remote.patched(with: [key: entry]))
            outcome.uploaded = true
        }
        record = plan.entry.flatMap { Entry(json: $0.json) }
        if !outcome.waiting { (hasJoined, isPaused) = (true, false) }
        return outcome
    }
}
