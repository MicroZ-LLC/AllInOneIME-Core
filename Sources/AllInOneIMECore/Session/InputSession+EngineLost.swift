import Foundation

extension InputSession {
    func rememberInput(of engine: PinyinEngine?, forGood: Bool = false) {
        if forGood { inputOfLostEngine = nil } else if engine != nil { inputOfLostEngine = (composer.chosenInput, appliedDefaultInput) }
    }

    func settingsOfEnglishWords() {
        if selectedSchema != PinyinScheme.full.schema { selectedSchema = nil }
        settings(app: nil)
        followBefore()
    }

    func settingsOfNewEngine() {
        defer { followBefore() }
        let lost = inputOfLostEngine
        (inputOfLostEngine, appliedDefaultInput) = (nil, lost?.applied)
        settings(app: nil)
        guard let lost, appliedDefaultInput == lost.applied else { return composer.restoreChineseAfterOpen = false }
        let kept = [lost.input, lost.applied].compactMap { $0 }.first(where: composer.has) ?? composer.inputs.first
        if let kept { composer.engineIsBack(in: kept) }
    }

    func selectPinyinScheme(_ config: Config) {
        let scheme = config.typedPinyin
        guard let engine, scheme.schema != selectedSchema else { return }
        let holdsPinyin = composer.engineState.isComposing && composer.nativeLanguage == .chinese
        guard !composer.isComposing || selectedSchema == nil && !holdsPinyin else { return }
        selectedSchema = scheme.schema
        let input = composer.input
        if (englishWords ?? engine).selectSchema(scheme.schema) {
            composer.pinyinScheme = scheme
            composer.enter(input)
        } else if scheme != .full {
            log.notice("level one can't type with \(scheme.schema) yet: it types as before")
        }
    }
}
