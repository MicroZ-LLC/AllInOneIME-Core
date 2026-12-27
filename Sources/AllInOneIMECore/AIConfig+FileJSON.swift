import Foundation

extension AIConfig {
    indirect enum FileJSON: Equatable, Sendable {
        case null
        case bool(Bool)
        case number(Double, text: String?)
        case string(String)
        case array([FileJSON])
        case object([String: FileJSON])

        var lossy: JSONValue {
            switch self {
            case .null: return .null
            case let .bool(value): return .bool(value)
            case let .number(value, _): return .number(value)
            case let .string(value): return .string(value)
            case let .array(items): return .array(items.map(\.lossy))
            case let .object(fields): return .object(fields.mapValues(\.lossy))
            }
        }

        init(_ value: JSONValue) {
            switch value {
            case .null: self = .null
            case let .bool(on): self = .bool(on)
            case let .number(number): self = .number(number, text: nil)
            case let .string(text): self = .string(text)
            case let .array(items): self = .array(items.map(FileJSON.init))
            case let .object(fields): self = .object(fields.mapValues(FileJSON.init))
            }
        }

        init?(_ any: Any, numbers: [[String]: String]) {
            guard let value = Self.make(any, at: [], numbers) else { return nil }
            self = value
        }

        private static func make(_ any: Any, at path: [String], _ numbers: [[String]: String]) -> Self? {
            switch any {
            case is NSNull: return .null
            case let number as NSNumber:
                if number.isBoolean { return .bool(number.boolValue) }
                return .number(number.doubleValue, text: numbers[path])
            case let string as String: return .string(string)
            case let array as [Any]:
                guard path.count < OutsideJSON.maximumDepth else { return nil }
                var items: [Self] = []
                for (index, item) in array.enumerated() {
                    guard let value = make(item, at: path + ["[\(index)]"], numbers) else { return nil }
                    items.append(value)
                }
                return .array(items)
            case let object as [String: Any]:
                guard path.count < OutsideJSON.maximumDepth else { return nil }
                var fields: [String: Self] = [:]
                for (key, item) in object {
                    guard let value = make(item, at: path + [key], numbers) else { return nil }
                    fields[key] = value
                }
                return .object(fields)
            default: return nil
            }
        }

        static func written(_ value: JSONValue, over file: FileJSON?) -> FileJSON {
            guard let file else { return FileJSON(value) }
            if file.lossy == value { return file }
            switch (value, file) {
            case let (.object(fields), .object(had)):
                return .object(fields.reduce(into: [:]) { out, field in out[field.key] = written(field.value, over: had[field.key]) })
            case let (.array(items), .array(had)):
                let pairs = paired(items, had.map(\.lossy))
                return .array(items.indices.map { written(items[$0], over: pairs[$0].map { had[$0] }) })
            default:
                return FileJSON(value)
            }
        }

        static func paired(_ items: [JSONValue], _ had: [JSONValue]) -> [Int?] {
            var left = Dictionary(grouping: had.indices, by: { had[$0] })
            var pairs = [Int?](repeating: nil, count: items.count)
            for (i, item) in items.enumerated() {
                guard let free = left[item], let j = free.contains(i) ? i : free.first else { continue }
                left[item] = free.filter { $0 != j }
                pairs[i] = j
            }
            var used = Set(pairs.compactMap { $0 })
            for (i, item) in items.enumerated() where pairs[i] == nil {
                guard case let .object(fields) = item else { continue }
                let shared = had.indices.filter { !used.contains($0) }.map { j -> (index: Int, equal: Int) in
                    guard case let .object(other) = had[j] else { return (j, 0) }
                    return (j, fields.filter { other[$0.key] == $0.value }.count)
                }
                guard let best = shared.max(by: { $0.equal < $1.equal }), best.equal > 0 else { continue }
                pairs[i] = best.index
                used.insert(best.index)
            }
            return pairs
        }
    }
}

extension AIConfig.FileJSON: Encodable {
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(value): try c.encode(value)
        case let .number(value, text):
            if let text, let whole = Int64(text) {
                try c.encode(whole)
            } else if let text, let whole = UInt64(text) {
                try c.encode(whole)
            } else if let text, let exact = Decimal(string: text), exact.description == text {
                try c.encode(exact)
            } else {
                try AIConfig.JSONValue.encode(number: value, into: &c)
            }
        case let .string(value): try c.encode(value)
        case let .array(items): try c.encode(items)
        case let .object(fields): try c.encode(fields)
        }
    }
}

extension AIConfig {
    public static func patchingFile(
        at url: URL, readFrom expected: SystemFileOps.LinkTarget? = nil,
        _ change: (inout [String: JSONValue]) throws -> Void
    ) throws {
        fileLock.lock(); defer { fileLock.unlock() }
        let (data, source) = try SystemFileOps.readFollowingLinks(url, as: expected)
        let numbers = JSONFileText.text(of: data).flatMap { JSONFileText.numbers(in: $0) } ?? [:]
        guard case let .object(exact)? = (try? OutsideJSON.object(with: data)).flatMap({ FileJSON($0, numbers: numbers) }) else {
            throw ConfigError.malformed(path: url.path, detail: "not a JSON object")
        }
        var file = exact.mapValues(\.lossy)
        let before = file
        try change(&file)
        let changed = Set(before.keys).union(file.keys).filter { before[$0] != file[$0] }
        guard !changed.isEmpty else { return }
        let values = changed.reduce(into: [String: FileJSON]()) { out, key in
            out[key] = file[key].map { FileJSON.written($0, over: exact[key]) }
        }
        guard let original = JSONFileText.text(of: data), let text = JSONFileText.patched(original, writing: values, keys: changed) else {
            throw ConfigError.malformed(path: url.path, detail: "can't be changed in place")
        }
        try SystemFileOps.writeFollowingLinks(Data(text.utf8), to: url, readFrom: source)
    }
}
