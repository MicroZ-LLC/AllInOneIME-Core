import AllInOneIMECore
import Foundation

extension ComposerSession {
    var rowsShown: Bool { suggesting.line?.rows != nil }

    public func rowsPanel() -> PanelModel? {
        guard !composer.wantsPanel, !clipboardShown else { return nil }
        let word = composer.codeWord.flatMap { _ in SessionText.panelInput(composer) }
        guard var panel = suggesting.line?.rows ?? word.map({ _ in PanelModel() }) else { return nil }
        if panel.input == nil { panel.input = word }
        return panel
    }

    func rowsConnected(to line: AutocompleteLine) {
        composer.holdsCodeWord = { [weak line] in line?.codeHoldsTheWord() ?? false }
        composer.finishesSuggestionPrefix = { [weak line] typed in line?.prefixFinished(by: typed) ?? false }
    }

    func rowsEnded() -> [Output] { suggesting.line.map { autocompleteActions($0.rowsEnded()) } ?? [] }

    public func choose(row: Int) {
        enqueue { [self] in
            guard alive, isFocused, keptDraft == nil else { return }
            if !clipboardPicked(row), !rowPicked(row) { run(from: .click) { $0.pickClicked(row) } }
        }
    }

    func rowPicked(_ choice: Int) -> Bool { rowsAct { $0.pick(choice) } }

    func rowsScrolled(_ steps: Int) -> Bool { rowsAct { $0.scroll(steps) } }

    private func rowsAct(_ act: (AutocompleteLine) -> [AutocompleteLine.Action]?) -> Bool {
        guard rowsShown, let actions = suggesting.line.flatMap(act) else { return false }
        send(autocompleteActions(actions))
        return true
    }

    func rowActions() -> [Output] {
        var outputs: [Output] = []
        for action in suggesting.line?.takeRowActions() ?? [] {
            switch action {
            case .show: outputs += panelNow()
            case let .wait(timer, seconds):
                host.later(seconds) { [weak self] in self?.autocompleteReceived(.timer(.suggestions(timer))) }
            case let .replace(text, check): outputs += putInPlace(text, check)
            case let .moveCaret(back, after):
                guard let steps = caretSteps(back, after: after.map { [.commit($0)] } ?? []) else { continue }
                host.perform(.moveCaret(back: steps), in: self)
            }
        }
        return outputs
    }

    private func putInPlace(_ text: String, _ check: ReplacementCheck) -> [Output] {
        guard !check.expected.isEmpty, context?.before.hasSuffix(check.expected) == true else {
            return check.otherwise.isEmpty ? [] : put(check.otherwise)
        }
        return [.commit(text: text, deleteBefore: check.expected.utf16.count)]
    }

    func worthLearning(_ words: [String]) -> [String] {
        guard !field.keepsNothing, !textStaysHere else { return [] }
        guard let line = suggesting.line else { return words }
        return words.filter { !line.keepsFromLearning($0) }
    }

    func wordsRead(_ context: WireContext?, answering ask: UInt32) -> Bool {
        guard let words = suggesting.wordsAsked, words.ask == ask, let line = suggesting.line else { return false }
        suggesting.wordsAsked = nil
        send(autocompleteActions(line.read(context.flatMap { _ in autocompleteField() }, id: words.id)))
        return true
    }
}
