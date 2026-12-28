import AllInOneIMECore

extension RimeSession {
    public func takeCommit() -> String? {
        let committed = takeLibrimesCommit()
        if learns, let committed, !committed.isEmpty { repeatedPick.picked(committed) }
        return committed
    }

    public func otherWordPicked(_ text: String) { repeatedPick = RepeatedPick() }

    func keyKeepingARepeatedPick(_ keycode: Int32, mask: Int32) -> Int32 {
        guard mask & RimeKey.releaseMask == 0, keycode != RimeKey.shiftL, keycode != RimeKey.shiftR else { return keycode }
        guard keycode == RimeKey.backSpace, learns, rawInput.isEmpty else {
            repeatedPick.typedOn()
            return keycode
        }
        let returnMakesLibrimeKeepWhatItLearned = RimeKey.returnKey
        return repeatedPick.deletingKeepsItLearned() ? returnMakesLibrimeKeepWhatItLearned : keycode
    }
}
