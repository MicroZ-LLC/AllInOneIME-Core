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
    /// join merge is still provisional takes an entry of that base as made after seeing its merge: newer, it wins as any
    /// change does, rather than being merged again (which would bring back what was deleted on top of it). In this
    /// Mac's own record, a provisional merge's (or a first join's) `base` is that stamp, and a value received keeps the
    /// base it came with. A merge's result has none: each merge starts anew. A version that doesn't know `base` (0.6.4)
    /// ignores it, and drops it when it writes the entry: the Mac then merges again, as it did before (a delete made on
    /// top of a provisional merge comes back once; made again, it sticks). Two entries are the same whatever their `base`.
    public struct Entry: Equatable, Sendable {
        public var value: AIConfig.JSONValue?
        public var stamp: Stamp
        public var base: Stamp?

        public init(value: AIConfig.JSONValue?, stamp: Stamp, base: Stamp? = nil) {
            self.value = value
            self.stamp = stamp
            self.base = base
        }

        public var isTombstone: Bool { value == nil }

        public static func == (a: Entry, b: Entry) -> Bool { a.value == b.value && a.stamp == b.stamp }

        /// As `settings.json` holds it.
        public var json: AIConfig.JSONValue {
            var fields: [String: AIConfig.JSONValue] = ["modified": .string(ICloudSync.dateText(stamp.modified)), "by": .string(stamp.by)]
            if let value { fields["value"] = value } else { fields["deleted"] = .bool(true) }
            if let base { fields["base"] = .object(["modified": .string(ICloudSync.dateText(base.modified)), "by": .string(base.by)]) }
            return .object(fields)
        }

        /// An entry of `settings.json`; nil when it isn't one (no stamp, a value and a tombstone at once …). A `base`
        /// that isn't a stamp is left out.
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
        }

        private static func stamp(_ fields: [String: AIConfig.JSONValue]) -> Stamp? {
            guard case let .string(modified)? = fields["modified"], let date = ICloudSync.date(modified),
                  case let .string(by)? = fields["by"], !by.isEmpty else { return nil }
            return Stamp(modified: date, by: by)
        }
    }
}
