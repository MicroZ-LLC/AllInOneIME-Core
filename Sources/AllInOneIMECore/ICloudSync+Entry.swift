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
        public var olderUploads: [String: Date]?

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

        var latestEvent: Date {
            (Array((itemTimes ?? [:]).values) + Array((removals ?? [:]).values) + [orderModified].compactMap { $0 }).max() ?? .distantPast
        }

        var untimedUntil: Date { untimedModified ?? latestTime }

        var replacedUploads: [String: Date] {
            guard removals == nil else { return olderUploads ?? [:] }
            let own = [stamp, base].compactMap { $0 }.filter { !$0.isJoining }
            return own.reduce(into: olderUploads ?? [:]) { $0.merge([$1.by: $1.modified], uniquingKeysWith: max) }
        }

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
            if let olderUploads, !olderUploads.isEmpty { fields["olderUploads"] = Self.dates(olderUploads) }
            if let orderModified { fields["orderModified"] = .string(ICloudSync.dateText(orderModified)) }
            if let untimedModified { fields["untimedModified"] = .string(ICloudSync.dateText(untimedModified)) }
            return .object(fields)
        }

        private static func json(_ stamp: Stamp) -> AIConfig.JSONValue {
            .object(["modified": .string(ICloudSync.dateText(stamp.modified)), "by": .string(stamp.by)])
        }

        private static func dates(_ times: [String: Date]) -> AIConfig.JSONValue {
            var texts: [Date: String] = [:]
            return .object(
                times.mapValues { time in
                    let text = texts[time] ?? ICloudSync.dateText(time)
                    texts[time] = text
                    return .string(text)
                })
        }

        private static func dates(in value: AIConfig.JSONValue?) -> [String: Date]? {
            guard case let .object(times)? = value else { return nil }
            var dates: [String: Date] = [:]
            return times.compactMapValues { value in
                guard case let .string(text) = value, let date = dates[text] ?? ICloudSync.date(text) else { return nil }
                dates[text] = date
                return date
            }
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
            olderUploads = Self.dates(in: fields["olderUploads"])
            if case let .array(stamps)? = fields["parents"] {
                parents = stamps.compactMap { if case let .object(fields) = $0 { Self.stamp(fields) } else { nil } }
            }
            if case let .string(text)? = fields["orderModified"] { orderModified = ICloudSync.date(text) }
            if case let .string(text)? = fields["untimedModified"] { untimedModified = ICloudSync.date(text) }
        }

        private static func stamp(_ fields: [String: AIConfig.JSONValue]) -> Stamp? {
            guard case let .string(modified)? = fields["modified"], let date = ICloudSync.date(modified),
                case let .string(by)? = fields["by"], !by.isEmpty
            else { return nil }
            return Stamp(modified: date, by: by)
        }
    }
}
