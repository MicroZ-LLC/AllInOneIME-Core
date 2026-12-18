import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 4b of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of the round-4 fix (`git diff 83c8689..e64847d`, MicroZ-LLC/AllInOneIME-Core#11), finding A. Written by an
// independent test author; the implementer may not edit them.
//
// Finding A, "a command can run without confirmation" (`ICloudSync.writeConfig` → `AIConfig.writing` → `following` →
// `ICloudSync.marks`). Since round 4 every writer's marks of the custom commands awaiting confirmation
// (`unconfirmedCommands`, decision 26) go into config.json as that writer's change of them: the file's marks, with what
// the writer added or took away between what it read (`old`) and what it writes (`new`). The run's own write goes the
// same way, but the run's marks are no change: they are the whole set, worked out from the commands the file will hold
// and the approvals it holds (`writeConfig`, `marked`). B has `jira` (A's) awaiting confirmation: its mark M. A edits only
// jira's summary (or its icon), not its program, and syncs. B's run reads config.json (jira, M); before the run writes,
// Settings on B deletes jira (the file: no jira, no M). The run's merge brings jira back (an edit made on another Mac
// beats a deletion, round 1: `keepingChanges`), and the run's marks are [M]; but M is in what the run read and in what it
// writes, no change, and the file has none: none is written. jira is in B's file unmarked, a suggestion source whose
// program B never approved; every later run takes it for one B runs (`Config.unconfirmed(after:)`). At 83c8689 the run
// wrote the marks whole, M with them. Round 3's `deleteJira × beforeTheRunsWrite` doesn't meet it: A didn't edit jira
// there, so the delete held.
// Decided (round 3's words, which this keeps): the marks follow from the commands the file ends with and the approvals it
// holds when the run writes. A `suggestions` command whose program B never approved is marked, whatever Settings saved
// meanwhile. Whether jira comes back or stays deleted is the merge's (the tests take either); unmarked, it never runs.
//
// The rig is round 3's (`ConfirmationPair`, `CommandAction`, `SaveMoment`, `ProbeMac.sync(at:saving:_:)`). Nothing here
// touches iCloud, the user's config or the network.

/// What A changes in `jira` (awaiting confirmation on B), its program aside.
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
    /// A changes `jira` (`change`) and syncs at 10; Settings on B deletes `jira` at `moment` of B's run at 11. Settings is
    /// a window open on B before the run; the Delete reads the file first (`CommandAction.perform`).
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

    /// What runs on B, and jira's mark, as a failure message says them.
    static func onB(_ p: ConfirmationPair) -> String {
        let jira = p.b.command("jira").map { "jira (\($0.argv ?? []), summary \($0.summary ?? "-"), icon \($0.icon ?? "-"))" } ?? "no jira"
        return "\(jira); runs \(p.b.runs); marks \(p.b.config.unconfirmedCommands.map { "\($0.name) \($0.argv)" })"
    }

    /// The review's case: A edits jira's summary (or its icon) and syncs; Settings on B deletes jira between the run's
    /// read and its write. Today jira comes back unmarked, and its program, never approved on B, runs there.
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

    // MARK: - Must not change (pass today)

    /// A gives jira a new program: the run's mark of it is one the run added (not in what it read), and it is written.
    @Test func aCommandAnotherMacGaveANewProgramStillAwaitsConfirmationWhenSettingsDeletesItDuringTheRun() throws {
        let p = try Self.aDeleteMeetsAnEdit("r4b-deleteReprogrammed", .beforeTheRunsWrite) { $0.argv = ConfirmationPair.jiraEdited }
        if let jira = p.b.command("jira") {
            expectProbe(p.b.config.awaitsConfirmation(jira), "jira, with A's new program, awaits confirmation on B (\(Self.onB(p)))")
        }
        expectProbe(p.b.runs == ["notes", "todo"], "only B's own run on B (\(Self.onB(p)))")
        p.settle(from: 12)
        expectProbe(p.b.runs == ["notes", "todo"], "after more runs: only B's own run on B (\(Self.onB(p)))")
    }

    /// The same Delete and A's edit, the Delete not between the run's read and its write: jira never runs on B.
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
