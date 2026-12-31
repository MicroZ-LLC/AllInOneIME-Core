import Foundation

public enum PinyinScheme: String, CaseIterable, Sendable {
    case full
    case xiaohe = "double_pinyin_flypy"
    case ziranma = "double_pinyin"
    case microsoft = "double_pinyin_mspy"
    case sogou = "double_pinyin_sogou"
    case zhinengABC = "double_pinyin_abc"
    case pinyinJiajia = "double_pinyin_jiajia"
    case ziguang = "double_pinyin_ziguang"
    case zhuyin = "bopomofo"
    case wubi = "wubi86"
    case quick = "quick5"

    public init(setting: String?) {
        self = setting.flatMap(PinyinScheme.init(rawValue:)) ?? .full
    }

    public var setting: String? { self == .full ? nil : rawValue }

    public static var shuangpin: [PinyinScheme] { allCases.filter(\.isShuangpin) }

    public var isShuangpin: Bool { isPinyin && self != .full }

    public var isPinyin: Bool { self != .zhuyin && !typesCodes }

    public var typesCodes: Bool { self == .wubi || self == .quick }

    public static var others: [PinyinScheme] { allCases.filter { $0 != .full } }

    public static let zhuyinData = [
        "bopomofo.schema.yaml", "zhuyin.yaml", "terra_pinyin.dict.yaml", "stroke.schema.yaml",
        "stroke.dict.yaml", "essay.txt",
    ]

    public static let wubiData = ["wubi86.schema.yaml", "wubi86.dict.yaml"]

    public static let quickData = [
        "quick5.schema.yaml", "quick5.dict.yaml", "quick5.supplement.dict.yaml",
        "cangjie5.base.dict.yaml",
    ]

    static let zhuyinInitials = Set("1qaz2wsxedcrfv5tgbyhnujm8ik,9ol.0p;/-")

    func typesWith(_ keycode: Int32, mask: Int32) -> Bool {
        guard mask == 0, let scalar = Unicode.Scalar(UInt32(keycode)) else { return false }
        switch self {
        case .zhuyin: return Self.zhuyinInitials.contains(Character(scalar))
        case .microsoft, .sogou, .ziguang: return scalar == ";"
        default: return false
        }
    }

    public var schema: String { self == .full ? Self.fullSchema : rawValue }

    public static let fullSchema = "rime_ice"

    public func name(in language: String) -> String {
        let t = InterfaceWords(language: language == "zh" ? "zh-Hans" : language)
        switch self {
        case .full: return t.tr("全拼", "Full pinyin")
        case .xiaohe: return t.tr("双拼 – 小鹤", "Shuangpin – Xiaohe")
        case .ziranma: return t.tr("双拼 – 自然码", "Shuangpin – Ziranma")
        case .microsoft: return t.tr("双拼 – 微软", "Shuangpin – Microsoft")
        case .sogou: return t.tr("双拼 – 搜狗", "Shuangpin – Sogou")
        case .zhinengABC: return t.tr("双拼 – 智能ABC", "Shuangpin – Zhineng ABC")
        case .pinyinJiajia: return t.tr("双拼 – 拼音加加", "Shuangpin – Pinyin Jiajia")
        case .ziguang: return t.tr("双拼 – 紫光", "Shuangpin – Ziguang")
        case .zhuyin: return t.tr("注音 – 標準/大千", "Zhuyin (Bopomofo) – Standard")
        case .wubi: return t.tr("五笔 86", "Wubi 86")
        case .quick: return t.tr("速成", "Quick (Sucheng)")
        }
    }

    public func shuangpinName(in language: String) -> String {
        let full = name(in: language)
        guard isShuangpin, let dash = full.range(of: " – ") else { return full }
        return String(full[dash.upperBound...])
    }

    public var schemaList: [String] { self == .full ? [Self.fullSchema] : [Self.fullSchema, rawValue] }

    static let schemaListMarker =
        "# Written by AllInOneIME: the schemas used, full pinyin's and the Shuangpin scheme picked (Settings → Input → Chinese → Typing). Edits here are replaced."

    static func schemaListPatch(_ schemas: [String]) -> String {
        ([schemaListMarker, "patch:", "  schema_list:"] + schemas.map { "    - schema: \($0)" }).joined(separator: "\n") + "\n"
    }

