import Foundation

public enum ShapeCode: String, CaseIterable, Sendable {
    case moqi
    case flypy
    case wubi86
    case cangjie

    public var table: String {
        switch self {
        case .moqi: "moqi_aux_code"
        case .flypy: "flypy_full"
        case .wubi86: "wubi86-code"
        case .cangjie: "cangjie5_quick_code"
        }
    }

    public var tablePath: String { "\(Self.folder)/\(table).txt" }

    public var isPackTable: Bool { self == .cangjie }

    public static var appTables: [String] { allCases.filter { !$0.isPackTable }.map(\.tablePath) }

    public init?(setting: String?) {
        guard let code = setting.flatMap(ShapeCode.init(rawValue:)) else { return nil }
        self = code
    }

    public func name(in language: String) -> String {
        let t = InterfaceWords(language: language)
        switch self {
        case .moqi: return t.tr("墨奇码", "Moqi")
        case .flypy: return t.tr("鹤形", "Xiaohe shape")
        case .wubi86: return t.tr("五笔 86", "Wubi 86")
        case .cangjie: return t.tr("仓颉", "Cangjie")
        }
    }

    public static let trigger = "`"
    public static let luaFilter = "aux_code"
    public static let folder = "aux_code"
    static let radicalFilter = "lua_filter@*search@radical_pinyin"

    public func patch(schema: String, sharedData: URL, characters: ChineseCharacters) -> String? {
        guard
            ["lua/\(Self.luaFilter).lua", tablePath].allSatisfy({
                FileManager.default.fileExists(atPath: sharedData.appendingPathComponent($0).path)
            })
        else { return nil }
        let heading =
            "  # Shape codes (\(name(in: "en"))): Settings → Input → Chinese → Typing. In the place of rime-ice's filter on \"`\"."
        return
            ([heading] + filterPatch(Self.filters(ofSchema: schema), characters: characters) + [
                "  \(Self.folder)/dictionary: \(table)",
                "  \(Self.folder)/learn_trigger: \"\(Self.trigger)\"",
            ]).joined(separator: "\n") + "\n"
    }

    public func patch(schema: String, sharedData: URL) -> String? {
        patch(schema: schema, sharedData: sharedData, characters: .simplified)
    }

    private func filterPatch(_ filters: [String], characters: ChineseCharacters) -> [String] {
        let radical = filters.firstIndex(of: Self.radicalFilter)
        let filter = "lua_filter@*\(Self.luaFilter)"
        guard characters.isTraditional, self == .wubi86 || self == .flypy,
            let conversion = filters.firstIndex(of: "simplifier@traditionalize"),
            radical.map({ conversion < $0 }) ?? true
        else {
            return ["  engine/filters/@\(radical.map(String.init) ?? "next"): \(filter)"]
        }
        guard let radical else { return ["  \"engine/filters/@before \(conversion)\": \(filter)"] }
        let reordered = [filter] + filters[conversion..<radical]
        return reordered.enumerated().map { "  engine/filters/@\(conversion + $0.offset): \($0.element)" }
    }

    static func filters(ofSchema text: String) -> [String] {
        var filters: [String] = [], inEngine = false, inFilters = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let indent = line.prefix(while: { $0 == " " }).count
            var content = line.trimmingCharacters(in: .whitespaces)
            if content.isEmpty || content.hasPrefix("#") { continue }
            if let comment = content.range(of: " #") { content = content[..<comment.lowerBound].trimmingCharacters(in: .whitespaces) }
            if indent == 0 { inEngine = content == "engine:"; inFilters = false; continue }
            guard inEngine else { continue }
            if indent == 2 { inFilters = content == "filters:"; continue }
            if inFilters, content.hasPrefix("- ") { filters.append(content.dropFirst(2).trimmingCharacters(in: .whitespaces)) }
        }
        return filters
    }
}
