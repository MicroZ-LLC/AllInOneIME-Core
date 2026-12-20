import Foundation

extension SettingsStore {
    public func setFuzzyPinyin(_ ids: [String]) {
        config.fuzzyPinyin = FuzzyPinyin.known(ids)
        save()
    }

    public static let fuzzyDefaults = ["z-zh", "c-ch", "s-sh", "en-eng", "in-ing"]

    public func setChineseCharacters(_ characters: ChineseCharacters) {
        config.chineseCharacters = characters
        save()
    }

    public func setPinyinScheme(_ scheme: PinyinScheme) {
        config.pinyinScheme = scheme.setting
        if config.chineseCharacters == nil {
            if scheme == .zhuyin { config.chineseCharacters = .taiwan }
            if scheme == .quick { config.chineseCharacters = .hongkong }
        }
        save()
    }

    public var typingWay: TypingWay { TypingWay(config.typedPinyin) }

    public var shuangpinScheme: PinyinScheme {
        let typed = config.typedPinyin
        return typed.isShuangpin ? typed : lastShuangpin ?? .xiaohe
    }

    public func setTypingWay(_ way: TypingWay) {
        setPinyinScheme(way.scheme(shuangpin: shuangpinScheme))
    }
}