    static func listedSchemas(_ text: String) -> [String]? {
        var schemas: [String] = [], expected = ["patch:", "schema_list:"]
        for line in text.split(whereSeparator: \.isNewline) {
            let content = line.trimmingCharacters(in: .whitespaces)
            if content.isEmpty || content.hasPrefix("#") { continue }
            if !expected.isEmpty {
                guard content == expected.removeFirst() else { return nil }
                continue
            }
            guard content.hasPrefix("- schema:"), !content.contains("#") else { return nil }
            schemas.append(content.dropFirst("- schema:".count).trimmingCharacters(in: .whitespaces))
        }
        return expected.isEmpty ? schemas : nil
    }

    static func ownsSchemaList(_ text: String) -> Bool {
        text.hasPrefix(schemaListMarker + "\n") || earlierSchemaLists.contains(text)
    }

    static let earlierSchemaLists = ["AI" + "Pinyin", "AllInOneIME"].map { name in
        "# Written by \(name): only the full-pinyin schema is used (its dictionaries are prebuilt\n"
            + "# into the app bundle, so deployment on first use is quick).\npatch:\n  schema_list:\n    - schema: rime_ice\n"
    }

    public enum ListOutcome: Equatable, Sendable {
        case unchanged
        case written
        case userFile
    }

