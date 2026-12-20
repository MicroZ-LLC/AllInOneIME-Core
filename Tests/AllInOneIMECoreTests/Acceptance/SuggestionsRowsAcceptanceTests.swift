import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsRowsAcceptanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static let allRows = ["#7001", "#7002", "#7090", "#7100", "#789"]

    func typedHash7(app: String = SuggestionsApps.editor, terminal: Bool = false,
                    items: [CompletionItem] = SuggestionsItems.issues, manifest: String = SuggestionsPlugins.githubManifest())
        throws -> SuggestionsField {
        let world = SuggestionsWorld()
        try world.github(items: items, manifest: manifest)
        let field = world.field(app: app, terminal: terminal)
        field.type("#7")
        return field
    }

    @Test func fiveRowsShownInTheListsOrderDownScrollsTheRest() async throws {
        try await inEnglish {
            let items = [7090, 7001, 7080, 7002, 7070, 7060, 7008, 7009].map { SuggestionsItems.issue($0, "Issue \($0)") }
            let field = try typedHash7(items: items)
            field.type("0")
            #expect(field.settle { field.shown(items.map(\.match)) == ["#7090", "#7001", "#7080", "#7002", "#7070"] },
                    "\(field.rows.map(\.text))")
            #expect(field.rows.count == 5 && field.footer.contains("1–5 / 8"), "5 shown of 8: \(field.footer)")
            for _ in 1...7 { #expect(field.press(SuggestionKeys.down)) }
            #expect(field.shown(items.map(\.match)) == ["#7002", "#7070", "#7060", "#7008", "#7009"]
                    && field.host.panel?.highlighted == 4 && field.footer.contains("4–8 / 8"),
                    "↓ to the eighth: \(field.rows.map(\.text)), \(field.footer)")
        }
    }

    @Test func rowsPickedBeforeComeFirstTheLastPickedFirst() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            world.picks = [SuggestionPick(plugin: "github", source: "issues", match: "#7100"),
                           SuggestionPick(plugin: "elsewhere", source: "issues", match: "#7002"),
                           SuggestionPick(plugin: "github", source: "issues", match: "#7090")]
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7090", "#7100", "#7001", "#7002", "#789"]),
                    "#7090 picked last, first; #7002 picked from another source, in its place: \(field.issuesShown)")
            #expect(field.pick(at: 1))
            #expect(field.document == "#7100", "\(field.document)")
            #expect(world.recordedPicks == [SuggestionPick(plugin: "github", source: "issues", match: "#7100")],
                    "\(world.recordedPicks)")
            let next = world.field(app: "com.apple.TextEdit")
            next.type("#7")
            #expect(next.waitForIssues(["#7100", "#7090", "#7001", "#7002", "#789"]), "picked again, first: \(next.issuesShown)")
        }
    }

    @Test func tabInsertsTheFirstRow() async throws {
        try await inEnglish {
            let field = try typedHash7()
            #expect(field.waitForIssues(Self.allRows))
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090"]))
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#7001", "\(field.document)")
            #expect(field.issuesShown.isEmpty, "the rows go: \(field.issuesShown)")
            #expect(!field.press(SuggestionKeys.tab), "no rows: the app's Tab")
        }
    }

    @Test func tabIsTheAppsWithoutRows() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#")
            field.idle()
            #expect(!field.press(SuggestionKeys.tab))
            field.type(" #7")
            #expect(field.waitForIssues(Self.allRows))
            field.type("009")
            #expect(field.waitForIssues([]))
            #expect(!field.press(SuggestionKeys.tab), "no row matches #7009")
        }
    }

    @Test(arguments: [Language.english, .chinese])
    func digitsExtendTheTokenAndNeverPickARow(_ input: Language) async throws {
        try await inEnglish {
            let world = SuggestionsWorld(input: input)
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(Self.allRows), "\(input): \(field.issuesShown)")
            field.press(SuggestionKeys.digit(1))
            #expect(field.document == "#71", "\(input): typed, not a row (\(field.document))")
            #expect(field.waitForIssues(["#7100"]), "\(input): \(field.issuesShown)")
            for digit in 2...5 {
                let other = world.field(app: "com.apple.TextEdit")
                other.type("#7")
                #expect(other.waitForIssues(Self.allRows))
                other.press(SuggestionKeys.digit(digit))
                #expect(other.document == "#7\(digit)", "\(input): \(digit) typed (\(other.document))")
            }
        }
    }

    @Test func arrowsMoveTheHighlightAndReturnInsertsIt() async throws {
        try await inEnglish {
            let field = try typedHash7()
            #expect(field.waitForIssues(Self.allRows))
            #expect(field.host.panel?.highlighted == 0, "the first row, chosen from the start")
            #expect(field.press(SuggestionKeys.down))
            #expect(field.host.panel?.highlighted == 1, "the first ↓: the second row")
            #expect(field.press(SuggestionKeys.down))
            #expect(field.press(SuggestionKeys.up))
            #expect(field.host.panel?.highlighted == 1, "the second row: \(String(describing: field.host.panel?.highlighted))")
            #expect(field.press(SuggestionKeys.enter))
            #expect(field.document == "#7002", "\(field.document)")
            #expect(field.issuesShown.isEmpty)
        }
    }

    @Test func returnInsertsTheChosenRowAtOnce() async throws {
        try await inEnglish {
            let field = try typedHash7()
            #expect(field.waitForIssues(Self.allRows))
            #expect(field.host.panel?.highlighted == 0, "the first row chosen: \(String(describing: field.host.panel?.highlighted))")
            #expect(field.press(SuggestionKeys.enter))
            #expect(field.document == "#7001", "\(field.document)")
            #expect(field.issuesShown.isEmpty)
        }
    }

    @Test func escHidesTheRows() async throws {
        try await inEnglish {
            let field = try typedHash7()
            #expect(field.waitForIssues(Self.allRows))
            #expect(field.press(SuggestionKeys.escape))
            #expect(field.issuesShown.isEmpty && field.document == "#7", "\(field.issuesShown) \(field.document)")
            field.idle()
            #expect(field.issuesShown.isEmpty, "\(field.issuesShown)")
            #expect(!field.press(SuggestionKeys.tab), "hidden: the app's Tab")
        }
    }

    @Test func escHidesTheRowsUntilTheTokenChanges() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            world.runtime.query("70", items: [SuggestionsItems.issue(7066, "Filed a minute ago")])
            world.runtime.holdQueries = true
            let field = world.field()
            field.type("#70")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090"]), "\(field.issuesShown)")
            #expect(field.settle { world.runtime.waiting == ["70"] }, "\(world.runtime.waiting)")
            #expect(field.press(SuggestionKeys.escape))
            #expect(field.issuesShown.isEmpty && field.document == "#70", "\(field.issuesShown) \(field.document)")
            world.runtime.holdQueries = false
            world.runtime.release("70")
            field.idle(0.5)
            #expect(field.issuesShown.isEmpty, "the same token: still hidden (\(field.issuesShown))")
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002"]), "another token: back (\(field.issuesShown))")
        }
    }

    @Test func rightHidesTheRowsAndTheKeysAreTheAppsThen() async throws {
        try await inEnglish {
            let field = try typedHash7()
            #expect(field.waitForIssues(Self.allRows))
            #expect(field.press(SuggestionKeys.right), "→ is ours while rows show")
            #expect(field.issuesShown.isEmpty && field.document == "#7", "\(field.issuesShown) \(field.document)")
            field.idle()
            #expect(field.issuesShown.isEmpty, "hidden for the token: \(field.issuesShown)")
            #expect(!field.press(SuggestionKeys.tab), "hidden: the app's Tab")
            let enter = try typedHash7()
            #expect(enter.waitForIssues(Self.allRows))
            #expect(enter.press(SuggestionKeys.right))
            #expect(!enter.press(SuggestionKeys.enter), "hidden: the app's Return")
            #expect(enter.document == "#7", "\(enter.document)")
            let again = try typedHash7()
            #expect(again.waitForIssues(Self.allRows))
            #expect(again.press(SuggestionKeys.right) && !again.press(SuggestionKeys.right), "the next → is the app's")
        }
    }

    @Test func theFirstRowThatPutsSomethingInIsChosen() async throws {
        try await inEnglish {
            let items = [SuggestionsItems.issue(70, "Seventy"), SuggestionsItems.issue(7050, "Fifty"), SuggestionsItems.issue(7000, "Zero")]
            let field = try typedHash7(items: items)
            field.type("0")
            #expect(field.settle { field.issuesShown == ["#70", "#7050", "#7000"] }, "\(field.issuesShown)")
            #expect(field.host.panel?.highlighted == 1, "#7050 chosen: \(String(describing: field.host.panel?.highlighted))")
            #expect(field.press(SuggestionKeys.enter))
            #expect(field.document == "#7050", "\(field.document)")
        }
    }

    @Test func inSlackReturnInsertsTheIssueAndRightThenReturnSendsWhatWasTyped() async throws {
        try await inEnglish {
            let items = [SuggestionsItems.issue(12, "Candidate panel position"), SuggestionsItems.issue(1234, "Fix login")]
            let world = SuggestionsWorld()
            try world.github(items: items)
            let inserts = world.field(app: SuggestionsApps.slack)
            inserts.type("#12")
            #expect(inserts.settle { inserts.issuesShown == ["#12", "#1234"] }, "\(inserts.issuesShown)")
            #expect(inserts.press(SuggestionKeys.enter), "Return inserts the issue")
            #expect(inserts.document == "#12 https://github.com/octo-org/octo-repo/issues/12", "\(inserts.document)")

            let sends = world.field(app: SuggestionsApps.slack)
            sends.type("#12")
            #expect(sends.settle { sends.issuesShown.count == 2 }, "\(sends.issuesShown)")
            #expect(sends.press(SuggestionKeys.right), "→ hides the rows")
            #expect(!sends.press(SuggestionKeys.enter), "Return is Slack's: it sends")
            #expect(sends.document == "#12", "sent as typed: \(sends.document)")
        }
    }

    @Test func aClickOnARowInsertsIt() async throws {
        try await inEnglish {
            let field = try typedHash7()
            #expect(field.waitForIssues(Self.allRows))
            field.host.send(.pick(2))
            #expect(field.document == "#7090", "\(field.document)")
            #expect(field.issuesShown.isEmpty)
        }
    }

    static let chatApps = [SuggestionsApps.slack, SuggestionsApps.weChat, SuggestionsApps.chrome]

    @Test(arguments: chatApps)
    func tabInsertsTheFirstRowWithTheChatTemplateInChatApps(_ app: String) async throws {
        try await inEnglish {
            let field = try typedHash7(app: app)
            #expect(field.waitForIssues(Self.allRows), "\(app)")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#7001 https://github.com/octo-org/octo-repo/issues/7001", "\(app): \(field.document)")
        }
    }

    @Test(arguments: chatApps)
    func theKeysAreTheSameInChatApps(_ app: String) async throws {
        try await inEnglish {
            let digit = try typedHash7(app: app)
            #expect(digit.waitForIssues(Self.allRows))
            #expect(!digit.press(SuggestionKeys.digit(2)), "\(app): 2")
            #expect(digit.document == "#72", "\(app): typed, not a row (\(digit.document))")

            let enter = try typedHash7(app: app)
            #expect(enter.waitForIssues(Self.allRows))
            #expect(enter.host.panel?.highlighted == 0, "\(app): the first row chosen (\(String(describing: enter.host.panel?.highlighted)))")
            #expect(enter.press(SuggestionKeys.enter), "\(app): Return is ours while rows show")
            #expect(enter.document == "#7001 https://github.com/octo-org/octo-repo/issues/7001", "\(app): \(enter.document)")

            let arrows = try typedHash7(app: app)
            #expect(arrows.waitForIssues(Self.allRows))
            #expect(arrows.press(SuggestionKeys.down) && arrows.press(SuggestionKeys.down) && arrows.press(SuggestionKeys.up))
            #expect(arrows.host.panel?.highlighted == 1, "\(app): \(String(describing: arrows.host.panel?.highlighted))")
            #expect(arrows.press(SuggestionKeys.enter))
            #expect(arrows.document == "#7002 https://github.com/octo-org/octo-repo/issues/7002", "\(app): \(arrows.document)")

            for key in [SuggestionKeys.right, SuggestionKeys.escape] {
                let field = try typedHash7(app: app)
                #expect(field.waitForIssues(Self.allRows))
                #expect(field.press(key), "\(app): \(key.key) hides the rows")
                #expect(field.issuesShown.isEmpty && field.document == "#7", "\(app): \(field.issuesShown) \(field.document)")
                #expect(!field.press(SuggestionKeys.enter), "\(app): hidden, Return is the app's")
                #expect(field.document == "#7", "\(app): nothing inserted (\(field.document))")
            }
        }
    }

    @Test func templatesAreTriedInTurn() async throws {
        try await inEnglish {
            let items = [CompletionItem(match: "#7001", title: "No address")] + SuggestionsItems.issues.dropFirst()
            let field = try typedHash7(app: SuggestionsApps.slack, items: Array(items))
            #expect(field.waitForIssues(Self.allRows))
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#7001", "\(field.document)")
        }
    }

    @Test func aNullTemplateMeansNoRowsInThatClass() async throws {
        try await inEnglish {
            let manifest = SuggestionsPlugins.githubManifest(insert: #"{ "default": "{arg}", "chat": null }"#)
            let chat = try typedHash7(app: SuggestionsApps.slack, manifest: manifest)
            chat.idle()
            #expect(chat.issuesShown.isEmpty, "\(chat.issuesShown)")
            #expect(!chat.press(SuggestionKeys.tab))
            let editor = try typedHash7(manifest: manifest)
            #expect(editor.waitForIssues(Self.allRows))
        }
    }

    @Test func tabInsertsTheChosenRowsMatchInTerminals() async throws {
        try await inEnglish {
            let items = [SuggestionsItems.issue(7781, "One"), SuggestionsItems.issue(7782, "Two"), SuggestionsItems.issue(8001, "Other")]
            let field = try typedHash7(app: "com.apple.Terminal", terminal: true, items: items)
            #expect(field.settle { field.shown(items.map(\.match)) == ["#7781", "#7782"] }, "\(field.rows.map(\.text))")
            #expect(field.host.panel?.highlighted == 0, "the first row chosen: \(String(describing: field.host.panel?.highlighted))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#7781", "the chosen row: \(field.document)")
            #expect(field.rows.isEmpty, "the rows go: \(field.rows.map(\.text))")
            #expect(!field.press(SuggestionKeys.tab), "no rows: the terminal's Tab")
            #expect(field.document == "#7781", "\(field.document)")

            let single = try typedHash7(app: "com.apple.Terminal", terminal: true,
                                        items: [CompletionItem(match: "#7781", title: "One", arg: "#7781 (one)",
                                                               variables: ["url": "https://github.com/octo-org/octo-repo/issues/7781"])],
                                        manifest: SuggestionsPlugins.githubManifest(insert: #"{ "default": "{arg} {url}" }"#))
            #expect(single.settle { single.shown(["#7781"]) == ["#7781"] }, "\(single.rows.map(\.text))")
            #expect(single.press(SuggestionKeys.tab))
            #expect(single.document == "#7781", "{match} only: \(single.document)")
        }
    }

    @Test func theKeysAreTheSameInTerminals() async throws {
        try await inEnglish {
            let terminal = "com.apple.Terminal"
            let digit = try typedHash7(app: terminal, terminal: true)
            #expect(digit.waitForIssues(Self.allRows))
            #expect(!digit.press(SuggestionKeys.digit(1)), "1 is typed")
            #expect(digit.document == "#71", "typed, not a row (\(digit.document))")

            let enter = try typedHash7(app: terminal, terminal: true)
            #expect(enter.waitForIssues(Self.allRows))
            #expect(enter.host.panel?.highlighted == 0, "the first row chosen (\(String(describing: enter.host.panel?.highlighted)))")
            #expect(enter.press(SuggestionKeys.enter), "Return is ours while rows show")
            #expect(enter.document == "#7001", "\(enter.document)")

            let arrows = try typedHash7(app: terminal, terminal: true)
            #expect(arrows.waitForIssues(Self.allRows))
            #expect(arrows.press(SuggestionKeys.down) && arrows.press(SuggestionKeys.down) && arrows.press(SuggestionKeys.up))
            #expect(arrows.host.panel?.highlighted == 1, "\(String(describing: arrows.host.panel?.highlighted))")
            #expect(arrows.press(SuggestionKeys.enter))
            #expect(arrows.document == "#7002", "\(arrows.document)")

            for key in [SuggestionKeys.right, SuggestionKeys.escape] {
                let field = try typedHash7(app: terminal, terminal: true)
                #expect(field.waitForIssues(Self.allRows))
                #expect(field.press(key), "\(key.key) hides the rows")
                #expect(field.issuesShown.isEmpty && field.document == "#7", "\(field.issuesShown) \(field.document)")
                #expect(!field.press(SuggestionKeys.enter), "hidden: the terminal's Return")
                #expect(field.document == "#7", "no row inserted (\(field.document))")
            }
        }
    }

    @Test func aNullTerminalTemplateMeansNoRowsInTerminalsAndCodeEditors() async throws {
        try await inEnglish {
            let manifest = SuggestionsPlugins.githubManifest(insert: #"{ "default": "{arg}", "terminal": null }"#)
            for (app, terminal) in [("com.apple.Terminal", true), (SuggestionsApps.vsCode, false)] {
                let field = try typedHash7(app: app, terminal: terminal, manifest: manifest)
                field.idle()
                #expect(field.issuesShown.isEmpty, "\(app): \(field.issuesShown)")
                #expect(!field.press(SuggestionKeys.tab), "\(app): its Tab")
            }
            let editor = try typedHash7(manifest: manifest)
            #expect(editor.waitForIssues(Self.allRows), "\(editor.issuesShown)")
        }
    }

    @Test func aTerminalTemplateGoesInThere() async throws {
        try await inEnglish {
            let items = [SuggestionsItems.issue(7781, "One")]
            let manifest = SuggestionsPlugins.githubManifest(insert: #"{ "default": "{arg}", "terminal": "{arg} {url}" }"#)
            for (app, terminal) in [("com.apple.Terminal", true), (SuggestionsApps.vsCode, false)] {
                let field = try typedHash7(app: app, terminal: terminal, items: items, manifest: manifest)
                #expect(field.settle { field.shown(["#7781"]) == ["#7781"] }, "\(app): \(field.rows.map(\.text))")
                #expect(field.press(SuggestionKeys.tab))
                #expect(field.document == "#7781 https://github.com/octo-org/octo-repo/issues/7781", "\(app): \(field.document)")
            }
        }
    }

    enum AppClass: String, Sendable {
        case ordinary, chat, codeEditor, noRows
    }

    struct ClassedApp: Sendable, CustomTestStringConvertible {
        var app: String
        var terminal = false
        var kind: AppClass
        var testDescription: String { "\(app) (\(kind))" }
    }

    static let classedApps: [ClassedApp] =
        SuggestionsApps.ordinary.map { ClassedApp(app: $0, kind: .ordinary) }
        + SuggestionsApps.chat.map { ClassedApp(app: $0, kind: .chat) }
        + SuggestionsApps.codeEditors.map { ClassedApp(app: $0, kind: .codeEditor) }
        + ["com.apple.Terminal", "com.googlecode.iterm2"].map { ClassedApp(app: $0, terminal: true, kind: .codeEditor) }
        + SuggestionsApps.noRows.map { ClassedApp(app: $0, kind: .noRows) }

    @Test(arguments: classedApps)
    func eachAppHasItsClass(_ classed: ClassedApp) async throws {
        try await inEnglish {
            let field = try typedHash7(app: classed.app, terminal: classed.terminal)
            switch classed.kind {
            case .noRows:
                field.idle()
                #expect(field.issuesShown.isEmpty, "\(field.issuesShown)")
                #expect(!field.press(SuggestionKeys.tab) && field.document == "#7", "\(field.document)")
                let ordinary = field.world.field()
                ordinary.type("#7")
                #expect(ordinary.waitForIssues(Self.allRows), "the same source in an ordinary app: \(ordinary.issuesShown)")
            case .ordinary:
                #expect(field.waitForIssues(Self.allRows), "\(field.issuesShown)")
                #expect(field.host.panel?.highlighted == 0, "\(String(describing: field.host.panel?.highlighted))")
                #expect(field.press(SuggestionKeys.down), "↓ moves on")
                #expect(field.host.panel?.highlighted == 1, "\(String(describing: field.host.panel?.highlighted))")
            case .chat:
                #expect(field.waitForIssues(Self.allRows), "\(field.issuesShown)")
                #expect(field.press(SuggestionKeys.tab))
                #expect(field.document == "#7001 https://github.com/octo-org/octo-repo/issues/7001", "\(field.document)")
            case .codeEditor:
                #expect(field.waitForIssues(Self.allRows), "\(field.issuesShown)")
                #expect(field.press(SuggestionKeys.tab), "Tab inserts the chosen row")
                #expect(field.document == "#7001", "\(field.document)")
            }
        }
    }

    @Test(arguments: [SuggestionsApps.remoteDesktop, SuggestionsApps.virtualMachine, SuggestionsApps.sshClient])
    func noRowsInRemoteDesktopsVirtualMachinesAndSSHClients(_ app: String) async throws {
        try await inEnglish {
            let field = try typedHash7(app: app)
            field.idle()
            #expect(field.issuesShown.isEmpty, "\(app): \(field.issuesShown)")
            #expect(!field.press(SuggestionKeys.tab))
            #expect(field.document == "#7")
            let ordinary = field.world.field()
            ordinary.type("#7")
            #expect(ordinary.waitForIssues(Self.allRows), "an ordinary app, the same source: \(ordinary.issuesShown)")
        }
    }

    @Test func aRowIsOfferedByItsMatchWhereWhatItInsertsCanGoIn() async throws {
        try await inEnglish {
            let items = [CompletionItem(match: "#7001", title: "Crash", arg: "#7001: Crash at the edge"),
                         CompletionItem(match: "#7002", title: "Settings", arg: "Fixes #7002"),
                         SuggestionsItems.issue(7090, "Docs")]
            let matches = items.map(\.match)
            let field = try typedHash7(items: items)
            field.type("0")
            #expect(field.settle { field.shown(matches) == ["#7001", "#7002", "#7090"] }, "\(field.rows.map(\.text))")
            field.idle()
            #expect(field.shown(matches) == ["#7001", "#7002", "#7090"], "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.down) && field.press(SuggestionKeys.tab))
            #expect(field.document == "Fixes #7002", "in place of the token: \(field.document)")

            let world = SuggestionsWorld()
            try world.github(items: items, manifest: SuggestionsPlugins.githubManifest())
            let noRanges = world.field()
            for character in "#70" {
                var context = noRanges.host.context
                context.read.subtract([.selectedRange, .selection])
                context.selectedRange = nil
                context.selection = nil
                let key = SuggestionKeys.key(character)
                if !noRanges.host.press(key, with: context), let text = key.printableText { noRanges.host.document += text }
                noRanges.noteTimers()
            }
            #expect(noRanges.settle { noRanges.shown(matches) == ["#7001", "#7090"] }, "\(noRanges.rows.map(\.text))")
            noRanges.idle()
            #expect(noRanges.shown(matches) == ["#7001", "#7090"], "\(noRanges.rows.map(\.text))")

            let terminal = try typedHash7(app: "com.apple.Terminal", terminal: true, items: items)
            terminal.type("0")
            #expect(terminal.settle { terminal.shown(matches) == ["#7001", "#7002", "#7090"] }, "\(terminal.rows.map(\.text))")
        }
    }

    @Test func onlyWhatWasntTypedGoesIn() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [SuggestionsItems.issue(1234, "The spec's example")],
                             manifest: SuggestionsPlugins.githubManifest(minChars: 2))
            let field = world.field()
            field.type("#1")
            field.idle()
            #expect(field.rows.isEmpty, "one character: no rows yet")
            field.type("2")
            #expect(field.settle { field.shown(["#1234"]) == ["#1234"] }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#1234", "\(field.document)")
            let inserted = field.host.outputs.dropFirst(before).compactMap { output -> String? in
                switch output {
                case let .commit(text), let .commitAfterKey(text), let .typeOut(text): return text
                case let .replace(text, _): return text
                default: return nil
                }
            }
            #expect(inserted == ["34"], "\(inserted)")
        }
    }

    @Test func theTypedPartKeepsItsCase() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [CompletionItem(match: "#Docs-42", title: "Docs")])
            let field = world.field()
            field.type("#docs")
            #expect(field.settle { field.shown(["#Docs-42"]) == ["#Docs-42"] }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#docs-42", "\(field.document)")
        }
    }

    @Test func thePrefixTypedInAnotherCaseStaysSo() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let plugin = try #require(try SuggestionsPlugins.install(SuggestionsPlugins.trackerManifest, in: world.folder))
            world.plugins = [plugin]
            world.runtime.list("tickets", items: [CompletionItem(match: "PROJ-1201", title: "Login page")])
            world.enable(plugin, "tickets")
            let field = world.field()
            field.type("proj-12")
            #expect(field.settle { field.shown(["PROJ-1201"]) == ["PROJ-1201"] }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "proj-1201", "\(field.document)")
        }
    }

    @Test func argIsWhatTheDefaultTemplateInserts() async throws {
        try await inEnglish {
            let items = [CompletionItem(match: "#7001", title: "Crash", arg: "#7001: Crash at the edge")]
            let field = try typedHash7(items: items)
            #expect(field.settle { field.shown(["#7001"]) == ["#7001"] })
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "#7001: Crash at the edge", "\(field.document)")
        }
    }

    @Test func variablesFillTheTemplate() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.aws()
            let field = world.field()
            field.type("123456789012")
            #expect(field.settle { field.shown(["123456789012"]) == ["123456789012"] }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "123456789012 (prod)", "\(field.document)")
        }
    }
}
