import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum SaveMoment: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case beforeTheRun
    case beforeTheRunsWrite
    case afterTheRunsWrite
    case afterTheRun

    var testDescription: String { rawValue }

    static let duringTheRun: [SaveMoment] = [.beforeTheRunsWrite, .afterTheRunsWrite]
    static let outsideTheRun: [SaveMoment] = [.beforeTheRun, .afterTheRun]
}

extension ProbeMac {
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

    func saveInSettings(_ change: (inout Config) -> Void) throws {
        let before = config
        var after = before
        change(&after)
        try AIConfig.writing(after, from: before, keys: AIConfig.changedKeys(before, after), at: engine.configURL)
    }

    var runs: [String] { config.suggestionsSettings().commands.map(\.name).sorted() }

    func runsUnapproved(_ approved: Set<[String]>) -> [String] {
        config.suggestionsSettings().commands.filter { !approved.contains($0.argv ?? []) }.map(\.name).sorted()
    }

    func command(_ name: String) -> CustomCommand? { config.customCommands.first { $0.name == name } }
}

struct ConfirmationPair {
    let world = ProbeWorld()
    let a: ProbeMac, b: ProbeMac

    static let jira = ["jira-list"], jiraEdited = ["jira-list", "--mine"], notes = ["notes-list"], notesChanged = ["notes-list", "--all"]
    static let todo = ["todo-list"], gh = ["gh-issues"], wiki = ["wiki-pages"]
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

    func aChanges(_ change: (inout [CustomCommand]) -> Void) {
        a.edit(at: pt(10)) { change(&$0.customCommands) }
        a.sync(at: pt(10))
    }

    func settle(from minute: Double) {
        for i in 0..<3 {
            b.sync(at: pt(minute + Double(2 * i)))
            a.sync(at: pt(minute + Double(2 * i) + 1))
        }
    }
}

extension [CustomCommand] {
    mutating func update(_ name: String, _ edit: (inout CustomCommand) -> Void) {
        if let i = firstIndex(where: { $0.name == name }) { edit(&self[i]) }
    }
}

enum CommandAction: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case editJirasSummary
    case editJirasProgram
    case allowJira
    case deleteJira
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

    var approves: [String]? {
        switch self {
        case .editJirasSummary, .allowJira: ConfirmationPair.jira
        case .editJirasProgram: ConfirmationPair.jiraEdited
        case .deleteJira: nil
        case .addWiki: ConfirmationPair.wiki
        }
    }

    var runs: [String] {
        switch self {
        case .editJirasSummary, .editJirasProgram, .allowJira: ["jira", "todo"]
        case .deleteJira: ["todo"]
        case .addWiki: ["todo", "wiki"]
        }
    }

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

@Suite(.serialized)
struct SyncListMergeRound3ConfirmationAcceptanceTests {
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
