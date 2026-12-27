import Foundation

extension ICloudSync {
    static func mode(
        of key: String, _ categoryMode: Mode, record: Entry?, value: AIConfig.JSONValue?, theirs: Entry?,
        defaults: [String: AIConfig.JSONValue]
    ) -> Mode {
        if categoryMode != .joining, record == nil, let value, let unset = defaults[key],
            value == unset || mergedOnJoin.contains(key) && theirs != nil
        {
            return .joining
        }
        return categoryMode
    }

    static func localEntry(
        _ key: String, _ value: AIConfig.JSONValue?, record: Entry?, absent: Bool, mac: String, now: Date,
        changedAt: Date?, added: Set<String> = []
    ) -> Entry? {
        guard let record else {
            return value.map { change(key, $0, stamp: Stamp(modified: min(changedAt ?? now, now), by: mac), on: nil) }
        }
        if record.value == value || absent { return record }
        let at = max(min(changedAt ?? now, now), record.stamp.modified.addingTimeInterval(0.001))
        return change(key, value, stamp: Stamp(modified: at, by: mac), on: record, added: added)
    }

    static func changedLists(
        _ local: [String: AIConfig.JSONValue], known: [String: Entry], mac: String, now: Date,
        changedAt: Date?
    ) -> [String: Entry] {
        let added = addedWords(local, known)
        return itemTimedKeys.reduce(into: [:]) { out, key in
            guard let value = local[key], let record = known[key], record.value != value else { return }
            out[key] = localEntry(key, value, record: record, absent: false, mac: mac, now: now, changedAt: changedAt, added: added)
        }
    }

    static func realEntry(_ entry: Entry, unset: AIConfig.JSONValue?, mac: String, now: Date) -> Entry {
        guard entry.stamp.isJoining, entry.value != unset else { return entry }
        var real = entry
        (real.stamp, real.base) = (Stamp(modified: now, by: mac), nil)
        return real
    }

    static func addedWords(_ local: [String: AIConfig.JSONValue], _ entries: [String: Entry]?...) -> Set<String> {
        let words = (local[addedEnglishWordsKey]?.strings ?? []) + entries.flatMap { $0?[addedEnglishWordsKey]?.value?.strings ?? [] }
        return Set(words.map(EnglishWords.key))
    }

    struct ListInput {
        let key: String
        let value: AIConfig.JSONValue?
        let record: Entry?
        let theirs: Entry?
        let online: Bool
        let mode: Mode
        let unset: AIConfig.JSONValue?
        let added: Set<String>
        let refused: Stamp?
        let mac: String
        let now: Date
        let changedAt: Date?

        var mine: Entry? {
            if record == nil, mode != .normal { return value.map { ICloudSync.joiningList(key, $0, mac: mac) } }
            return ICloudSync.localEntry(key, value, record: record, absent: false, mac: mac, now: now, changedAt: changedAt, added: added)
        }
    }

    static func planList(_ input: ListInput, into plan: inout Plan) {
        let key = input.key, mine = input.mine
        guard input.online else {
            if input.record != nil || input.mode == .normal { plan.entries[key] = mine }
            return
        }
        guard let theirs = input.theirs else {
            if let mine { putList(mine, input, into: &plan) }
            return
        }
        guard let mine else { return plan.take(key, theirs, keeping: nil, over: input.value) }
        let canMerge = (mergedOnJoin.contains(key) || !theirs.stamp.isJoining) && problem(key, theirs.value, environment: .init()) == nil
        if mine == input.record, input.refused == theirs.stamp, canMerge {
            mergePlan(mine, theirs, input, into: &plan)
        } else if mine == input.record, input.refused == theirs.stamp {
            (plan.entries[key], plan.incoming[key], plan.kept[key]) = (mine, theirs, mine)
        } else if mine == input.record, mine.stamp == theirs.stamp {
            plan.entries[key] = mine
        } else if !mergedOnJoin.contains(key), theirs.stamp.isJoining, theirs.stamp != input.record?.stamp {
            if realEntry(mine, unset: input.unset, mac: input.mac, now: input.now).stamp.isJoining {
                plan.take(key, theirs, keeping: mine, over: input.value)
            } else {
                putList(mine, input, into: &plan)
            }
        } else {
            mergePlan(mine, theirs, input, into: &plan)
        }
    }

    private static func putList(_ mine: Entry, _ input: ListInput, into plan: inout Plan) {
        let real = input.mode == .joining ? mine : realEntry(mine, unset: input.unset, mac: input.mac, now: input.now)
        let entry = arriving(uploadable(real, now: input.now), input.key, over: input.theirs)
        if entry != input.theirs { plan.outgoing[input.key] = entry }
        plan.entries[input.key] = entry
        if entry.stamp.isJoining, mergedOnJoin.contains(input.key) { plan.entries[input.key]?.base = entry.stamp }
    }

    private static func mergePlan(_ mine: Entry, _ theirs: Entry, _ input: ListInput, into plan: inout Plan) {
        let key = input.key
        guard problem(key, theirs.value, environment: .init()) == nil else {
            let unseen =
                theirs.value.map { value in
                    guard case .array = value, let record = input.record else { return false }
                    return theirs.stamp >= record.stamp && mine.value != record.value
                } ?? false
            if mine.stamp > theirs.stamp, !unseen { return putList(mine, input, into: &plan) }
            return plan.take(key, theirs, keeping: mine, over: input.value)
        }
        if isBehind(theirs, input.record) { return putList(mine, input, into: &plan) }
        let other = timingOlderChanges(theirs, on: input.record, key: key)
        var merged = mergedList(
            key, mine: mine, theirs: other, joins: input.record == nil && mine.stamp.isJoining, added: input.added, mac: input.mac,
            now: input.now)
        let same = sameList(key, merged, other, now: input.now)
        if key == commandsKey, mine.stamp.isJoining {
            plan.replaced = replacedNames(input.value, by: same ? theirs.value : merged.value)
        }
        if same { return plan.take(key, other, keeping: mine, over: input.value) }
        if theirs.removals == nil, merged.value == theirs.value, merged.latestEvent <= theirs.stamp.modified {
            (merged.stamp, merged.base) = (theirs.stamp, theirs.base)
            if merged.removals?.isEmpty == true { merged.removals = nil }
            return plan.take(key, merged, keeping: mine, over: input.value)
        }
        if mine.stamp > theirs.stamp, sameList(key, merged, mine, now: input.now) {
            (merged.stamp, merged.base) = (mine.stamp, mine.base)
        } else {
            merged.base = listBase(key, input.record)
        }
        merged = arriving(merged, key, over: other)
        if merged.value == input.value {
            (plan.entries[key], plan.outgoing[key]) = (merged, merged)
        } else {
            (plan.merges[key], plan.kept[key], plan.listMerged[key]) = (theirs, mine, merged)
        }
    }
}

extension ICloudSync.Plan {
    mutating func put(_ key: String, _ entry: ICloudSync.Entry) {
        (entries[key], outgoing[key]) = (entry, entry)
    }

    mutating func take(
        _ key: String, _ theirs: ICloudSync.Entry, keeping: ICloudSync.Entry?, over value: AIConfig.JSONValue?,
        absent: Bool = false
    ) {
        entries[key] = theirs
        if theirs.value != value, !(theirs.value == nil && absent) {
            incoming[key] = theirs
            kept[key] = keeping
        }
    }
}
