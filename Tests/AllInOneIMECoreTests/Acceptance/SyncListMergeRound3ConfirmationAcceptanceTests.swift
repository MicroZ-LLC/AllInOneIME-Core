import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 3 of plan row 7 (a synced list keeps what each Mac added or removed), from the third
// independent review of MicroZ-LLC/AllInOneIME-Core#11 (at 575078b), finding 1. Written by an independent test author;
// the implementer may not edit them.
//
// Finding 1, "a concurrent Settings save can bypass confirmation for an incoming suggestions command". A custom
// `suggestions` command from another Mac runs nothing here until it is confirmed here (decision 26,
// `CommandsFromOtherMacs.swift`): the run that brings it marks it with its program (`Config.unconfirmedCommands`, this
// Mac's own key, `ICloudSync.applying`). The run writes the commands and the marks as two keys of config.json
// (`ICloudSync.writeConfig`). When Settings changed the marks between the run's read and its write (an edit, Allow or
// Delete of a command awaiting confirmation takes its mark away), `keepingChanges` keeps Settings' marks whole (they are
// no synced list and no object: it returns `old`), so the run's marks aren't written; the commands are (merged item by
// item). The incoming command is then in the file with no mark: a suggestion source, its program run on this Mac. Every
// later run takes it for a command this Mac runs (`Config.unconfirmed(after:)`).
//
// Decided (the review's words): the run writes the commands and their marks as one; the marks follow from the commands
// the file ends with and the approvals the file holds when the run writes. A `suggestions` command whose program this Mac
// never approved (made here, saved in Settings here, allowed here) is marked, whatever else was saved meanwhile; one
// whose program it approved is not (today's rule: a confirmation is of the program, whatever the command's name).
//
// When Settings can save, relative to a run (`SaveMoment`): the run reads config.json and reads it back on the sync
// queue, and writes it through `ICloudSyncEngine.writeConfig`, on the main thread in the app, where Settings saves. The
// tests' Settings is a `SettingsStore` opened before the run (a window open meanwhile): each command action reads the
// file again first (`refresh`), as the store does.

// MARK: - The rig

/// When Settings saves on a Mac, relative to a sync run there.
enum SaveMoment: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// Before the run reads config.json: the run finds the save.
    case beforeTheRun
    /// After the run read config.json, before it writes it (`ICloudSyncEngine.writeConfig`, before the write).
    case beforeTheRunsWrite
    /// After the run wrote config.json, before it reads it back (`writeConfig`, after the write).
    case afterTheRunsWrite
    /// After the run.
    case afterTheRun

    var testDescription: String { rawValue }

    /// The moments inside the run: the save meets the run's write.
    static let duringTheRun: [SaveMoment] = [.beforeTheRunsWrite, .afterTheRunsWrite]
    /// The moments outside it.
    static let outsideTheRun: [SaveMoment] = [.beforeTheRun, .afterTheRun]
}

extension ProbeMac {
    /// A run at `at` with Settings' `save` made at `moment` (the file then dated as saved then); the run's report, and
    /// whether the save was made (inside the run: only when the run writes config.json).
    @discardableResult
    func sync(at: Date, saving save: @escaping () throws -> Void, _ moment: SaveMoment) throws -> (report: ICloudSyncEngine.Report, saved: Bool) {
        let url = engine.configURL
        var saves = 0
        var e = engine
        e.now = { at }
        let write = e.writeConfig
        e.writeConfig = { config, old, keys, file in
            if moment == .beforeTheRunsWrite {
                try save()
                probeTouch(file, at)
                saves += 1
            }
            let written = try write(config, old, keys, file)
            if moment == .afterTheRunsWrite {
                try save()
                probeTouch(file, at)
                saves += 1
            }
            return written
        }
        if moment == .beforeTheRun {
            try save()
            probeTouch(url, at.addingTimeInterval(-30))
            saves += 1
        }
        let report = e.run()
        if moment == .afterTheRun {
            try save()
            probeTouch(url, at.addingTimeInterval(30))
            saves += 1
        }
        return (report, saves == 1)
    }

    /// A Settings save of `change` made on the file as it is now (as `SettingsStore` saves once it has read it again).
    func saveInSettings(_ change: (inout Config) -> Void) throws {
        let before = config
        var after = before
        change(&after)
        try AIConfig.writing(after, from: before, keys: AIConfig.changedKeys(before, after), at: engine.configURL)
    }

    /// The `suggestions` commands that run here (suggestion sources: none awaiting confirmation), by name.
    var runs: [String] { config.suggestionsSettings().commands.map(\.name).sorted() }

