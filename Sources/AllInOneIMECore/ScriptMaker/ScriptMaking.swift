import Foundation

struct ScriptMaking {
    let work: ScriptMaker.Work
    let ask: ScriptMaker.Asker
    let run: ScriptMaker.Runner
    let progress: ScriptMaker.Progress
    private var answers = 0
    private var lastResult: String?

    private enum Finding {
        case ready(ScriptMaker.Ready)
        case wrong(ScriptMaker.Ready)
        case broken(String)
    }

    private enum Reply {
        case draft(ScriptDraft)
        case keep
    }

    init(
        work: ScriptMaker.Work, ask: @escaping ScriptMaker.Asker, run: @escaping ScriptMaker.Runner,
        progress: @escaping ScriptMaker.Progress
    ) {
        self.work = work
        self.ask = ask
        self.run = run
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
        let first = ConverseRequest.Message(role: "user", text: ScriptPrompt.first(work.idea))
        guard let current = work.current, let change = work.change else { return [first] }
        return [
            first, .init(role: "assistant", text: ScriptPrompt.text(of: current)),
            .init(role: "user", text: ScriptPrompt.change(change)),
        ]
    }

    private var goal: String {
        let first = ScriptPrompt.first(work.idea)
        return work.change.map { first + "\nThen I asked for this change: " + $0 } ?? first
    }

    private func reply(to answer: String, _ feedback: String) -> [ConverseRequest.Message] {
        [.init(role: "user", text: goal), .init(role: "assistant", text: answer), .init(role: "user", text: feedback)]
    }

    private mutating func settle(_ first: ScriptDraft) async throws -> ScriptMaker.Outcome {
        var draft = first
        while true {
            guard Set(draft.hosts).isSubset(of: work.allowed) else { return .needsNetwork(draft) }
            await progress(.trying)
            let feedback: String, kept: ScriptMaker.Ready?
            switch try await examine(draft) {
            case let .ready(ready): return .ready(ready)
            case let .wrong(ready):
                lastResult = ready.example.result
                (feedback, kept) = (ScriptPrompt.mismatch(got: ready.example.result, idea: work.idea), ready)
            case let .broken(reason):
                lastResult = reason
                (feedback, kept) = (ScriptPrompt.fix(reason), nil)
            }
            guard answers < ScriptMaker.mostAnswers else { throw ScriptMaker.Failure.notRight(ScriptPrompt.clipped(lastResult ?? "")) }
            await progress(.fixing)
            let messages = reply(to: ScriptPrompt.text(of: draft), feedback)
            switch try await next(messages, canKeep: kept != nil) {
            case let .draft(fixed): draft = fixed
            case .keep:
                guard let kept else { throw ScriptMaker.Failure.unreadable }
                return .ready(kept)
            }
        }
    }

    private mutating func next(_ messages: [ConverseRequest.Message], canKeep: Bool) async throws -> Reply {
        var messages = messages
        while answers < ScriptMaker.mostAnswers {
            try Task.checkCancellation()
            answers += 1
            let text = try await ask(messages)
            do {
                switch try ScriptAnswer.read(text, typesLatin: work.idea.typesLatin) {
                case let .draft(draft): return .draft(named(draft))
                case .keep where canKeep: return .keep
                case .keep: throw ScriptAnswer.Problem(reason: "write the script")
                case let .cannot(reason): throw ScriptMaker.Failure.cannot(reason)
                }
            } catch let problem as ScriptAnswer.Problem {
                messages = reply(to: ScriptPrompt.clippedAnswer(text), ScriptPrompt.fix(problem.reason))
            }
        }
        if let lastResult { throw ScriptMaker.Failure.notRight(ScriptPrompt.clipped(lastResult)) }
        throw ScriptMaker.Failure.unreadable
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
        case let .failure(refusal): return .broken("for \"\(work.idea.typed)\" it failed with: \(refusal.message)")
        }
        var others: [ScriptMaker.Trial] = []
        for typed in draft.tries {
            switch try await attempt(draft, typed) {
            case let .success(trial): others.append(trial)
            case let .failure(refusal) where refusal.isCrash: return .broken("for \"\(typed)\" it failed with: \(refusal.message)")
            case .failure: continue
            }
        }
        let matches = work.change != nil || Self.same(example.result, work.idea.wanted)
        let ready = ScriptMaker.Ready(draft: draft, example: example, matches: matches, others: others)
        return matches ? .ready(ready) : .wrong(ready)
    }

    private struct Refusal: Error {
        var message: String
        var isCrash: Bool
    }

    private func attempt(_ draft: ScriptDraft, _ typed: String) async throws -> Result<ScriptMaker.Trial, Refusal> {
        do {
            let result = ScriptIdea.trimmed(try await run(draft, typed))
            guard !result.isEmpty else { return .failure(Refusal(message: "it returned nothing", isCrash: true)) }
            return .success(ScriptMaker.Trial(typed: typed, result: result))
        } catch {
            try Task.checkCancellation()
            guard case let CommandRunner.RunError.failed(_, message) = error else {
                if case CommandRunner.RunError.notFound = error { throw error }
                return .failure(Refusal(message: UIText.describe(error), isCrash: true))
            }
            return .failure(Refusal(message: message, isCrash: Self.isCrash(message)))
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
