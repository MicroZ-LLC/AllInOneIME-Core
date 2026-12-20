import Foundation

extension ICloudSync {
    static func mode(of key: String, _ categoryMode: Mode, record: Entry?, value: AIConfig.JSONValue?, theirs: Entry?,
                     defaults: [String: AIConfig.JSONValue]) -> Mode {
        if categoryMode != .joining, record == nil, let value, let unset = defaults[key],
           value == unset || mergedOnJoin.contains(key) && theirs != nil {
            return .joining
        }
        if categoryMode == .rejoining, record != nil, listItemKey(key) != nil { return .normal }
        return categoryMode
    }

    static func localEntry(_ key: String, _ value: AIConfig.JSONValue?, record: Entry?, absent: Bool, mac: String, now: Date,
                           changedAt: Date?, waited: Entry? = nil) -> Entry? {
        guard let record else {
            return value.map { change(key, $0, stamp: Stamp(modified: min(changedAt ?? now, now), by: mac), on: nil) }
        }
        if record.value == value || absent { return record }
        let at = max(min(changedAt ?? now, now), record.stamp.modified.addingTimeInterval(0.001))
        return change(key, value, stamp: Stamp(modified: at, by: mac), on: record, waited: waited)
    }

    static func waitingRecord(_ key: String, mine: Entry?, record: Entry?) -> (record: Entry?, pending: Entry?) {
        guard listItemKey(key) != nil, let record else { return (mine, nil) }
        return (record, itemTimedKeys.contains(key) && mine != record ? mine : nil)
    }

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
