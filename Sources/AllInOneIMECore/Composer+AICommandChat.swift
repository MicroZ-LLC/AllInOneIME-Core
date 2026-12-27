import Foundation

extension Composer {
    public var isAIChat: Bool { isQuestionChat && activeCommand != .question }

    var sentWords: String { words(of: sentText, for: activeCommand ?? draftCommand) }

    func words(of text: String, for command: Command?) -> String {
        guard let command, command.preset != nil else { return text }
        return WritingMode.parse(command, text, trigger: triggerWhileOn, offered: otherName(of: command)).text
    }

    private func otherName(of command: Command) -> String? { command.preset.flatMap { Command.preset($0.other, in: commands)?.name } }

    func keepingTheSecondName(of text: String, _ change: (String) -> String) -> String {
        let words = words(of: text, for: draftCommand)
        guard words != text, let trigger = triggerWhileOn, let other = draftCommand.flatMap(otherName) else { return change(text) }
        return (trigger + other + " " + change(words)).trimmingCharacters(in: .whitespaces)
    }

    private static func isUnchanged(_ version: String, from original: String) -> Bool {
        let written = version.trimmingCharacters(in: .whitespacesAndNewlines),
            typed = original.trimmingCharacters(in: .whitespacesAndNewlines)
        return [typed, typed + ".", typed + "。"].contains(written)
    }

    func aiChatMemo(_ source: ChatMemo.Source, _ written: [QuestionChat.Round], original: String, complete: Bool) -> ChatMemo {
        var rounds: [QuestionChat.Round] = [], picks: [Choice] = [], latestStart = 0, places: [[Int]] = []
        for (index, round) in written.enumerated() {
            let latest = index == written.count - 1, done = complete || !latest
            var parsed = AICommand.round(question: round.question, written: round.answer, complete: done)
            var seen: Set<String> = []
            let shown = parsed.versions.enumerated().filter { place, version in
                let incoming = !done && place == parsed.versions.count - 1
                let text = AICommand.labelled(version).text
                return incoming || !(index == 0 && Self.isUnchanged(text, from: original)) && seen.insert(text.wordingKey).inserted
            }
            parsed.versions = shown.map(\.element)
            places.append(shown.map(\.offset))
            if latest { latestStart = picks.count }
            for (place, version) in parsed.versions.enumerated() {
                let finished = done || place < parsed.versions.count - 1
                picks.append(
                    Choice(
                        label: latest && !source.answering ? String(place + 1) : "", kind: .version,
                        text: AICommand.labelled(version).text, isComplete: finished))
            }
            rounds.append(parsed)
        }
        let latestVersion = picks.indices.dropFirst(latestStart).first { Self.picks(picks[$0]) }
        var defaultPick = latestVersion ?? latestStart
        if refinements.isEmpty {
            picks.append(Choice(label: source.answering ? "" : "0", kind: .original, text: original, isComplete: true))
            if latestVersion == nil { defaultPick = picks.count - 1 }
        }
        return ChatMemo(
            source: source, rounds: rounds, picks: picks, latestStart: latestStart, defaultPick: defaultPick,
            places: places)
    }

    func refinable(_ start: Effect, command: Command, input: String) -> Refinement.Request? {
        switch start {
        case .startPlan where command.isAICommand:
            return command.preset != nil ? .writing(command, input: input) : .command(command, input: input)
        case let .startConversion(input, _): return .writing(command, input: input)
        case let .startCommand(command, input, _) where command.kind == .generate: return .command(command, input: input)
        default: return nil
        }
    }

    func aiFirstRoundFailed(_ message: String) -> [Effect]? {
        guard activeCommand?.isAICommand == true, refineRequest != nil, refinements.isEmpty, chatIsAnswering else { return nil }
        dropNextQuestion()
        result = .empty
        refineError = message
        highlightOverride = nil
        phase = .choosing
        return [.showPanel]
    }

    var editChoices: [Choice] {
        let original = originalText
        var out = [Choice(label: "0", kind: .original, text: original, isComplete: true)]
        var shownWordings: Set<String> = []
        for line in result.versions {
            if line.isComplete, Self.isUnchanged(line.text, from: original) || !shownWordings.insert(line.text.wordingKey).inserted {
                continue
            }
            out.append(Choice(label: String(out.count), kind: .version, text: line.text, isComplete: line.isComplete))
        }
        return out
    }

    func retryAICommand() -> [Effect]? {
        guard aiFirstRoundFailedShown else { return nil }
        return startAction().effects
    }

    private var aiFirstRoundFailedShown: Bool {
        isAIChat && phase == .choosing && refinements.isEmpty && result.versions.isEmpty
    }

    func aiChatEmptyReturn() -> [Effect]? {
        guard isAIChat, phase == .choosing, !aiFirstRoundFailedShown, replyState.followUp == nil,
            refineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !(engine?.snapshot().isComposing ?? false)
        else { return nil }
        return commitChatPick(chatInsertChoice)
    }
}
