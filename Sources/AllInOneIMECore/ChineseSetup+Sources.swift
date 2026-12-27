import Foundation

enum ChineseSourceFamily: Equatable {
    case pinyin(traditional: Bool), shuangpin, traditionalShuangpin, zhuyin, wubi, sucheng, cantoneseSucheng
    case thirdPartyPinyin
    case userPicks

    private static let ignored = ["com.apple.inputmethod.chinesehandwriting"]

    private static let parents = [
        "com.apple.inputmethod.scim", "com.apple.inputmethod.tcim",
        "com.apple.inputmethod.tyim",
    ]

    private static let table: [(String, ChineseSourceFamily)] = [
        ("com.apple.inputmethod.tyim.sucheng", .cantoneseSucheng),
        ("com.apple.inputmethod.tyim.", .userPicks),
        ("com.apple.inputmethod.scim.itabc", .pinyin(traditional: false)),
        ("com.apple.inputmethod.tcim.pinyin", .pinyin(traditional: true)),
        ("com.apple.inputmethod.scim.shuangpin", .shuangpin),
        ("com.apple.inputmethod.tcim.shuangpin", .traditionalShuangpin),
        ("com.apple.inputmethod.scim.wbx", .wubi),
        ("com.apple.inputmethod.tcim.zhuyineten", .userPicks),
        ("com.apple.inputmethod.tcim.zhuyin", .zhuyin),
        ("com.apple.inputmethod.tcim.jianyi", .sucheng),
        ("com.bytedance.inputmethod.doubaoime.pinyin", .thirdPartyPinyin),
        ("com.sogou.inputmethod.sogou.pinyin", .thirdPartyPinyin),
        ("com.tencent.inputmethod.wetype.pinyin", .thirdPartyPinyin),
        ("com.baidu.inputmethod.baiduim.pinyin", .thirdPartyPinyin),
        ("com.iflytek.inputmethod.iflytekime.pinyin", .thirdPartyPinyin),
        ("com.sogou.inputmethod.sogouwb.wubi", .wubi),
    ]

    init?(_ source: EnabledInputSource) {
        let id = source.id.lowercased(), mode = source.mode?.lowercased() ?? id
        if Self.parents.contains(id), mode == id { return nil }
        let text = "\(id) \(mode)"
        if Self.ignored.contains(where: text.contains) { return nil }
        if let known = Self.table.first(where: { text.contains($0.0) }) {
            self = known.1
        } else if source.languages.contains(where: Self.isChinese) {
            self = .userPicks
        } else {
            return nil
        }
    }

    private static func isChinese(_ language: String) -> Bool {
        ["zh", "yue"].contains(InterfaceLanguage.Tag(language).language)
    }

    func typing(system: ChineseSystem, shuangpin: PinyinScheme?) -> ChineseTyping? {
        let traditional = system.characters(traditional: true)
        switch self {
        case let .pinyin(isTraditional):
            return ChineseTyping(scheme: .full, characters: system.characters(traditional: isTraditional))
        case .shuangpin, .traditionalShuangpin:
            guard let shuangpin else { return nil }
            let characters = system.characters(traditional: self == .traditionalShuangpin)
            return ChineseTyping(scheme: shuangpin, characters: characters)
        case .zhuyin: return ChineseTyping(scheme: .zhuyin, characters: .taiwan)
        case .wubi: return ChineseTyping(scheme: .wubi, characters: .simplified)
        case .sucheng: return ChineseTyping(scheme: .quick, characters: traditional)
        case .cantoneseSucheng: return ChineseTyping(scheme: .quick, characters: .hongkong)
        case .thirdPartyPinyin: return ChineseTyping(scheme: .full, characters: .simplified)
        case .userPicks: return nil
        }
    }
}

struct ChineseSystem {
    private let tag: InterfaceLanguage.Tag?

    init(_ languages: [String]) {
        tag = languages.first.map(InterfaceLanguage.Tag.init)
    }

    private var isTraditionalHongKongOrMacau: Bool {
        guard let tag else { return false }
        return tag.language == "yue" || (tag.traditional && (tag.region == "HK" || tag.region == "MO"))
    }

    func characters(traditional: Bool) -> ChineseCharacters {
        if !traditional { return .simplified }
        return tag?.region == "HK" ? .hongkong : .taiwan
    }

    private var own: ChineseCharacters { characters(traditional: tag?.traditional == true) }

    func proposal(shuangpin: PinyinScheme?) -> ChineseSetup {
        guard let tag, tag.language == "zh" || tag.language == "yue" else { return .none }
        if isTraditionalHongKongOrMacau { return .ask(allWays(first: [], shuangpin: shuangpin)) }
        if tag.traditional { return .chosen(ChineseTyping(scheme: .zhuyin, characters: .taiwan)) }
        return .chosen(ChineseTyping(scheme: .full, characters: .simplified))
    }

    func allWays(first: [ChineseTyping], shuangpin: PinyinScheme?) -> [ChineseTyping] {
        let rest = TypingWay.allCases.filter { way in !first.contains { $0.way == way } }.map { way in
            let scheme = way.scheme(shuangpin: shuangpin ?? .xiaohe)
            let characters: ChineseCharacters =
                switch way {
                case .zhuyin: .taiwan
                case .wubi: .simplified
                case .quick: self.characters(traditional: true)
                case .fullPinyin, .shuangpin: own
                }
            return ChineseTyping(scheme: scheme, characters: characters)
        }
        var seen = Set<TypingWay>()
        return first.filter { seen.insert($0.way).inserted } + rest
    }
}
