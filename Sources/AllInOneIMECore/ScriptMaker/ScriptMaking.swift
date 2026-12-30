import Foundation

struct ScriptMaking {
    let work: ScriptMaker.Work
    let maker: ScriptMaker
    let progress: ScriptMaker.Progress
    private var answers = 0
    private var lastFailure = ScriptMaker.Failure.unreadable

    private enum Finding {
        case ready(ScriptMaker.Ready)
        case wrong(ScriptMaker.Ready)
        case broken(String, Refusal)
    }

    private enum Reply {
        case draft(ScriptDraft)
        case keep
    }

    init(work: ScriptMaker.Work, maker: ScriptMaker, progress: @escaping ScriptMaker.Progress) {
        self.work = work
        self.maker = maker
        self.progress = progress
    }

    mutating func start() async throws -> ScriptMaker.Outcome {
        await progress(.writing)
        guard case let .draft(draft) = try await next(opening, canKeep: false) else { throw ScriptMaker.Failure.unreadable }
        return try await settle(draft)
    }

    mutating func proceed(with draft: ScriptDraft) async throws -> ScriptMaker.Outcome {
        answers = 1
        return try await settle(draft)
    }

    private var opening: [ConverseRequest.Message] {
        guard let current = work.current, let request else { return [.init(role: "user", text: goal())] }
        let first = ConverseRequest.Message(role: "user", text: ScriptPrompt.first(work.idea))
        return [
            first, .init(role: "assistant", text: ScriptPrompt.text(of: current)),
            .init(role: "user", text: request),
        ]
    }

    private var request: String? {
        guard work.change != nil || !work.checks.isEmpty else { return nil }
        return ScriptPrompt.change(work.change, checks: work.checks)
    }

    private func goal(without shown: [ScriptCheck] = []) -> String {
        let first = ScriptPrompt.first(work.idea) + ScriptPrompt.held(work.checks.filter { !shown.contains($0) })
        return work.change.map { first + "\nThen I asked for this change: " + $0 } ?? first
    }

    private func reply(to answer: String, _ feedback: String, showing shown: [ScriptCheck]) -> [ConverseRequest.Message] {
        [.init(role: "user", text: goal(without: shown)), .init(role: "assistant", text: answer), .init(role: "user", text: feedback)]
    }

    private mutating func settle(_ first: ScriptDraft) async throws -> ScriptMaker.Outcome {
        var draft = first
        while true {
            guard Set(draft.hosts).isSubset(of: work.allowed) else { return .needsNetwork(draft) }
            await progress(.trying)
            let feedback: String, kept: ScriptMaker.Ready?
            var shown: [ScriptCheck] = []
            switch try await examine(draft) {
            case let .ready(ready): return .ready(ready)
            case let .wrong(ready):
                let sent = ready.failing.prefix(ScriptPrompt.mostMisses), room = ScriptPrompt.longestFeedback / max(1, sent.count)
                let misses = sent.map { ScriptMaker.Miss(check: $0.check, got: maker.clip($0.got, room)) }
                lastFailure = .notRight(misses.first?.got ?? "")
                shown = misses.map(\.check)
                (feedback, kept) = (ScriptPrompt.mismatch(misses), ready)
            case let .broken(typed, refusal):
                let message = maker.clip(refusal.message, ScriptPrompt.longestFeedback)
                lastFailure = .stops(message)
                (feedback, kept) = (ScriptPrompt.fix("for \"\(typed)\" it failed with: \(message)"), nil)
            }
            guard answers < ScriptMaker.mostAnswers else { throw lastFailure }
            await progress(.fixing)
            let messages = reply(to: ScriptPrompt.text(of: draft), feedback, showing: shown)
            switch try await next(messages, canKeep: kept != nil) {
            case let .draft(fixed): draft = fixed
            case .keep:
                guard let kept else { throw ScriptMaker.Failure.unreadable }
                return .ready(kept)
            }
        }
    }

    private mutating func next(_ messages: [ConverseRequest.Message], canKeep: Bool) async throws -> Reply {
        var sent = messages
        while answers < ScriptMaker.mostAnswers {
            try Task.checkCancellation()
            answers += 1
            let text = try await maker.ask(sent)
            do {
                switch try ScriptAnswer.read(text, typesLatin: work.idea.typesLatin) {
                case let .draft(draft): return .draft(named(draft))
                case .keep where canKeep: return .keep
                case .keep: throw ScriptAnswer.Problem(reason: "write the script")
                case let .cannot(reason): throw ScriptMaker.Failure.cannot(reason)
                }
            } catch let problem as ScriptAnswer.Problem {
                sent = retry(messages, answer: text, problem.reason)
            }
        }
        throw lastFailure
    }

