import Foundation

extension ICloudSync {
    public struct Entry: Equatable, Sendable {
        public var value: AIConfig.JSONValue?
        public var stamp: Stamp
        public var base: Stamp?
        public var itemTimes: [String: Date]?
        public var seen: [String: Date]?
        public var removed: [String: Date]?

        public init(value: AIConfig.JSONValue?, stamp: Stamp, base: Stamp? = nil, itemTimes: [String: Date]? = nil) {
            self.value = value
            self.stamp = stamp
            self.base = base
            self.itemTimes = itemTimes
        }

        public var isTombstone: Bool { value == nil }

        public static func == (a: Entry, b: Entry) -> Bool { a.value == b.value && a.stamp == b.stamp }

        public func time(of id: String) -> Date {
            let cap = stamp.isJoining ? base?.modified ?? stamp.modified : stamp.modified
            return min(itemTimes?[id] ?? cap, cap)
        }

        func with(value: AIConfig.JSONValue?) -> Entry {
            var entry = self
            entry.value = value
            return entry
        }

        public var json: AIConfig.JSONValue {
            var fields: [String: AIConfig.JSONValue] = ["modified": .string(ICloudSync.dateText(stamp.modified)), "by": .string(stamp.by)]
            if let value { fields["value"] = value } else { fields["deleted"] = .bool(true) }
            if let base { fields["base"] = .object(["modified": .string(ICloudSync.dateText(base.modified)), "by": .string(base.by)]) }
            if let seen { fields["seen"] = .object(seen.mapValues { .string(ICloudSync.dateText($0)) }) }
            if let itemTimes { fields["itemsModified"] = .object(itemTimes.mapValues { .string(ICloudSync.dateText($0)) }) }
            return .object(fields)
        }

        var stateJSON: AIConfig.JSONValue {
            guard case var .object(fields) = json, let removed, !removed.isEmpty else { return json }
            fields["removedModified"] = .object(removed.mapValues { .string(ICloudSync.dateText($0)) })
            return .object(fields)
        }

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