    public static func applySchemaList(_ scheme: PinyinScheme, userDir: URL, sharedData: URL? = nil) throws -> ListOutcome {
        let url = userDir.appendingPathComponent("default.custom.yaml")
        let missing = sharedData.map {
            !FileManager.default.fileExists(atPath: $0.appendingPathComponent("\(scheme.schema).schema.yaml").path)
        }
        let listed = missing == true && !scheme.typesFromCompiledFiles(in: userDir) ? PinyinScheme.full : scheme
        let wanted = listed.schemaList
        var current: String?
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
            guard attributes[.type] as? FileAttributeType == .typeRegular else { return .userFile }
            current = try String(contentsOf: url, encoding: .utf8)
        }
        if let current {
            guard ownsSchemaList(current) else { return .userFile }
            if listedSchemas(current) == wanted { return .unchanged }
        } else if listed == .full {
            return .unchanged
        }
        try FileManager.default.createDirectory(at: userDir, withIntermediateDirectories: true)
        try Data(schemaListPatch(wanted).utf8).write(to: url, options: .atomic)
        return .written
    }

    var algebra: [String] {
        switch self {
        case .full, .zhuyin, .wubi, .quick: return []
        case .xiaohe:
            return Self.erase + Self.vowelsDoubled + [
                "xform/iu$/Ⓠ/", "xform/(.)ei$/$1Ⓦ/", "xform/uan$/Ⓡ/", "xform/[uv]e$/Ⓣ/", "xform/un$/Ⓨ/", "xform/^sh/Ⓤ/",
                "xform/^ch/Ⓘ/", "xform/^zh/Ⓥ/", "xform/uo$/Ⓞ/", "xform/ie$/Ⓟ/", "xform/(.)i?ong$/$1Ⓢ/", "xform/ing$|uai$/Ⓚ/",
                "xform/(.)ai$/$1Ⓓ/", "xform/(.)en$/$1Ⓕ/", "xform/(.)eng$/$1Ⓖ/", "xform/[iu]ang$/Ⓛ/", "xform/(.)ang$/$1Ⓗ/",
                "xform/ian$/Ⓜ/", "xform/(.)an$/$1Ⓙ/", "xform/(.)ou$/$1Ⓩ/", "xform/[iu]a$/Ⓧ/", "xform/iao$/Ⓝ/",
                "xform/(.)ao$/$1Ⓒ/", "xform/ui$/Ⓥ/", "xform/in$/Ⓑ/",
                "xlit/ⓆⓌⓇⓉⓎⓊⒾⓄⓅⓈⒹⒻⒼⒽⒿⓀⓁⓏⓍⒸⓋⒷⓃⓂ/qwrtyuiopsdfghjklzxcvbnm/",
            ]
        case .ziranma:
            return Self.erase + Self.vowelsDoubled + [
                "xform/iu$/Ⓠ/", "xform/[iu]a$/Ⓦ/", "xform/[uv]an$/Ⓡ/", "xform/[uv]e$/Ⓣ/", "xform/ing$|uai$/Ⓨ/", "xform/^sh/Ⓤ/",
                "xform/^ch/Ⓘ/", "xform/^zh/Ⓥ/", "xform/uo$/Ⓞ/", "xform/[uv]n$/Ⓟ/", "xform/(.)i?ong$/$1Ⓢ/",
                "xform/[iu]ang$/Ⓓ/", "xform/(.)en$/$1Ⓕ/", "xform/(.)eng$/$1Ⓖ/", "xform/(.)ang$/$1Ⓗ/", "xform/ian$/Ⓜ/",
                "xform/(.)an$/$1Ⓙ/", "xform/iao$/Ⓒ/", "xform/(.)ao$/$1Ⓚ/", "xform/(.)ai$/$1Ⓛ/", "xform/(.)ei$/$1Ⓩ/",
                "xform/ie$/Ⓧ/", "xform/ui$/Ⓥ/", "xform/(.)ou$/$1Ⓑ/", "xform/in$/Ⓝ/",
                "xlit/ⓆⓌⓇⓉⓎⓊⒾⓄⓅⓈⒹⒻⒼⒽⓂⒿⒸⓀⓁⓏⓍⓋⒷⓃ/qwrtyuiopsdfghmjcklzxvbn/",
            ]
        case .microsoft, .sogou:
            let middle = ["xform/ie$/Ⓧ/", "xform/ui$/Ⓥ/"] + (self == .microsoft ? ["derive/Ⓣ$/Ⓥ/"] : [])
            return Self.erase + Self.zeroInitialO + [
                "xform/iu$/Ⓠ/", "xform/[iu]a$/Ⓦ/", "xform/er$|[uv]an$/Ⓡ/", "xform/[uv]e$/Ⓣ/", "xform/v$|uai$/Ⓨ/",
                "xform/^sh/Ⓤ/", "xform/^ch/Ⓘ/", "xform/^zh/Ⓥ/", "xform/uo$/Ⓞ/", "xform/[uv]n$/Ⓟ/",
                "xform/(.)i?ong$/$1Ⓢ/", "xform/[iu]ang$/Ⓓ/", "xform/(.)en$/$1Ⓕ/", "xform/(.)eng$/$1Ⓖ/",
                "xform/(.)ang$/$1Ⓗ/", "xform/ian$/Ⓜ/", "xform/(.)an$/$1Ⓙ/", "xform/iao$/Ⓒ/", "xform/(.)ao$/$1Ⓚ/",
                "xform/(.)ai$/$1Ⓛ/", "xform/(.)ei$/$1Ⓩ/",
            ] + middle + [
                "xform/(.)ou$/$1Ⓑ/", "xform/in$/Ⓝ/", "xform/ing$/;/",
                "xlit/ⓆⓌⓇⓉⓎⓊⒾⓄⓅⓈⒹⒻⒼⒽⓂⒿⒸⓀⓁⓏⓍⓋⒷⓃ/qwrtyuiopsdfghmjcklzxvbn/",
            ]
        case .zhinengABC:
            return Self.erase + [
                "xform/^zh/Ⓐ/", "xform/^ch/Ⓔ/", "xform/^sh/Ⓥ/", "xform/^([aoe].*)$/Ⓞ$1/", "xform/ei$/Ⓠ/", "xform/ian$/Ⓦ/",
                "xform/er$|iu$/Ⓡ/", "xform/[iu]ang$/Ⓣ/", "xform/ing$/Ⓨ/", "xform/uo$/Ⓞ/", "xform/uan$/Ⓟ/",
                "xform/(.)i?ong$/$1Ⓢ/", "xform/[iu]a$/Ⓓ/", "xform/en$/Ⓕ/", "xform/eng$/Ⓖ/", "xform/ang$/Ⓗ/", "xform/an$/Ⓙ/",
                "xform/iao$/Ⓩ/", "xform/ao$/Ⓚ/", "xform/in$|uai$/Ⓒ/", "xform/ai$/Ⓛ/", "xform/ie$/Ⓧ/", "xform/ou$/Ⓑ/",
                "xform/un$/Ⓝ/", "xform/[uv]e$|ui$/Ⓜ/",
                "xlit/ⓆⓌⒺⓇⓉⓎⓄⓅⒶⓈⒹⒻⒼⒽⒿⓀⓁⓏⓍⒸⓋⒷⓃⓂ/qwertyopasdfghjklzxcvbnm/",
            ]
        case .pinyinJiajia:
            return Self.erase + Self.zeroInitialO + [
                "xform/iu$/Ⓝ/", "xform/[iu]a$/Ⓑ/", "xform/er$|ing$/Ⓠ/", "xform/[uv]an$/Ⓒ/", "xform/[uv]e$|uai$/Ⓧ/",
                "xform/^sh/Ⓘ/", "xform/^ch/Ⓤ/", "xform/^zh/Ⓥ/", "xform/uo$/Ⓞ/", "xform/[uv]n$/Ⓩ/", "xform/i?ong$/Ⓨ/",
                "xform/[iu]ang$/Ⓗ/", "xform/(.)en$/$1Ⓡ/", "xform/(.)eng$/$1Ⓣ/", "xform/(.)ang$/$1Ⓖ/", "xform/ian$/Ⓙ/",
                "xform/(.)an$/$1Ⓕ/", "xform/iao$/Ⓚ/", "xform/(.)ao$/$1Ⓓ/", "xform/(.)ai$/$1Ⓢ/", "xform/(.)ei$/$1Ⓦ/",
                "xform/ie$/Ⓜ/", "xform/ui$/Ⓥ/", "xform/(.)ou$/$1Ⓟ/", "xform/in$/Ⓛ/",
                "xlit/ⓆⓌⓇⓉⓎⓊⒾⓄⓅⓈⒹⒻⒼⒽⓂⒿⒸⓀⓁⓏⓍⓋⒷⓃ/qwrtyuiopsdfghmjcklzxvbn/",
            ]
        case .ziguang:
            return Self.erase + [
                "derive/^([jqxy])u$/$1v/", "xform/^([aoe].*)$/Ⓞ$1/", "xform/en$/Ⓦ/", "xform/eng$/Ⓣ/", "xform/in$|uai$/Ⓨ/",
                "xform/^zh/Ⓤ/", "xform/^sh/Ⓘ/", "xform/uo$/Ⓞ/", "xform/ai$/Ⓟ/", "xform/^ch/Ⓐ/", "xform/[iu]ang$/Ⓖ/",
                "xform/ang$/Ⓢ/", "xform/ie$/Ⓓ/", "xform/ian$/Ⓕ/", "xform/(.)i?ong$/$1Ⓗ/", "xform/er$|iu$/Ⓙ/", "xform/ei$/Ⓚ/",
                "xform/uan$/Ⓛ/", "xform/ing$/;/", "xform/ou$/Ⓩ/", "xform/[iu]a$/Ⓧ/", "xform/iao$/Ⓑ/",
                "xform/ue$|ui$|ve$/Ⓝ/", "xform/un$/Ⓜ/", "xform/ao$/Ⓠ/", "xform/an$/Ⓡ/",
                "xlit/ⓌⓉⓎⓊⒾⓄⓅⒶⒼⓈⒹⒻⒽⒿⓀⓁⓏⓍⒷⓃⓂⓆⓇ/wtyuiopagsdfhjklzxbnmqr/",
            ]
        }
    }

    private static let erase = ["erase/^xx$/"]
    private static let vowelsDoubled = ["derive/^([jqxy])u$/$1v/", "derive/^([aoe])([ioun])$/$1$1$2/", "xform/^([aoe])(ng)?$/$1$1$2/"]
    private static let zeroInitialO = ["derive/^([jqxy])u$/$1v/", "derive/^([aoe].*)$/o$1/", "xform/^([ae])(.*)$/$1$1$2/"]
}

