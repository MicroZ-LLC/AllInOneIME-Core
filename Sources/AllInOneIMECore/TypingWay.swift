import Foundation

public enum TypingWay: String, CaseIterable, Sendable {
    case fullPinyin, shuangpin, zhuyin, wubi, quick

    public init(_ scheme: PinyinScheme) {
        switch scheme {
        case .full: self = .fullPinyin
        case .zhuyin: self = .zhuyin
        case .wubi: self = .wubi
        case .quick: self = .quick
        case .xiaohe, .ziranma, .microsoft, .sogou, .zhinengABC, .pinyinJiajia, .ziguang: self = .shuangpin
        }
    }

    public func scheme(shuangpin: PinyinScheme) -> PinyinScheme {
        switch self {
        case .fullPinyin: return .full
        case .shuangpin: return shuangpin
        case .zhuyin: return .zhuyin
        case .wubi: return .wubi
        case .quick: return .quick
        }
    }

    public func name(in language: String) -> String {
        let t = InterfaceWords(language: language == "zh" ? "zh-Hans" : language)
        switch self {
        case .fullPinyin: return t.tr("全拼", "Full pinyin")
        case .shuangpin: return t.tr("双拼", "Shuangpin")
        case .zhuyin: return t.tr("注音", "Zhuyin")
        case .wubi: return t.tr("五笔 86", "Wubi 86")
        case .quick: return t.tr("速成", "Quick (Sucheng)")
        }
    }
}
