import Foundation

/// An item removed on this Mac while sync was off (or iCloud couldn't be reached) and when: a rejoin's merge lets that
/// removal win over another Mac's edit of the item only when the removal is the newer. Only in this Mac's own record
/// (`State.pending`, `Entry.removed`): `settings.json` has no tombstones for the items of a list, so a word hidden and
/// then shown again leaves nothing behind in iCloud.
extension ICloudSync {
    /// The items of `record`'s list `key` that `value` lacks (a list whose items have times, `itemTimedKeys`), each as old
    /// as `waited` (the change as an earlier run found it, `State.pending`) notes it, else as `at` (when this run found it
    /// gone: the config file's date). Without `at` only the removals `waited` noted, which `value` still lacks. Nil: none.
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

    /// `merged` (a list merge of `key`, `listMerge`) without the items this Mac removed (`mine`, `Entry.removed`) after
    /// iCloud's last edit of them (`theirs`, `Entry.time(of:)`): a removal newer than the edit wins, as an edit newer than
    /// the removal does. A removal with no time noted, or older than the edit, leaves the item (an edit is never lost to
    /// a removal that can't be told to be newer).
    static func droppingRemoved(_ merged: AIConfig.JSONValue, key: String, mine: Entry, theirs: Entry) -> AIConfig.JSONValue {
        guard let removed = mine.removed, let itemKey = listItemKey(key), case let .array(items) = merged else { return merged }
        return .array(items.filter { item in
            guard let id = itemKey(item), let removedAt = removed[id] else { return true }
            return removedAt <= theirs.time(of: id)
        })
    }
}