enum SpellingAlgebra {
    static func apply(_ rules: [String], to spellings: Set<String>) -> Set<String> {
        var out = spellings
        for rule in rules {
            let parts = rule.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, let kind = parts.first else { continue }
            switch kind {
            case "xlit":
                let (from, to) = (Array(parts[1]), Array(parts[2]))
                guard from.count == to.count else { continue }
                let map = Dictionary(zip(from, to), uniquingKeysWith: { first, _ in first })
                out = Set(out.map { String($0.map { map[$0] ?? $0 }) })
            case "xform", "derive", "erase":
                guard let regex = try? NSRegularExpression(pattern: parts[1]) else { continue }
                var next = kind == "derive" ? out : []
                for spelling in out {
                    let range = NSRange(spelling.startIndex..., in: spelling)
                    if kind == "erase" {
                        if let match = regex.firstMatch(in: spelling, range: range), match.range == range { continue }
                        next.insert(spelling)
                        continue
                    }
                    guard parts.count >= 4, regex.firstMatch(in: spelling, range: range) != nil else {
                        if kind == "xform" { next.insert(spelling) }
                        continue
                    }
                    let made = regex.stringByReplacingMatches(in: spelling, range: range, withTemplate: parts[2])
                    if !made.isEmpty { next.insert(made) }
                }
                out = next
            default:
                continue
            }
        }
        return out
    }
}
