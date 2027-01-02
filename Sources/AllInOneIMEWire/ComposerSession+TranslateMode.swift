import AllInOneIMECore

extension ComposerSession {
    public var showsTranslateChip: Bool {
        isFocused && !leaving && !field.secure && composer.translateModeChip() != nil
    }

    func translateChipBack() -> [Output] {
        showsTranslateChip && !panelShown ? panelNow() : []
    }
}
