import Foundation

extension Doctor {
    static func packs(_ facts: Facts, _ t: Words) -> [Finding] {
        guard let config = facts.config else { return [] }
        var out: [Finding] = [], installed: [String] = []
        for language in config.inputLanguages where LanguagePack.for(language) != nil {
            let name = language.name(in: t.language)
            switch facts.packs[language] ?? .missing {
            case .installed: installed.append(name)
            case .downloading:
                out.append(
                    Finding(
                        area: .languagePacks, status: .warning,
                        title: t.tr("\(name)语言包正在下载", "The \(name) language pack is downloading")))
            case .missing:
                out.append(
                    Finding(
                        area: .languagePacks, status: .problem,
                        title: t.tr("\(name)语言包没有装", "The \(name) language pack isn't installed"),
                        detail: t.tr("装好以前打不了\(name)", "\(name) can't be typed until it is"), fix: .downloadPack(language)))
            case .damaged:
                out.append(
                    Finding(
                        area: .languagePacks, status: .problem,
                        title: t.tr("\(name)语言包坏了", "The \(name) language pack is damaged"),
                        detail: t.tr("可以重新下载", "it can be downloaded again"), fix: .downloadPack(language)))
            case .outdated:
                installed.append(name)
                out.append(
                    packNeedsUpdate(
                        language,
                        t.tr(
                            "新版的\(name)语言包没能自动装上，装着的这个照常用",
                            "A newer \(name) language pack couldn't be installed automatically; the installed one stays in use"), t))
            case .lacksFiles:
                installed.append(name)
                let way = TypingWay(config.typedPinyin).name(in: t.language)
                out.append(
                    packNeedsUpdate(
                        language,
                        !config.typedPinyin.isPinyin
                            ? t.tr(
                                "\(way)要用新版的中文语言包，更新以前照常打拼音",
                                "\(way) needs a newer Chinese language pack; until then pinyin types as before")
                            : t.tr(
                                "仓颉辅助码要用新版的中文语言包，更新以前照常打拼音",
                                "Cangjie shape codes need a newer Chinese language pack; until then pinyin types as before"), t))
            }
        }
        if !installed.isEmpty {
            out.append(
                Finding(
                    area: .languagePacks, status: .ok,
                    title: t.tr("语言包已安装：", "Language packs installed: ") + installed.joined(separator: t.tr("、", ", "))))
        }
        return out
    }

    private static func packNeedsUpdate(_ language: Language, _ detail: String, _ t: Words) -> Finding {
        let name = language.name(in: t.language)
        return Finding(
            area: .languagePacks, status: .warning,
            title: t.tr("\(name)语言包需要更新", "The \(name) language pack needs an update"),
            detail: detail, fix: .downloadPack(language))
    }
}

extension Doctor.Facts.Pack {
    public static func of(
        _ pack: LanguagePack, in store: LanguagePackStore, for config: Config, rimeUserFolder: URL? = nil
    ) -> Self {
        if store.lacksOwnFiles(pack) { return .damaged }
        if store.lacksFiles(pack, for: config) {
            return rimeUserFolder.map(config.typedPinyin.typesFromCompiledFiles) == true ? .outdated : .lacksFiles
        }
        return store.autoUpdateKeepsFailing(pack) ? .outdated : .installed
    }
}