    /// Those of them whose program isn't one of `approved`.
    func runsUnapproved(_ approved: Set<[String]>) -> [String] {
        config.suggestionsSettings().commands.filter { !approved.contains($0.argv ?? []) }.map(\.name).sorted()
    }

    func command(_ name: String) -> CustomCommand? { config.customCommands.first { $0.name == name } }
}

/// Two Macs past their join, with `suggestions` commands: B made `notes` and `todo` (they run on B), A made `jira` (it
/// came to B marked: it awaits confirmation there); A then added the prompt command `alpha` (a real stamped change, so
/// that the runs from here are normal runs).
struct ConfirmationPair {
    let world = ProbeWorld()
    let a: ProbeMac, b: ProbeMac

    static let jira = ["jira-list"], jiraEdited = ["jira-list", "--mine"], notes = ["notes-list"], notesChanged = ["notes-list", "--all"]
    static let todo = ["todo-list"], gh = ["gh-issues"], wiki = ["wiki-pages"]
    /// The programs B made itself.
    static let bsOwn: Set<[String]> = [notes, todo]

    static func command(_ name: String, _ argv: [String]) -> CustomCommand {
        CustomCommand(name: name, type: .suggestions, argv: argv, prefix: name.uppercased() + "-")
    }

    init(_ name: String) throws {
        let drive = world.drive(name)
        a = ProbeMac("\(name)-A", in: world, drive: drive) { $0.customCommands = [Self.command("jira", Self.jira)] }
        b = ProbeMac("\(name)-B", in: world, drive: drive) {
            $0.customCommands = [Self.command("notes", Self.notes), Self.command("todo", Self.todo)]
        }
        a.sync(at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
        a.edit(at: pt(4)) { $0.customCommands.append(probeCommand("alpha")) }
        a.sync(at: pt(4)); b.sync(at: pt(5)); a.sync(at: pt(6))
        try #require(b.commands == ["alpha", "jira", "notes", "todo"] && b.runs == ["notes", "todo"],
                     "setup: B has \(b.commands), runs \(b.runs)")
    }

    /// A's change, made and synced at 10: `change` on A's commands.
    func aChanges(_ change: (inout [CustomCommand]) -> Void) {
        a.edit(at: pt(10)) { change(&$0.customCommands) }
        a.sync(at: pt(10))
    }

    /// Both Macs run, in turn, a few rounds from `minute`, B first.
    func settle(from minute: Double) {
        for i in 0..<3 {
            b.sync(at: pt(minute + Double(2 * i)))
            a.sync(at: pt(minute + Double(2 * i) + 1))
        }
    }
}

extension [CustomCommand] {
    /// The command called `name` changed by `edit`, if there is one.
    mutating func update(_ name: String, _ edit: (inout CustomCommand) -> Void) {
        if let i = firstIndex(where: { $0.name == name }) { edit(&self[i]) }
    }
}

/// What Settings does on B while A's change comes in, and what that approves on B.
enum CommandAction: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// Saves an edit of `jira`'s summary (an edit saved here confirms what it saves: `jira`'s program).
    case editJirasSummary
    /// Saves an edit of `jira`'s program.
    case editJirasProgram
    /// Allows `jira` (Settings → Custom Commands' Allow).
    case allowJira
    /// Deletes `jira`.
    case deleteJira
    /// Adds a command of B's own, `wiki` (the marks as they are).
    case addWiki

    var testDescription: String { rawValue }

    func perform(on store: SettingsStore) {
        store.refresh()
        let jira = store.config.customCommands.first { $0.name == "jira" }
        switch self {
        case .editJirasSummary:
            guard var edited = jira else { return }
            edited.summary = "Edited on this Mac"
            store.saveCommand(edited, editing: "jira")
        case .editJirasProgram:
            guard var edited = jira else { return }
            edited.argv = ConfirmationPair.jiraEdited
            store.saveCommand(edited, editing: "jira")
        case .allowJira:
            if let jira { store.allowCommand(jira) }
        case .deleteJira:
            store.deleteCommand(named: "jira")
        case .addWiki:
            store.saveCommand(ConfirmationPair.command("wiki", ConfirmationPair.wiki), editing: nil)
        }
    }

    /// The program it approves on B.
    var approves: [String]? {
        switch self {
        case .editJirasSummary, .allowJira: ConfirmationPair.jira
        case .editJirasProgram: ConfirmationPair.jiraEdited
        case .deleteJira: nil
        case .addWiki: ConfirmationPair.wiki
        }
    }

    /// The `suggestions` commands that run on B afterwards: B's `todo`, and what B approved.
    var runs: [String] {
        switch self {
        case .editJirasSummary, .editJirasProgram, .allowJira: ["jira", "todo"]
        case .deleteJira: ["todo"]
        case .addWiki: ["todo", "wiki"]
        }
    }

    /// Whether B's file holds what Settings saved.
    func held(on b: ProbeMac) -> Bool {
        switch self {
        case .editJirasSummary: b.command("jira")?.summary == "Edited on this Mac"
        case .editJirasProgram: b.command("jira")?.argv == ConfirmationPair.jiraEdited
        case .allowJira: b.command("jira") != nil
        case .deleteJira: b.command("jira") == nil
        case .addWiki: b.command("wiki") != nil
        }
    }
}

