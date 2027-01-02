extension WeekStatsText {
    public var privacyNote: String { Self.privacyNote(language: language, on: Platform.current.terms) }

    static func privacyNote(language: String, on terms: PlatformTerms) -> String {
        WeekStatsWords(language: language).privacyNote(on: terms)
    }
}

extension WeekStatsWords {
    func privacyNote(on terms: PlatformTerms) -> String {
        guard terms.device != .mac else { return privacyNote }
        return pick([
            "统计只存在这台电脑上，不同步，也不上传。", "These stats stay on this PC: never synced, never uploaded.",
            "統計只存在這台電腦上，不同步，也不上傳。", "統計はこの PC にだけ保存され、同期もアップロードもされません。",
            "통계는 이 PC에만 저장되며, 동기화하거나 업로드하지 않아요.",
            "Die Statistik bleibt auf diesem PC: nie synchronisiert, nie hochgeladen.",
            "Ces statistiques restent sur ce PC\u{00A0}: jamais synchronisées, jamais envoyées.",
            "Estas estadísticas se quedan en este PC: nunca se sincronizan ni se suben.",
            "Estas estatísticas ficam neste PC: nunca são sincronizadas nem enviadas.",
        ])
    }
}
