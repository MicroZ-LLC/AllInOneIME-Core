import Foundation

extension ICloudSync {
    /// One key: its value as the config file writes it, or nil when it was deleted (a tombstone), and its stamp.
    ///
    /// In `settings.json`: `{ "value": <the value>, "modified": "2026-10-16T18:00:00.000Z", "by": "<Mac id>" }`; a
    /// tombstone (an app's settings removed, `voiceLimitMinutes` back to its default, which the config leaves out) is
    /// `{ "deleted": true, "modified": …, "by": … }`, with no value. An entry with both, or neither, isn't read.
    ///
    /// A collection (`mergedOnJoin`) changed on a Mac also carries `base`, `"base": { "modified": …, "by": … }`: which
    /// merge its value derives from, the stamp that merge went up with (or a first join's, for a list put up as it was
    /// because iCloud had none), carried along every change made on top of it, on any Mac (`changeBase`). A Mac whose
    /// join merge is still provisional takes an entry of that base as made after seeing its merge: as any change, not
    /// merged again as a join's (which would bring back what was deleted on top of it); changed here too, the two
    /// changes merge item by item on that merge (`ICloudSync.listMerge`). In this Mac's own record, a provisional
    /// merge's (or a first join's) `base` is that stamp, and a value received keeps the base it came with. A merge's
    /// result has none: each merge starts anew. A version that doesn't know `base` (0.6.4) ignores it, and drops it when
    /// it writes the entry: the Mac then merges again, as it did before (a delete made on top of a provisional merge
    /// comes back once; made again, it sticks). Two entries are the same whatever their `base`.
    ///
    /// A synced list whose items can be edited (`itemTimedKeys`: the custom commands, the hidden words, the English
    /// words) also carries when each of its items was last changed, `"itemsModified": { "<item>": "<ISO 8601>" }`, by
    /// what tells the item apart (`listItemKey`: a command's name, a word's letters): on an item two Macs changed, the
    /// one changed last wins (`listMerge`), whenever its list was stamped. An item it doesn't name was changed when its
    /// list was (`time(of:)`), so an entry only names the items changed before; this version writes the field even when
    /// it names none (`{}`), so that an entry without it is known for a previous version's. Kept in this Mac's record
    /// too, and carried along every change and merge (`itemTimes`). A version before 0.7.9 ignores the field (it reads
    /// the entry as it always did), and drops it when it writes the entry (or, with a file it can't patch in place,
    /// every entry's): every item of that entry is then as old as its list's stamp, as before 0.7.9, a time a change made
    /// on top of it doesn't carry as the item's own (`ICloudSync.unknownTime`). Two entries are the same whatever their
    /// items' times.
    public struct Entry: Equatable, Sendable {
        public var value: AIConfig.JSONValue?
        public var stamp: Stamp
        public var base: Stamp?
        /// When each item was last changed, by what tells it apart (`ICloudSync.listItemKey`): those changed before the
        /// list's stamp only (`time(of:)`). Nil: none known (an entry of a version before 0.7.9, a join's).
        public var itemTimes: [String: Date]?
        /// For a synced list (`listItemKey`) changed or merged on a Mac: the latest stamp of each Mac (by its random id) in
        /// the line of entries it was made on top of (`ICloudSync.lineage`), `"seen"` in `settings.json`. Another Mac's
        /// entry of the list whose line holds no stamp of this Mac as late as its upload was made without it
        /// (`ICloudSync.overwritten`). Nil: not told (a join's, a version before 0.7.9's), which is never taken for made
        /// without.
        public var seen: [String: Date]?
        /// On a pending change (`State.pending`) of a synced list whose items have times: the items of the record this
        /// Mac removed, each as old as when a run first found it gone (`ICloudSync.removals`), so that a rejoin can tell a
        /// removal newer than another Mac's edit of the item from an older one. This Mac's own note: never in
        /// `settings.json` (`json` leaves it out; `stateJSON` keeps it), where a removal has no time.
        public var removed: [String: Date]?

        public init(value: AIConfig.JSONValue?, stamp: Stamp, base: Stamp? = nil, itemTimes: [String: Date]? = nil) {
            self.value = value
            self.stamp = stamp
            self.base = base
            self.itemTimes = itemTimes
        }

