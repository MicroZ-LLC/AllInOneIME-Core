import Foundation

extension ICloudSync {
    static func removals(_ key: String, record: Entry?, value: AIConfig.JSONValue?, waited: Entry?, at: Date?) -> [String: Date]? {
        guard itemTimedKeys.contains(key), let itemKey = listItemKey(key), case let .array(was)? = record?.value,
              case let .array(items)? = value else { return nil }
        let kept = Set(items.compactMap(itemKey))
        var out: [String: Date] = [:]
        for id in was.compactMap(itemKey) where !id.isEmpty && !kept.contains(id) {
            if let time = waited?.removed?[id] ?? at { out[id] = time }
        }
        return out.isEmpty ? nil : out
    }

    static func droppingRemoved(_ merged: AIConfig.JSONValue, key: String, mine: Entry, theirs: Entry) -> AIConfig.JSONValue {
        guard let removed = mine.removed, let itemKey = listItemKey(key), case let .array(items) = merged else { return merged }
        return .array(items.filter { item in
            guard let id = itemKey(item), let removedAt = removed[id] else { return true }
            return removedAt <= theirs.time(of: id)
        })
    }
}
