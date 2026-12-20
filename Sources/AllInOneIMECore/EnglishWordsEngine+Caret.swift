import Foundation

extension EnglishWordsEngine {
    public func placeCaret(atLetter letter: Int) -> Bool {
        let shown = snapshot()
        let browsed = shown.highlighted != 0 || shown.pageNumber != 0
        guard changing({ base.placeCaret(atLetter: letter) }) || browsed else { return false }
        laidOutFor = nil
        return true
    }
}