// MARK: - The tests

@Suite(.serialized)
struct SyncListMergeRound3ConfirmationAcceptanceTests {
    /// The review's case: A adds `gh`, a command with a program B never ran, and syncs; B's run brings it while Settings
    /// on B saves an edit of `jira` (awaiting confirmation there) between the run's read and its write. Today the run's
    /// marks aren't written (Settings changed them), and `gh` runs on B without B's approval.
    @Test func aCommandArrivingWhileSettingsEditsOneAwaitingConfirmationStillAwaitsConfirmation() throws {
        let p = try ConfirmationPair("r3-confirm")
        p.aChanges { $0.append(ConfirmationPair.command("gh", ConfirmationPair.gh)) }
        let store = SettingsStore(configURL: p.b.engine.configURL)
        let run = try p.b.sync(at: pt(11), saving: { CommandAction.editJirasSummary.perform(on: store) }, .beforeTheRunsWrite)
        let gh = try #require(p.b.command("gh"), "setup: gh came to B: \(p.b.commands)")
        try #require(run.saved && CommandAction.editJirasSummary.held(on: p.b), "setup: Settings' edit of jira is in B's file")
        let marks = p.b.config.unconfirmedCommands.map(\.name)
        expectProbe(p.b.config.awaitsConfirmation(gh), "gh, with a program B never approved, awaits confirmation on B (marks: \(marks))")
        expectProbe(!p.b.runs.contains("gh"), "gh is no suggestion source on B (runs: \(p.b.runs))")
        expectProbe(p.b.runs == ["jira", "notes", "todo"], "jira, edited on B, runs there with B's own (runs: \(p.b.runs))")
        p.settle(from: 12)
        expectProbe(!p.b.runs.contains("gh"), "after more runs, gh still runs nothing on B (runs: \(p.b.runs))")
    }