        public var isTombstone: Bool { value == nil }

        public static func == (a: Entry, b: Entry) -> Bool { a.value == b.value && a.stamp == b.stamp }

        /// When the item `id` (what tells it apart, `ICloudSync.listItemKey`) was last changed: its own time, else
        /// (none, or an entry of a version that doesn't know them) its list's stamp's. Never after the list's stamp; for
        /// this Mac's record of its own join merge (a joining stamp, `isProvisional`), the stamp the merge went up with,
        /// its `base`: its items are as old as they went up, not as old as the joining stamp (1970).
        public func time(of id: String) -> Date {
            let cap = stamp.isJoining ? base?.modified ?? stamp.modified : stamp.modified
            return min(itemTimes?[id] ?? cap, cap)
        }

        /// This entry with `value` (the same value as this Mac writes it): its stamps and items' times as they are.
        func with(value: AIConfig.JSONValue?) -> Entry {
            var entry = self
            entry.value = value
            return entry
        }

        /// As `settings.json` holds it.
        public var json: AIConfig.JSONValue {
            var fields: [String: AIConfig.JSONValue] = ["modified": .string(ICloudSync.dateText(stamp.modified)), "by": .string(stamp.by)]
            if let value { fields["value"] = value } else { fields["deleted"] = .bool(true) }
            if let base { fields["base"] = .object(["modified": .string(ICloudSync.dateText(base.modified)), "by": .string(base.by)]) }
            if let seen { fields["seen"] = .object(seen.mapValues { .string(ICloudSync.dateText($0)) }) }
            if let itemTimes { fields["itemsModified"] = .object(itemTimes.mapValues { .string(ICloudSync.dateText($0)) }) }
            return .object(fields)
        }

        /// As this Mac's `state.json` holds a pending change (`State.pending`): `json`, and the removals it notes.
        var stateJSON: AIConfig.JSONValue {
            guard case var .object(fields) = json, let removed, !removed.isEmpty else { return json }
            fields["removedModified"] = .object(removed.mapValues { .string(ICloudSync.dateText($0)) })
            return .object(fields)
        }

        /// An entry of `settings.json`; nil when it isn't one (no stamp, a value and a tombstone at once …). A `base`
        /// that isn't a stamp is left out, and so is an item's time that isn't a date.
        public init?(json: AIConfig.JSONValue) {
            guard case let .object(fields) = json, let stamp = Self.stamp(fields) else { return nil }
            var base: Stamp?
            if case let .object(b)? = fields["base"] { base = Self.stamp(b) }
            let deleted = fields["deleted"] == .bool(true)
            switch (fields["value"], deleted) {
            case (let value?, false): self.init(value: value, stamp: stamp, base: base)
            case (nil, true): self.init(value: nil, stamp: stamp, base: base)
            default: return nil
            }
            // (A single stamp, from a build before this one's, is read as none told.)
            if case let .object(lines)? = fields["seen"] {
                seen = lines.compactMapValues { if case let .string(text) = $0 { ICloudSync.date(text) } else { nil } }
            }
            if case let .object(times)? = fields["itemsModified"] {
                itemTimes = times.compactMapValues { if case let .string(text) = $0 { ICloudSync.date(text) } else { nil } }
            }
            if case let .object(times)? = fields["removedModified"] {
                removed = times.compactMapValues { if case let .string(text) = $0 { ICloudSync.date(text) } else { nil } }
            }
        }

        /// The entries of `json`, an object of them by key (`State`'s record): those it can read; none when it is no object.
        static func all(in json: AIConfig.JSONValue?) -> [String: Entry] {
            guard case let .object(fields)? = json else { return [:] }
            return fields.compactMapValues(Entry.init(json:))
        }

        private static func stamp(_ fields: [String: AIConfig.JSONValue]) -> Stamp? {
            guard case let .string(modified)? = fields["modified"], let date = ICloudSync.date(modified),
                  case let .string(by)? = fields["by"], !by.isEmpty else { return nil }
            return Stamp(modified: date, by: by)
        }
    }
}