    private func retry(_ messages: [ConverseRequest.Message], answer: String, _ reason: String) -> [ConverseRequest.Message] {
        guard messages.count > 1, let last = messages.last else {
            let shown = answer.isEmpty ? "…" : maker.clip(answer, ScriptAnswer.longestSource)
            return messages + [.init(role: "assistant", text: shown), .init(role: "user", text: ScriptPrompt.fix(reason))]
        }
        let request = last.content.map(\.text).joined(separator: "\n")
        return messages.dropLast() + [.init(role: "user", text: ScriptPrompt.again(request, reason))]
    }

    private func named(_ draft: ScriptDraft) -> ScriptDraft {
        guard let current = work.current else { return draft.renamed(avoiding: work.taken) }
        var changed = draft
        changed.manifest = current.manifest
        changed.manifest.summary = draft.manifest.summary
        changed.manifest.icon = draft.manifest.icon ?? current.manifest.icon
        changed.manifest.hosts = draft.hosts
        return changed
    }

    private func examine(_ draft: ScriptDraft) async throws -> Finding {
        let example: ScriptMaker.Trial
        switch try await attempt(draft, work.idea.typed) {
        case let .success(trial): example = trial
        case let .failure(refusal): return .broken(work.idea.typed, refusal)
        }
        var others: [ScriptMaker.Trial] = []
        var refused: [ScriptMaker.Trial] = []
        for typed in draft.tries {
            switch try await attempt(draft, typed) {
            case let .success(trial): others.append(trial)
            case let .failure(refusal) where refusal.isCrash: return .broken(typed, refusal)
            case let .failure(refusal): refused.append(.init(typed: typed, result: refusal.message))
            }
        }
        let failing = try await misses(draft, example)
        let ready = ScriptMaker.Ready(
            draft: draft, example: example, matches: failing.isEmpty, others: others, failing: failing, refused: refused)
        return failing.isEmpty ? .ready(ready) : .wrong(ready)
    }

    private func misses(_ draft: ScriptDraft, _ example: ScriptMaker.Trial) async throws -> [ScriptMaker.Miss] {
        var misses: [ScriptMaker.Miss] = []
        let first = ScriptCheck(typed: work.idea.typed, wanted: work.idea.wanted)
        if work.current == nil, !first.holds(example.result) { misses.append(.init(check: first, got: example.result)) }
        for check in work.checks where check != first || work.current != nil {
            switch try await attempt(draft, check.typed) {
            case let .success(trial): if !check.holds(trial.result) { misses.append(.init(check: check, got: trial.result)) }
            case let .failure(refusal) where check.isRefusal && !refusal.isCrash: continue
            case let .failure(refusal): misses.append(.init(check: check, got: refusal.message))
            }
        }
        return misses
    }

    private struct Refusal: Error {
        var message: String
        var isCrash: Bool
    }

    private func attempt(_ draft: ScriptDraft, _ typed: String) async throws -> Result<ScriptMaker.Trial, Refusal> {
        do {
            let result = ScriptIdea.trimmed(try await maker.run(draft, typed))
            guard !result.isEmpty else { return .failure(Refusal(message: tr("没有得到结果", "No result"), isCrash: true)) }
            return .success(ScriptMaker.Trial(typed: typed, result: result))
        } catch {
            try Task.checkCancellation()
            guard case let CommandRunner.RunError.failed(_, message) = error else {
                if case CommandRunner.RunError.notFound = error { throw error }
                return .failure(Refusal(message: UIText.describe(error), isCrash: true))
            }
            return .failure(Refusal(message: message.isEmpty ? UIText.describe(error) : message, isCrash: Self.isCrash(message)))
        }
    }

    static func isCrash(_ message: String) -> Bool {
        ["TypeError", "ReferenceError", "SyntaxError", "RangeError", "InternalError", "The plugin has no run", "run(input) must"]
            .contains(where: message.hasPrefix) || message.isEmpty
    }

    static func same(_ result: String, _ wanted: String) -> Bool {
        func lines(_ text: String) -> [String] {
            ScriptIdea.trimmed(text).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        }
        return lines(result) == lines(wanted)
    }
}
