extension Composer {
    var chosenInput: Input { restoreChineseAfterOpen ? .language(nativeLanguage) : input }

    func has(_ input: Input) -> Bool { input == .code ? hasCode : inputs.contains(input) }

    func typeLetters(_ engine: PinyinEngine) {
        engine.setAsciiMode(true)
        asciiLanguage = .english
        restoreChineseAfterOpen = true
        engineState = engine.snapshot()
    }

    func restoreInputModeAfterOpen() {
        if draft.isEmpty { nestedLatinFrom = nil }
        guard restoreChineseAfterOpen, draft.isEmpty || draftCommand?.typesLatin != true && nestedLatinFrom == nil && !pickingRecipient,
            let engine
        else { return }
        restoreChineseAfterOpen = false
        engine.setAsciiMode(false)
        engineState = engine.snapshot()
    }

    func engineIsBack(in input: Input) {
        let lettersForNow = restoreChineseAfterOpen
        restoreChineseAfterOpen = false
        enter(input)
        guard lettersForNow, input == .language(nativeLanguage) else { return }
        restoreChineseAfterOpen = true
        restoreInputModeAfterOpen()
        if restoreChineseAfterOpen, let engine { typeLetters(engine) }
    }
}
