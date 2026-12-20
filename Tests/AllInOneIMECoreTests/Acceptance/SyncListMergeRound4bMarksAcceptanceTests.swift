import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum JiraEdit: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case summary
    case icon

    var testDescription: String { rawValue }

    func apply(_ command: inout CustomCommand) {
        switch self {
        case .summary: command.summary = "Our Jira issues"
        case .icon: command.icon = "ladybug"
        }
    }
}

@Suite(.serialized)
struct SyncListMergeRound4bMarksAcceptanceTests {
    static func aDeleteMeetsAnEdit(_ name: String, _ moment: SaveMoment, _ change: @escaping (inout CustomCommand) -> Void) throws -> ConfirmationPair {
        let p = try ConfirmationPair(name)
        let jira = try #require(p.b.command("jira"), "setup: jira on B: \(p.b.commands)")
        try #require(p.b.config.awaitsConfirmation(jira), "setup: jira awaits confirmation on B")
        p.aChanges { $0.update("jira", change) }
        let store = SettingsStore(configURL: p.b.engine.configURL)
        let run = try p.b.sync(at: pt(11), saving: { CommandAction.deleteJira.perform(on: store) }, moment)
        try #require(run.saved, "setup: Settings deleted jira on B (\(moment))")
        return p
    }

    static func onB(_ p: ConfirmationPair) -> String {
        let jira = p.b.command("jira").map { "jira (\($0.argv ?? []), summary \($0.summary ?? "-"), icon \($0.icon ?? "-"))" } ?? "no jira"
        return "\(jira); runs \(p.b.runs); marks \(p.b.config.unconfirmedCommands.map { "\($0.name) \($0.argv)" })"
    }

    @Test(arguments: JiraEdit.allCases)
    func aCommandAnotherMacEditedStillAwaitsConfirmationWhenSettingsDeletesItDuringTheRun(_ edit: JiraEdit) throws {
        let p = try Self.aDeleteMeetsAnEdit("r4b-deleteEdited-\(edit)", .beforeTheRunsWrite, edit.apply)
        let who = "A edited jira's \(edit), Settings on B deleted jira between the run's read and its write"
        if let jira = p.b.command("jira") {
            expectProbe(p.b.config.awaitsConfirmation(jira), "\(who): jira, back on B, awaits confirmation there (\(Self.onB(p)))")
        }
        expectProbe(p.b.runs == ["notes", "todo"], "\(who): only B's own run on B, jira-list never (\(Self.onB(p)))")
        p.settle(from: 12)
        expectProbe(p.b.runs == ["notes", "todo"], "\(who), after more runs: only B's own run on B (\(Self.onB(p)))")
    }

    @Test func aCommandAnotherMacGaveANewProgramStillAwaitsConfirmationWhenSettingsDeletesItDuringTheRun() throws {
        let p = try Self.aDeleteMeetsAnEdit("r4b-deleteReprogrammed", .beforeTheRunsWrite) { $0.argv = ConfirmationPair.jiraEdited }
        if let jira = p.b.command("jira") {
            expectProbe(p.b.config.awaitsConfirmation(jira), "jira, with A's new program, awaits confirmation on B (\(Self.onB(p)))")
        }
        expectProbe(p.b.runs == ["notes", "todo"], "only B's own run on B (\(Self.onB(p)))")
        p.settle(from: 12)
        expectProbe(p.b.runs == ["notes", "todo"], "after more runs: only B's own run on B (\(Self.onB(p)))")
    }

    @Test(arguments: JiraEdit.allCases, SaveMoment.allCases.filter { $0 != .beforeTheRunsWrite })
    func aCommandAnotherMacEditedNeverRunsWhenSettingsDeletesItOutsideTheRunsWrite(_ edit: JiraEdit, _ moment: SaveMoment) throws {
        let p = try Self.aDeleteMeetsAnEdit("r4b-deleteEdited-\(edit)-\(moment)", moment, edit.apply)
        let who = "A edited jira's \(edit), Settings on B deleted jira \(moment)"
        if let jira = p.b.command("jira") {
            expectProbe(p.b.config.awaitsConfirmation(jira), "\(who): jira on B awaits confirmation (\(Self.onB(p)))")
        }
        expectProbe(p.b.runs == ["notes", "todo"], "\(who): only B's own run on B (\(Self.onB(p)))")
        p.settle(from: 12)
        expectProbe(p.b.runs == ["notes", "todo"], "\(who), after more runs: only B's own run on B (\(Self.onB(p)))")
    }
}