    /// The invariant, whatever Settings does on B (`CommandAction`), whenever it saves (`SaveMoment`): A adds `gh` (a
    /// program B never ran) and changes the program of B's `notes`; after B's run, and after more runs, a `suggestions`
    /// command runs on B only if B approved its program (made, saved or allowed on B), and each one B approved runs.
    /// Today it fails where the save changes the marks between the run's read and its write.
    @Test(arguments: CommandAction.allCases, SaveMoment.allCases)
    func noCommandRunsWhoseProgramThisMacNeverApproved(_ action: CommandAction, _ moment: SaveMoment) throws {
        let p = try ConfirmationPair("r3-invariant-\(action)-\(moment)")
        p.aChanges { commands in
            commands.append(ConfirmationPair.command("gh", ConfirmationPair.gh))
            commands.update("notes") { $0.argv = ConfirmationPair.notesChanged }
        }
        let store = SettingsStore(configURL: p.b.engine.configURL)
        let run = try p.b.sync(at: pt(11), saving: { action.perform(on: store) }, moment)
        try #require(run.saved && action.held(on: p.b), "setup: Settings' save is in B's file (\(p.b.commands))")
        try #require(p.b.command("gh") != nil && p.b.command("notes")?.argv == ConfirmationPair.notesChanged,
                     "setup: A's change came to B: \(p.b.config.customCommands.map { "\($0.name) \($0.argv ?? [])" })")
        let approved = ConfirmationPair.bsOwn.union(action.approves.map { [$0] } ?? [])
        let who = "\(action) \(moment)"
        expectProbe(p.b.runsUnapproved(approved).isEmpty,
                    "\(who): nothing runs on B whose program B never approved (runs unapproved: \(p.b.runsUnapproved(approved)); marks: \(p.b.config.unconfirmedCommands.map(\.name)))")
        expectProbe(p.b.runs == action.runs, "\(who): what B approved runs (runs \(p.b.runs), want \(action.runs))")
        p.settle(from: 12)
        expectProbe(p.b.runsUnapproved(approved).isEmpty, "\(who), after more runs: runs unapproved \(p.b.runsUnapproved(approved))")
        expectProbe(p.b.runs == action.runs, "\(who), after more runs: runs \(p.b.runs), want \(action.runs)")
    }

    // MARK: - Must not change (pass today)

    /// A command B confirmed stays confirmed: B allowed `jira`; A changes `jira`'s summary only and adds `gh`, while
    /// Settings on B saves an edit of B's own `todo`. `jira` runs, `gh` awaits confirmation.
    @Test(arguments: SaveMoment.allCases)
    func aCommandConfirmedHereStaysConfirmedThroughARunAndASave(_ moment: SaveMoment) throws {
        let p = try ConfirmationPair("r3-confirmed-\(moment)")
        let store = SettingsStore(configURL: p.b.engine.configURL)
        CommandAction.allowJira.perform(on: store)
        p.b.sync(at: pt(7))
        try #require(p.b.runs == ["jira", "notes", "todo"], "setup: jira allowed on B: \(p.b.runs)")
        p.aChanges { commands in
            commands.update("jira") { $0.summary = "Our Jira issues" }
            commands.append(ConfirmationPair.command("gh", ConfirmationPair.gh))
        }
        let run = try p.b.sync(at: pt(11), saving: {
            store.refresh()
            guard var todo = store.config.customCommands.first(where: { $0.name == "todo" }) else { return }
            todo.summary = "My todos"
            store.saveCommand(todo, editing: "todo")
        }, moment)
        try #require(run.saved && p.b.command("todo")?.summary == "My todos" && p.b.command("gh") != nil, "setup: \(p.b.commands)")
        expectProbe(p.b.command("jira")?.summary == "Our Jira issues" && p.b.runs == ["jira", "notes", "todo"],
                    "\(moment): jira stays confirmed, gh awaits (runs \(p.b.runs))")
        p.settle(from: 12)
        expectProbe(p.b.runs == ["jira", "notes", "todo"], "\(moment), after more runs: runs \(p.b.runs)")
    }

    /// Today's rule kept: a command arriving with a program B runs already (`notes`' program, as `tickets`) needs no
    /// confirmation on B (no notice either), also while Settings saves an edit of `jira` (awaiting confirmation) on B.
    @Test(arguments: SaveMoment.allCases)
    func aCommandArrivingWithAProgramThisMacRunsAlreadyNeedsNoConfirmation(_ moment: SaveMoment) throws {
        let p = try ConfirmationPair("r3-known-\(moment)")
        p.aChanges { $0.append(ConfirmationPair.command("tickets", ConfirmationPair.notes)) }
        let store = SettingsStore(configURL: p.b.engine.configURL)
        let run = try p.b.sync(at: pt(11), saving: { CommandAction.editJirasSummary.perform(on: store) }, moment)
        try #require(run.saved && CommandAction.editJirasSummary.held(on: p.b) && p.b.command("tickets") != nil, "setup: \(p.b.commands)")
        expectProbe(p.b.runs == ["jira", "notes", "tickets", "todo"], "\(moment): tickets runs on B (runs \(p.b.runs))")
        expectProbe(!run.report.unconfirmedCommands.contains("tickets"), "\(moment): no notice for tickets: \(run.report.unconfirmedCommands)")
        p.settle(from: 12)
        expectProbe(p.b.runs == ["jira", "notes", "tickets", "todo"], "\(moment), after more runs: runs \(p.b.runs)")
    }

    /// An approval Settings saves before the run writes counts for what the run brings: Settings allows `jira` while the
    /// run brings `issues`, another command with `jira`'s program; `issues` runs (the approval is in the file the run
    /// writes into). Allowed once the run has written, `issues` (marked by then) still awaits its own confirmation:
    /// Allow confirms the command shown (today's rule).
    @Test(arguments: SaveMoment.allCases)
    func aProgramAllowedInSettingsBeforeTheRunsWriteCountsAsApproved(_ moment: SaveMoment) throws {
        let p = try ConfirmationPair("r3-allowed-\(moment)")
        p.aChanges { $0.append(ConfirmationPair.command("issues", ConfirmationPair.jira)) }
        let store = SettingsStore(configURL: p.b.engine.configURL)
        let run = try p.b.sync(at: pt(11), saving: { CommandAction.allowJira.perform(on: store) }, moment)
        try #require(run.saved && p.b.command("issues") != nil, "setup: \(p.b.commands)")
        let approvedFirst = moment == .beforeTheRun || moment == .beforeTheRunsWrite
        let want = approvedFirst ? ["issues", "jira", "notes", "todo"] : ["jira", "notes", "todo"]
        expectProbe(p.b.runs == want, "\(moment): runs \(p.b.runs), want \(want)")
        p.settle(from: 12)
        expectProbe(p.b.runs == want, "\(moment), after more runs: runs \(p.b.runs), want \(want)")
    }
}
