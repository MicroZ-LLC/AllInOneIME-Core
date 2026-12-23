import Foundation

extension InputSession {
    func rememberInput(of engine: PinyinEngine?, forGood: Bool = false) {
        if forGood { inputOfLostEngine = nil } else if engine != nil { inputOfLostEngine = (composer.input, appliedDefaultInput) }
    }

    func settingsOfNewEngine() {
        let lost = inputOfLostEngine
        (inputOfLostEngine, appliedDefaultInput) = (nil, lost?.applied)
        settings(app: nil)
        guard let lost, appliedDefaultInput == lost.applied else { return }
        if composer.inputs.contains(lost.input) { return composer.enter(lost.input) }
        appliedDefaultInput = nil
        settings(app: nil)
    }
}
