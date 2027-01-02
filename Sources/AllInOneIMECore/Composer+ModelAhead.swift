import Foundation

extension Composer {
    public var modelAhead: String? {
        if let command = draftCommand, InputSession.asksTheModel(command) { return command.name }
        if let (text, letters) = oneAt {
            guard !text.isEmpty || letters != nil || selection != nil else { return nil }
            let (rows, row) = (oneAtRows, oneAtHighlighted)
            guard rows.indices.contains(row), let command = InputSession.asksTheModel(rows[row]) else { return nil }
            return command.name
        }
        if paletteQuery != nil {
            let (matches, row) = (paletteMatches, paletteHighlighted)
            if matches.indices.contains(row), InputSession.asksTheModel(matches[row]) { return matches[row].name }
        }
        return translateMode != nil ? InputSession.translateAsYouType : nil
    }

    public var warmsConnectionAhead: Bool { modelAhead != nil && modelAhead != InputSession.translateAsYouType }

    public var questionAhead: Bool {
        let typed = oneAtHighlighted == 0 ? oneAt?.text : nil
        return !isLevelTwo && modelAhead == Command.question.name && InputSession.questionAhead(typed, selected: selection != nil)
    }
}
