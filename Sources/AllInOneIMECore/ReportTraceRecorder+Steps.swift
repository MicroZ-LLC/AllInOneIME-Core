import Foundation

public struct ReportTraceState {
    var drafting = false
    var composing = false
    var command: Command?
    var candidates = 0
    var highlighted = 0
    var levelTwo = false
    public internal(set) var asking = false
    var trigger = false

    init() {}

    public init(_ composer: Composer) {
        if case .translating = composer.phase {
            asking = composer.activeCommand.map { $0.usesAI || ($0.kind == .report && composer.report.progress != .sending) } ?? true
        }
        (drafting, composing, command) = (!composer.draft.isEmpty, composer.isComposing, composer.draftCommand)
        (candidates, highlighted) = (composer.isLevelTwo ? 0 : composer.engineState.candidates.count, composer.engineState.highlighted)
        (levelTwo, trigger) = (composer.isLevelTwo, composer.draft == composer.commandTrigger)
    }
}

extension ReportTraceRecorder {
    public func typed(_ key: KeyEvent, _ before: ReportTraceState, at now: TimeInterval) {
        let keyClass = ReportTrace.KeyClass(key)
        record(.key(keyClass), at: now)
        guard before.candidates > 0, !before.levelTwo else { return }
        if keyClass == .space {
            record(.candidatePicked(before.highlighted), at: now)
        } else if keyClass == .digit, let digit = key.characters.first?.wholeNumberValue, (1...before.candidates).contains(digit) {
            record(.candidatePicked(digit - 1), at: now)
        }
    }

    public func changed(_ before: ReportTraceState, _ after: ReportTraceState, commits: [Int], at now: TimeInterval) {
        if !before.composing, after.composing { record(.draftOpened, at: now) }
        if before.command == nil, let command = after.command { record(.commandPicked(Self.kindName(command.kind)), at: now) }
        if !before.asking, after.asking { record(.aiStarted, at: now) }
        if after.candidates > 0, after.candidates != before.candidates { record(.candidatesShown(after.candidates), at: now) }
        for length in commits { record(.commit(length), at: now) }
        if before.composing, !after.composing { record(.draftClosed, at: now) }
    }

    @discardableResult
    public func triggered(_ before: ReportTraceState, _ after: ReportTraceState, at now: TimeInterval, paused: Bool) -> Bool {
        !before.drafting && after.trigger && triggered(at: now, paused: paused)
    }

    static func kindName(_ kind: Command.Kind) -> String {
        switch kind {
        case .convert: return "convert"
        case .generate: return "generate"
        case .terminal: return "terminal"
        case .search: return "search"
        case .run: return "run"
        case .agents: return "agents"
        case .settings: return "settings"
        case .note: return "note"
        case .reminder: return "reminder"
        case .link: return "link"
        case .message: return "message"
        case .report: return "report"
        case .snippet: return "snippet"
        }
    }
}
