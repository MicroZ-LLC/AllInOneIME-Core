import Foundation

extension Composer {
    public var questionQuery: String? {
        guard remembersQuestions, !isLevelTwo, voice == .off, !engineState.isComposing, selection == nil,
            draftCommand == .question
        else { return nil }
        return sentText
    }

    public var questionMatches: [QuestionHistory.Entry] {
        guard let query = questionQuery, !questionHistory.entries.isEmpty else { return [] }
        return questionHistory.matching(query)
    }

    public var questionHighlight: Int? {
        guard let pick = questionPick, pick.draft == draft, pick.index < questionMatches.count else { return nil }
        return pick.index
    }

    public var questionDigitsPick: Bool { commandAtStart(of: draft)?.content == draft.endIndex && !questionMatches.isEmpty }

    func handleQuestionKey(_ event: KeyEvent) -> Response? {
        let plain = event.modifiers.subtracting(.capsLock).isEmpty
        if event.key == .arrow(.up) || event.key == .arrow(.down), plain,
            let moved = moveQuestionRows(up: event.key == .arrow(.up))
        {
            return .consumed(moved)
        }
        if event.key == .tab, plain, !questionAskRows.isEmpty { return .consumed(actionKeyPressed() ?? []) }
        let found = questionMatches
        guard !found.isEmpty, event.modifiers.subtracting(.capsLock).isEmpty else { return nil }
        switch event.key {
        case .arrow(.up), .arrow(.down):
            let up = event.key == .arrow(.up)
            let next = questionHighlight.map { ($0 + (up ? -1 : 1) + found.count) % found.count } ?? (up ? found.count - 1 : 0)
            questionPick = (next, draft)
            return .consumed([.showPanel])
        case .space where actionKey == .space:
            guard let index = questionHighlight else { return nil }
            return .consumed(showSavedAnswer(at: index))
        default:
            break
        }
        if questionDigitsPick, let text = event.printableText, text.count == 1, let c = text.first, c.isASCII,
            let n = c.wholeNumberValue, n >= 1, found.indices.contains(n - 1)
        {
            return .consumed(showSavedAnswer(at: n - 1))
        }
        return nil
    }

    func showSavedAnswer(at index: Int) -> [Effect] {
        let found = questionMatches
        guard found.indices.contains(index), let command = draftCommand else { return [] }
        let entry = found[index]
        recalled = (entry, draft)
        questionPick = (index, draft)
        cursorTail = ""
        draft = "\(commandTrigger)\(command.name) " + entry.question
        result = ConversionResult(versions: [CandidateLine(entry.answer, isComplete: true)])
        loadThread(entry, command: command)
        searchResults = []
        pendingReminder = nil
        highlightOverride = nil
        activeCommand = command
        phase = .choosing
        return [.updateMarkedText, .showPanel]
    }

    func reaskQuestion() -> [Effect] {
        guard recalled != nil else { return [] }
        if let refusal = aiRefusal() { return [.notice(refusal), .showPanel] }
        recalled = nil
        questionPick = nil
        result = .empty
        activeCommand = nil
        draftHasOutsideText = true
        setLevelOnePhase()
        return startAction(saved: true).effects.map {
            if case let .startCommand(command, input, id) = $0, command == .question { return .reask(command, input: input, id: id) }
            return $0
        }
    }
}
