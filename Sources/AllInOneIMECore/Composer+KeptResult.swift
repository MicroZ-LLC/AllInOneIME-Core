import Foundation

struct KeptLinks {
    let showing = KeptResultStore.Showing()
    var summary: () -> KeptResult.Summary? = { nil }
    var take: () -> Composer.ResultState? = { nil }
    var reopened: Composer.ResultState?
    var ticket: FieldTicket?
    var shown: (result: KeptResult, clears: Int)?
    var picked: Command?
    var isPrivate = false
    var inserted: InsertedResult?
}

extension Composer {
    struct ResultState: Equatable, Sendable {
        var draft: String
        var selection: Selection?
        var original: String
        var command: Command
        var request: Refinement.Request
        var refinements: [Refinement.Turn]
        var result: ConversionResult
        var conversation: QuestionConversation?
        var providerAnswered: String?
        var attachment: Attachment?
        var context: ReplyContext?
        var escapedPrompt: PromptText?
    }

    public var lastResult: () -> KeptResult.Summary? {
        get { replyState.kept.summary }
        set { replyState.kept.summary = newValue }
    }

    private var countedCommand: Command? {
        guard let command = activeCommand, command.kind == .convert || command.kind == .generate, recalled == nil, !modeTranslating
        else { return nil }
        return command
    }

    func putIn(_ text: String, isResult: Bool) -> [Effect] {
        replyState.kept.picked = isResult ? countedCommand : nil
        return typesResults ? finish(committing: "", selection: .replaced) + [.typeOut(text)] : finish(committing: text)
    }

    public var showsReopenedResult: Bool { replyState.kept.reopened != nil && isLevelTwo }

    var reopenedOriginal: String? { replyState.kept.reopened?.original }

    var askedSelectionText: String? { replyState.kept.reopened.map { $0.selection?.text } ?? selection?.text }

    var askedSelectionInUse: String? { replyState.kept.reopened.map { $0.selection?.text } ?? selectionInUse }

    var shownResult: (summary: KeptResult.Summary, state: ResultState)? {
        guard phase == .choosing, !modeTranslating, recalled == nil, let command = activeCommand,
            command.kind == .convert || command.kind == .generate, let request = refineRequest,
            !result.versions.isEmpty, result.versions.allSatisfy(\.isComplete)
        else { return nil }
        let state = ResultState(
            draft: draft,
            selection: replyState.kept.reopened.map(\.selection)
                ?? (selectionInUse == nil ? nil : selection),
            original: originalText, command: command, request: request, refinements: refinements,
            result: result, conversation: questionConversation, providerAnswered: providerAnswered,
            attachment: attachment, context: replyState.context, escapedPrompt: replyState.escapedPrompt)
        return (summary(of: command), state)
    }

    private func summary(of command: Command) -> KeptResult.Summary {
        if isQuestionChat {
            let versions = chatRounds.last?.versions.count ?? 0
            return KeptResult.Summary(command: command, count: max(versions, 1), isAnswer: versions == 0)
        }
        let count = command == .reply ? min(result.versions.count, ReplyParser.maxReplies) : result.versions.count
        return KeptResult.Summary(command: command, count: count, isAnswer: command == .reply)
    }

    func reopenLastResult() -> [Effect] {
        guard let state = replyState.kept.take() else { return [.showPanel] }
        oneAtReset()
        (replyState.ahead.done, replyState.frontDone) = (true, true)
        draft = state.draft
        cursorTail = ""
        activeCommand = state.command
        refineRequest = state.request
        refinements = state.refinements
        result = state.result
        questionConversation = state.conversation
        providerAnswered = state.providerAnswered
        attachment = state.attachment
        replyState.context = state.context
        replyState.escapedPrompt = state.escapedPrompt
        replyState.kept.reopened = state
        (refineText, refineError, highlightOverride, choicesTop) = ("", nil, nil, 0)
        phase = .choosing
        return [.updateMarkedText, .showPanel]
    }

    func handleReopenedKey(_ event: KeyEvent) -> Response? {
        guard showsReopenedResult, !handoffRequested, event.key == .escape,
            event.modifiers.subtracting(.capsLock).isEmpty
        else { return nil }
        return .consumed(finish(committing: "", selection: .kept))
    }
}
