import Foundation

public struct ScriptMaker: Sendable {
    public enum Step: Equatable, Sendable {
        case writing
        case trying
        case fixing
    }

    public struct Trial: Equatable, Sendable {
        public var typed: String
        public var result: String

        public init(typed: String, result: String) {
            self.typed = typed
            self.result = result
        }
    }

    public struct Miss: Equatable, Sendable {
        public var check: ScriptCheck
        public var got: String
    }

    public struct Ready: Equatable, Sendable {
        public var draft: ScriptDraft
        public var example: Trial
        public var matches: Bool
        public var others: [Trial]
        public var failing: [Miss]
        public var refused: [Trial]

        public init(
            draft: ScriptDraft, example: Trial, matches: Bool, others: [Trial] = [], failing: [Miss] = [],
            refused: [Trial] = []
        ) {
            self.draft = draft
            self.example = example
            self.matches = matches
            self.others = others
            self.failing = failing
            self.refused = refused
        }
    }

    public enum Outcome: Equatable, Sendable {
        case ready(Ready)
        case needsNetwork(ScriptDraft)
    }

    public enum Failure: Error, Equatable, InterfaceDescribedError {
        case onDeviceOnly
        case cannot(String)
        case unreadable
        case notRight(String)
        case stops(String)

        public var interfaceDescription: String? {
            switch self {
            case .onDeviceOnly:
                return tr(
                    "Apple 智能写不了脚本：在设置里换一个 AI 服务", "Apple Intelligence can't write scripts: pick another AI provider in the settings")
            case let .cannot(reason): return reason
            case .unreadable:
                return tr("AI 没写成能用的脚本：换个说法再试", "The AI didn't write a script that works: say it another way and try again")
            case let .notRight(result):
                return tr("AI 改了几次还是不对：\(result)", "Still not right after a few tries: \(result)")
            case let .stops(message):
                return tr("AI 改了几次，脚本还是出错：\(message)", "After a few tries the script still stops with an error: \(message)")
            }
        }
    }

    public struct Work: Sendable {
        public var idea: ScriptIdea
        public var change: String?
        public var current: ScriptDraft?
        public var checks: [ScriptCheck]
        public var taken: Set<String>
        public var allowed: Set<String>

        public init(
            idea: ScriptIdea, change: String? = nil, current: ScriptDraft? = nil, checks: [ScriptCheck] = [],
            taken: Set<String> = [], allowed: Set<String> = []
        ) {
            self.idea = idea
            self.change = change
            self.current = current
            self.checks = checks
            self.taken = taken
            self.allowed = allowed
        }
    }

    public typealias Asker = @Sendable ([ConverseRequest.Message]) async throws -> String
    public typealias Runner = @Sendable (ScriptDraft, String) async throws -> String
    typealias Clip = @Sendable (String, Int) -> String
    public typealias Progress = @Sendable (Step) async -> Void

    static let mostAnswers = 3

    let ask: Asker
    let run: Runner

    let clip: Clip

    public init(ask: @escaping Asker, run: @escaping Runner) {
        self.init(ask: ask, run: run) { ScriptPrompt.clipped($0, to: $1, hiding: AIConfig.keysOnly) }
    }

    init(ask: @escaping Asker, run: @escaping Runner, clip: @escaping Clip) {
        self.ask = ask
        self.run = run
        self.clip = clip
    }

    public func trial(_ draft: ScriptDraft, _ typed: String) async throws -> Trial {
        let typed = ScriptIdea.trimmed(typed)
        return Trial(typed: typed, result: ScriptIdea.trimmed(try await run(draft, typed)))
    }

    public func make(_ work: Work, progress: @escaping Progress = { _ in }) async throws -> Outcome {
        var work = work
        work.idea = work.idea.trimmed
        work.checks = work.checks.map(\.trimmed)
        if let problem = work.idea.problem ?? ScriptCheck.problem(work.checks) { throw problem }
        if let change = work.change {
            work.change = ScriptIdea.trimmed(change)
            guard work.change?.isEmpty == false else { throw ScriptIdea.Problem.empty }
            guard !ScriptIdea.isTooLong(work.change ?? "") else { throw ScriptIdea.Problem.tooLong }
        }
        work.allowed.formUnion(work.current?.hosts ?? [])
        var making = ScriptMaking(work: work, maker: self, progress: progress)
        return try await making.start()
    }

    public func proceed(with draft: ScriptDraft, _ work: Work, progress: @escaping Progress = { _ in }) async throws -> Outcome {
        var work = work
        work.idea = work.idea.trimmed
        work.checks = work.checks.map(\.trimmed)
        work.change = work.change.map(ScriptIdea.trimmed)
        work.allowed.formUnion(work.current?.hosts ?? [])
        work.allowed.formUnion(draft.hosts)
        var making = ScriptMaking(work: work, maker: self, progress: progress)
        return try await making.proceed(with: draft)
    }
}
