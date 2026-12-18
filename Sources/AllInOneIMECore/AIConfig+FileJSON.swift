import Foundation

// config.json's values as the file has them, for writing back exactly what a writer didn't change (`patchingFile`).
// `AIConfig.JSONValue` keeps a number as a Double, which rounds an integer beyond 2^53 (9007199254740993 reads as
// 9007199254740992): written back from one, an object a writer changes one field of would round every such integer in
// it, a later version's or another app's too. Here an integer keeps its digits; a writer still sees and changes
// `JSONValue`s, and what it left as the file has it is written with the file's own value (`written(_:over:)`).

extension AIConfig {
    /// A JSON value as config.json holds it: as `JSONValue`, and an integer with its digits.
    indirect enum FileJSON: Equatable, Sendable {
        case null
        case bool(Bool)
        /// `digits`: the integer the file wrote (any size the reader keeps whole), else nil (a fraction, an exponent).
        case number(Double, digits: String?)
        case string(String)
        case array([FileJSON])
        case object([String: FileJSON])

        /// As a writer sees it (an integer as a Double).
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

        /// What a writer made (no digits of its own: written as `JSONValue` is).
        init(_ value: JSONValue) {
            switch value {
            case .null: self = .null
            case let .bool(on): self = .bool(on)
            case let .number(number): self = .number(number, digits: nil)
            case let .string(text): self = .string(text)
            case let .array(items): self = .array(items.map(FileJSON.init))
            case let .object(fields): self = .object(fields.mapValues(FileJSON.init))
            }
        }

        /// A value `JSONSerialization` made from the file; nil as `JSONValue.init?(_:)` (anything else, or nested deeper
        /// than `OutsideJSON.maximumDepth`).
        init?(_ any: Any) {
            guard let value = Self.make(any, depth: 1) else { return nil }
            self = value
        }

        private static func make(_ any: Any, depth: Int) -> Self? {
            switch any {
            case is NSNull: return .null
            case let number as NSNumber:
                if number.isBoolean { return .bool(number.boolValue) }
                // The reader keeps an integer whole (as an Int64 or a UInt64): its text is then its digits.
                let text = number.stringValue, body = text.hasPrefix("-") ? text.dropFirst() : Substring(text)
                let whole = !body.isEmpty && body.allSatisfy { ("0"..."9").contains($0) }
                return .number(number.doubleValue, digits: whole ? text : nil)
            case let string as String: return .string(string)
            case let array as [Any]:
                guard depth <= OutsideJSON.maximumDepth else { return nil }
                var items: [Self] = []
                for item in array {
                    guard let value = make(item, depth: depth + 1) else { return nil }
                    items.append(value)
                }
                return .array(items)
            case let object as [String: Any]:
                guard depth <= OutsideJSON.maximumDepth else { return nil }
                var fields: [String: Self] = [:]
                for (key, item) in object {
                    guard let value = make(item, depth: depth + 1) else { return nil }
                    fields[key] = value
                }
                return .object(fields)
            default: return nil
            }
        }

        /// `value`, what a writer made of `file` (the file's value, as it read it), with the file's own value wherever the
        /// writer left it as it was, at every depth: an object's fields one by one, a list's items each with the one of
        /// the file it is (`paired`). What it changed or added is the writer's. It reads as `value` does, and an integer
        /// the writer didn't touch keeps its digits.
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

        /// For each of `items` (a list as a writer left it), the index in `had` (the file's list) of the item it is: one
        /// equal to it, at the same place first; else, for an object, the one left with the most fields equal to its own
        /// (the item it changed). Each of `had` is paired at most once; nil: a new item.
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
    /// As `JSONValue` writes it; an integer of the file with its digits.
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(value): try c.encode(value)
        case let .number(value, digits):
            if let digits, let whole = Int64(digits) {
                try c.encode(whole)
            } else if let digits, let whole = UInt64(digits) {
                try c.encode(whole)
            } else if let digits, let whole = Decimal(string: digits), whole.description == digits {
                try c.encode(whole)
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
    /// The config file at `url` as a JSON object, `change` made to its top-level keys, and written back with only the
    /// keys that changed rewritten (`JSONFileText.patched`): every other key keeps its text as it was. Inside a key that
    /// changed, what `change` left as it was keeps the file's value (`FileJSON.written`): an integer beyond 2^53 isn't
    /// rounded, wherever it is. Throws when it isn't a JSON object, or one that can't be changed in place (nothing is
    /// written then). Under `fileLock`.
    public static func patchingFile(at url: URL, _ change: (inout [String: JSONValue]) throws -> Void) throws {
        fileLock.lock(); defer { fileLock.unlock() }
        let data = try Data(contentsOf: url)
        guard case let .object(exact)? = (try? OutsideJSON.object(with: data)).flatMap(FileJSON.init) else {
            throw ConfigError.malformed(path: url.path, detail: "not a JSON object")
        }
        var file = exact.mapValues(\.lossy)
        let before = file
        try change(&file)
        let changed = Set(before.keys).union(file.keys).filter { before[$0] != file[$0] }
        guard !changed.isEmpty else { return }
        let values = changed.reduce(into: [String: FileJSON]()) { out, key in out[key] = file[key].map { FileJSON.written($0, over: exact[key]) } }
        // Text it can't patch in place (it parses, but not as expected): left as it is. Written whole it would lose the
        // order and the layout of the keys it didn't change, and a change is never worth that.
        // A UTF-16 file is patched as its text and written as UTF-8 (`JSONFileText.text`).
        guard let original = JSONFileText.text(of: data), let text = JSONFileText.patched(original, writing: values, keys: changed) else {
            throw ConfigError.malformed(path: url.path, detail: "can't be changed in place")
        }
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
