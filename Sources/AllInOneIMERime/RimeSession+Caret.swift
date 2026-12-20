import AllInOneIMECore
import Foundation

extension RimeSession {
    public func placeCaret(atLetter letter: Int) -> Bool {
        let state = snapshot()
        guard state.isComposing, let composition = composition() else { return false }
        let picked = Self.characterOffset(utf8: composition.selection.lowerBound, in: state.preedit)
        return PinyinCaret.place(self, atLetter: letter, start: PinyinCaret.letters(before: picked, in: state.preedit))
    }
}
