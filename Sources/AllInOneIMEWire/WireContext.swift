import Foundation

public struct WireContext: Codable, Equatable, Sendable {
    public var sel: [Int]?
    public var before: String
    public var after: String?
    public var selText: String
    public var selTruncated: Bool
    public var comp: Int?
    public var keepsNoDraft = false

    public init(
        sel: [Int]? = nil, before: String = "", after: String? = nil, selText: String = "", selTruncated: Bool = false,
        comp: Int? = nil
    ) {
        self.sel = sel
        self.before = before
        self.after = after
        self.selText = selText
        self.selTruncated = selTruncated
        self.comp = comp
    }

    private static let longestText = Int(Int32.max)

    public var selection: Range<Int>? {
        guard let sel, sel.count == 2, sel[0] >= 0, sel[1] >= sel[0], sel[1] <= Self.longestText else { return nil }
        return sel[0]..<sel[1]
    }

    enum CodingKeys: String, CodingKey { case sel, before, after, selText, selTruncated, comp, keepsNoDraft }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sel = try c.decodeIfPresent([Int].self, forKey: .sel)
        before = try c.decodeIfPresent(String.self, forKey: .before) ?? ""
        after = try c.decodeIfPresent(String.self, forKey: .after)
        selText = try c.decodeIfPresent(String.self, forKey: .selText) ?? ""
        selTruncated = try c.decodeIfPresent(Bool.self, forKey: .selTruncated) ?? false
        comp = try c.decodeIfPresent(Int.self, forKey: .comp)
        keepsNoDraft = try c.decodeIfPresent(Bool.self, forKey: .keepsNoDraft) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(sel, forKey: .sel)
        try c.encodeUnlessDefault(before, forKey: .before)
        try c.encodeIfPresent(after, forKey: .after)
        try c.encodeUnlessDefault(selText, forKey: .selText)
        try c.encodeUnlessDefault(selTruncated, forKey: .selTruncated)
        if let comp, comp != 0 { try c.encode(comp, forKey: .comp) }
        try c.encodeUnlessDefault(keepsNoDraft, forKey: .keepsNoDraft)
    }
}

public struct WireLimits: Codable, Equatable, Sendable {
    public var contextBefore: Int
    public var selection: Int
    public var contextAfter: Int
    public var readBefore: Int

    public init(contextBefore: Int = 32, selection: Int = 10002, contextAfter: Int = 0, readBefore: Int = 0) {
        self.contextBefore = contextBefore
        self.selection = selection
        self.contextAfter = contextAfter
        self.readBefore = readBefore
    }

    enum CodingKeys: String, CodingKey { case contextBefore, selection, contextAfter, readBefore }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        contextBefore = try c.decode(Int.self, forKey: .contextBefore)
        selection = try c.decode(Int.self, forKey: .selection)
        contextAfter = try c.decodeIfPresent(Int.self, forKey: .contextAfter) ?? 0
        readBefore = try c.decodeIfPresent(Int.self, forKey: .readBefore) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contextBefore, forKey: .contextBefore)
        try c.encode(selection, forKey: .selection)
        try c.encodeUnlessDefault(contextAfter, forKey: .contextAfter)
        try c.encodeUnlessDefault(readBefore, forKey: .readBefore)
    }
}
