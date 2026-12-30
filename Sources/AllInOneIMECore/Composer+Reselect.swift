import Foundation

extension Composer {
    func withReselect(_ rows: [OneAt.Action], text: String, letters: String?) -> [OneAt.Action] {
        guard text.isEmpty, letters == nil, selectionFits, let selected = selection?.text, reselection.isOn(),
            let kind = HanSelection(selected)
        else { return rows }
        if let step = reselection.step { return reselectRows(at: step, of: kind) }
        switch kind {
        case let .word(word):
            let found = reselection.found(for: word, near: false).prefix(Reselection.shownFirst)
            return found.map { .reselect(.homophone($0)) } + rows + [.reselect(.more)] + (word.count > 1 ? [.reselect(.characters)] : [])
        case let .sentence(pieces):
            return pieces.contains(where: HanSelection.isHan) ? rows + [.reselect(.words)] : rows
        }
    }

    private func reselectRows(at step: Reselection.Step, of kind: HanSelection) -> [OneAt.Action] {
        switch (step, kind) {
        case let (.all, .word(word)):
            return reselection.found(for: word, near: true).map { .reselect(.homophone($0)) }
        case let (.piece(index), _) where reselection.pieces.indices.contains(index):
            return reselection.found(for: reselection.pieces[index], near: true).map { .reselect(.homophone($0)) }
        default:
            let changed: [OneAt.Action] = reselection.picked.isEmpty ? [] : [.reselect(.putBack(reselection.changed))]
            return changed
                + reselection.pieces.enumerated().filter { HanSelection.isHan($0.element) }.map {
                    .reselect(.piece($0.offset, reselection.picked[$0.offset]?.text ?? $0.element))
                }
        }
    }

    func doReselect(_ row: ReselectRow) -> [Effect] {
        switch row {
        case let .homophone(found):
            if case let .piece(index) = reselection.step {
                reselection.picked[index] = found
                return reselectStep(.pieces)
            }
            return putReselected(found.text, learning: [found])
        case .more:
            return reselectStep(.all)
        case .words:
            guard let selected = selection?.text, case let .sentence(pieces) = HanSelection(selected) else { return [] }
            reselection.pieces = pieces
            return reselectStep(.pieces)
        case .characters:
            guard let selected = selection?.text, case let .word(word) = HanSelection(selected) else { return [] }
            reselection.pieces = word.map { String($0) }
            return reselectStep(.pieces)
        case let .piece(index, _):
            return reselectStep(.piece(index))
        case let .putBack(text):
            return putReselected(text, learning: pickedWords)
        }
    }

    private var pickedWords: [Homophone] {
        let picked = reselection.picked
        guard let selected = selection?.text, case .word = HanSelection(selected) else {
            return picked.sorted { $0.key < $1.key }.map(\.value)
        }
        let spelling = reselection.pieces.enumerated().flatMap {
            picked[$0.offset]?.spelling ?? HanReadings.spellings(of: $0.element).first ?? []
        }
        return [Homophone(text: reselection.changed, spelling: spelling)]
    }

    func leaveReselectStep() -> [Effect]? {
        guard selection != nil else { return nil }
        switch reselection.step {
        case .piece?: return reselectStep(.pieces)
        case .all?, .pieces?:
            reselection.reset()
            return reselectStep(nil)
        case nil: return nil
        }
    }

    private func reselectStep(_ step: Reselection.Step?) -> [Effect] {
        reselection.step = step
        oneAtCache = nil
        return [.showPanel]
    }

    private func putReselected(_ text: String, learning found: [Homophone]) -> [Effect] {
        let effects = replaceSelection(with: text)
        if !effects.isEmpty { reselection.learn(found) }
        return effects
    }
}
