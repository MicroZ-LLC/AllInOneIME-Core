import Foundation

extension ICloudSync {
    public struct Entry: Equatable, Sendable {
        public var value: AIConfig.JSONValue?
        public var stamp: Stamp
        public var base: Stamp?
        public var itemTimes: [String: Date]?
        public var removals: [String: Date]?
        public var orderModified: Date?
        public var untimedModified: Date?
        public var arrivals: [String: Date]?
        public var parents: [Stamp]?

        public init(value: AIConfig.JSONValue?, stamp: Stamp, base: Stamp? = nil, itemTimes: [String: Date]? = nil) {
            self.value = value
            self.stamp = stamp
            self.base = base
            self.itemTimes = itemTimes
        }

        public var isTombstone: Bool { value == nil }

        func provisional(on mac: String) -> Entry {
            Entry(value: value, stamp: .joining(mac), base: stamp)
        }

        public static func == (a: Entry, b: Entry) -> Bool { a.value == b.value && a.stamp == b.stamp }

        var latestTime: Date { stamp.isJoining ? base?.modified ?? stamp.modified : stamp.modified }

        public func time(of id: String) -> Date {
            let cap = latestTime
            return min(itemTimes?[id] ?? untimedModified ?? cap, cap)
        }

        var line: [Stamp] { Array(([stamp] + (parents ?? [])).prefix(Self.keptParents)) }

        private static let keptParents = 16

        func with(value: AIConfig.JSONValue?) -> Entry {
            var entry = self
            entry.value = value
            return entry
        }

        public var json: AIConfig.JSONValue {
            var fields: [String: AIConfig.JSONValue] = ["modified": .string(ICloudSync.dateText(stamp.modified)), "by": .string(stamp.by)]
            if let value { fields["value"] = value } else { fields["deleted"] = .bool(true) }
            if let base { fields["base"] = Self.json(base) }
            if let parents, !parents.isEmpty { fields["parents"] = .array(parents.map(Self.json)) }
            if let itemTimes { fields["itemsModified"] = Self.dates(itemTimes) }
            if let removals { fields["removals"] = Self.dates(removals) }
            if let arrivals, !arrivals.isEmpty { fields["arrivals"] = Self.dates(arrivals) }
            if let orderModified { fields["orderModified"] = .string(ICloudSync.dateText(orderModified)) }
            if let untimedModified { fields["untimedModified"] = .string(ICloudSync.dateText(untimedModified)) }
            return .object(fields)
        }

        private static func json(_ stamp: Stamp) -> AIConfig.JSONValue {
            .object(["modified": .string(ICloudSync.dateText(stamp.modified)), "by": .string(stamp.by)])
        }

        private static func dates(_ times: [String: Date]) -> AIConfig.JSONValue {
            .object(times.mapValues { .string(ICloudSync.dateText($0)) })
        }

        private static func dates(in value: AIConfig.JSONValue?) -> [String: Date]? {
            guard case let .object(times)? = value else { return nil }
            return times.compactMapValues { if case let .string(text) = $0 { ICloudSync.date(text) } else { nil } }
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
            itemTimes = Self.dates(in: fields["itemsModified"])
            removals = Self.dates(in: fields["removals"])
            arrivals = Self.dates(in: fields["arrivals"])
            if case let .array(stamps)? = fields["parents"] {
                parents = stamps.compactMap { if case let .object(fields) = $0 { Self.stamp(fields) } else { nil } }
            }
            if case let .string(text)? = fields["orderModified"] { orderModified = ICloudSync.date(text) }
            if case let .string(text)? = fields["untimedModified"] { untimedModified = ICloudSync.date(text) }
        }

        private static func stamp(_ fields: [String: AIConfig.JSONValue]) -> Stamp? {
            guard case let .string(modified)? = fields["modified"], let date = ICloudSync.date(modified),
                  case let .string(by)? = fields["by"], !by.isEmpty else { return nil }
            return Stamp(modified: date, by: by)
        }
    }
}
