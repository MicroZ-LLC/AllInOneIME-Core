extension Composer {
    func movePaletteHighlight(by steps: Int, wraps: Bool = true) {
        let count = paletteMatches.count
        guard count > 0 else { return }
        paletteHighlight =
            wraps
            ? (paletteHighlighted + steps % count + count) % count
            : min(max(paletteHighlighted + steps, 0), count - 1)
        paletteTop = paletteFirstVisible
    }
}
