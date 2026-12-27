import Foundation

public indirect enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public subscript(key: String) -> JSONValue? {
        if case let .object(fields) = self { return fields[key] }
        return nil
    }

    public var intValue: Int? {
        if case let .number(n) = self, n == n.rounded(), abs(n) < 9_007_199_254_740_992 { return Int(n) }
        return nil
    }

    public var stringValue: String? {
        if case let .string(s) = self { return s }
        return nil
    }

    public func setting(_ key: String, to value: JSONValue) -> JSONValue {
        guard case var .object(fields) = self else { return self }
        fields[key] = value
        return .object(fields)
    }

    public func removing(_ key: String) -> JSONValue {
        guard case var .object(fields) = self else { return self }
        fields[key] = nil
        return .object(fields)
    }

    public static let any = JSONValue.string("$any")

    public func mismatch(_ actual: JSONValue, at path: String = "") -> String? {
        if self == .any { return nil }
        switch (self, actual) {
        case let (.object(expected), .object(got)):
            for key in Set(expected.keys).union(got.keys).sorted() {
                let at = path.isEmpty ? key : path + "." + key
                guard let e = expected[key] else { return "\(at): not expected" }
                guard let g = got[key] else { return "\(at): missing" }
                if let m = e.mismatch(g, at: at) { return m }
            }
            return nil
        case let (.array(expected), .array(got)):
            guard expected.count == got.count else { return "\(path): \(got.count) elements, expected \(expected.count)" }
            for (i, (e, g)) in zip(expected, got).enumerated() {
                if let m = e.mismatch(g, at: "\(path)[\(i)]") { return m }
            }
            return nil
        default:
            return self == actual ? nil : "\(path.isEmpty ? "frame" : path): \(actual.compact), expected \(compact)"
        }
    }

    public var compact: String {
        guard let data = try? WireJSON.encode(self) else { return "?" }
        return String(decoding: data, as: UTF8.self)
    }

    public init(parsing text: String) throws {
        self = try WireJSON.decode(JSONValue.self, from: Data(text.utf8))
    }
}

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(b): try c.encode(b)
        case let .number(n):
            if let i = intValue { try c.encode(i) } else { try c.encode(n) }
        case let .string(s): try c.encode(s)
        case let .array(a): try c.encode(a)
        case let .object(o): try c.encode(o)
        }
    }
}

public struct WireTranscript: Sendable {
    public enum Step: Equatable, Sendable {
        case send(JSONValue, line: Int)
        case expect(JSONValue, line: Int)
        case directive(String, line: Int)

        public var line: Int {
            switch self {
            case let .send(_, line), let .expect(_, line), let .directive(_, line): return line
            }
        }
    }

    public var steps: [Step]

    public struct ParseError: Error, CustomStringConvertible {
        public var line: Int
        public var message: String
        public var description: String { "line \(line): \(message)" }
    }

    public init(_ text: String) throws {
        var steps: [Step] = []
        for (index, raw) in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" })
            .enumerated()
        {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let number = index + 1
            if line.isEmpty { continue }
            if line.hasPrefix("#!") {
                var directive = String(line.dropFirst(2))
                if let paren = directive.range(of: "  (") { directive = String(directive[..<paren.lowerBound]) }
                steps.append(.directive(directive.trimmingCharacters(in: .whitespaces), line: number))
            } else if line.hasPrefix("#") {
                continue
            } else if line.hasPrefix(">") || line.hasPrefix("<") {
                let body = String(line.dropFirst())
                let value: JSONValue
                do {
                    value = try JSONValue(parsing: body)
                } catch {
                    throw ParseError(line: number, message: "not JSON")
                }
                steps.append(line.hasPrefix(">") ? .send(value, line: number) : .expect(value, line: number))
            } else {
                throw ParseError(line: number, message: "a line starts with >, <, # or #!")
            }
        }
        self.steps = steps
    }

    public init(contentsOf url: URL) throws {
        try self.init(String(decoding: try Data(contentsOf: url), as: UTF8.self))
    }

    public static func outgoing(_ value: JSONValue, version: Int = WireVersion.current) -> JSONValue {
        value["v"] == nil ? value.setting("v", to: .number(Double(version))) : value
    }

    public static func sendable(_ value: JSONValue, version: Int = WireVersion.current) -> JSONValue {
        func withoutWildcards(_ value: JSONValue) -> JSONValue {
            switch value {
            case let .object(fields): return .object(fields.filter { $0.value != .any }.mapValues(withoutWildcards))
            case let .array(items): return .array(items.map(withoutWildcards))
            default: return value
            }
        }
        return withoutWildcards(outgoing(value, version: version))
    }

    public static func mismatch(expected: JSONValue, actual: JSONValue) -> String? {
        let actual = expected["v"] == nil ? actual.removing("v") : actual
        return expected.mismatch(actual)
    }
}
