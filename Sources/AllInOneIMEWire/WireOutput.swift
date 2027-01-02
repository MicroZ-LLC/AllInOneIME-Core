import AllInOneIMECore
import Foundation

public enum Output: Equatable, Sendable {
    case commit(text: String, deleteBefore: Int = 0, deleteAfter: Int = 0, afterKey: Bool = false)
    case composition(text: String, caret: Int = 0, segments: [Segment] = [], typed: String? = nil)
    case panel(shown: Bool)
    case allowForeground
    case inputMode(String)
    case unknown(op: String)

    public var op: String {
        switch self {
        case .commit: return "commit"
        case .composition: return "composition"
        case .panel: return "panel"
        case .allowForeground: return "allowForeground"
        case .inputMode: return "inputMode"
        case let .unknown(op): return op
        }
    }
}

extension Output: Codable {
    enum CodingKeys: String, CodingKey { case op, text, deleteBefore, deleteAfter, afterKey, caret, segments, typed, shown, input }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let op = try c.decode(String.self, forKey: .op)
        switch op {
        case "commit":
            self = .commit(
                text: try c.decode(String.self, forKey: .text),
                deleteBefore: try c.decodeIfPresent(Int.self, forKey: .deleteBefore) ?? 0,
                deleteAfter: try c.decodeIfPresent(Int.self, forKey: .deleteAfter) ?? 0,
                afterKey: try c.decodeIfPresent(Bool.self, forKey: .afterKey) ?? false)
        case "composition":
            self = .composition(
                text: try c.decodeIfPresent(String.self, forKey: .text) ?? "",
                caret: try c.decodeIfPresent(Int.self, forKey: .caret) ?? 0,
                segments: try c.decodeIfPresent([Segment].self, forKey: .segments) ?? [],
                typed: try c.decodeIfPresent(String.self, forKey: .typed))
        case "panel":
            self = .panel(shown: try c.decodeIfPresent(Bool.self, forKey: .shown) ?? false)
        case "allowForeground":
            self = .allowForeground
        case "inputMode":
            self = .inputMode(try c.decodeIfPresent(String.self, forKey: .input) ?? "")
        default:
            self = .unknown(op: op)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(op, forKey: .op)
        switch self {
        case let .commit(text, deleteBefore, deleteAfter, afterKey):
            try c.encode(text, forKey: .text)
            try c.encodeUnlessDefault(deleteBefore, forKey: .deleteBefore)
            try c.encodeUnlessDefault(deleteAfter, forKey: .deleteAfter)
            try c.encodeUnlessDefault(afterKey, forKey: .afterKey)
        case let .composition(text, caret, segments, typed):
            try c.encode(text, forKey: .text)
            try c.encodeUnlessDefault(caret, forKey: .caret)
            try c.encodeUnlessDefault(segments, forKey: .segments)
            try c.encodeIfPresent(typed, forKey: .typed)
        case let .panel(shown):
            try c.encode(shown, forKey: .shown)
        case let .inputMode(input):
            try c.encode(input, forKey: .input)
        case .allowForeground, .unknown:
            break
        }
    }
}
