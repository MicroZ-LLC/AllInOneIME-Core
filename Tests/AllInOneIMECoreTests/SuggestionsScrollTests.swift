import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsScrollTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static func issues(_ count: Int) -> [CompletionItem] {
        (1...count).map { SuggestionsItems.issue(7000 + $0, "Issue \(7000 + $0)") }
    }

    static func shown(_ numbers: ClosedRange<Int>) -> [String] { numbers.map { "#\(7000 + $0)" } }

    static func typedHash7(_ count: Int, world: SuggestionsWorld = SuggestionsWorld()) throws -> SuggestionsField {
        try world.github(items: issues(count), manifest: SuggestionsPlugins.githubManifest(query: false))
        let field = world.field()
        field.type("#7")
        return field
    }

    static func state(_ field: SuggestionsField) -> (highlighted: Int?, position: String?) {
        let detail = field.host.panel?.detail ?? ""
        return (field.host.panel?.highlighted, detail.components(separatedBy: " · ").last { $0.contains("/") })
    }

    @Test func downPastTheLastRowShownScrollsByOne() async throws {
        try await inEnglish {
            let field = try Self.typedHash7(23)
            #expect(field.settle { field.issuesShown == Self.shown(1...5) }, "\(field.issuesShown)")
            #expect(Self.state(field) == (0, "1–5 / 23"), "\(Self.state(field))")
            for _ in 1...4 { #expect(field.press(SuggestionKeys.down)) }
            #expect(field.issuesShown == Self.shown(1...5) && Self.state(field) == (4, "1–5 / 23"), "\(field.issuesShown) \(Self.state(field))")
            #expect(field.press(SuggestionKeys.down))
            #expect(field.issuesShown == Self.shown(2...6) && Self.state(field) == (4, "2–6 / 23"),
                    "↓ past the last row shown: the next chosen, the rows moved by one (\(field.issuesShown), \(Self.state(field)))")
            for _ in 6..<23 { field.press(SuggestionKeys.down) }
            #expect(field.issuesShown == Self.shown(19...23) && Self.state(field) == (4, "19–23 / 23"), "\(field.issuesShown) \(Self.state(field))")
            #expect(field.press(SuggestionKeys.down))
            #expect(field.issuesShown == Self.shown(1...5) && Self.state(field) == (0, "1–5 / 23"),
                    "↓ on the last row: around to the first (\(field.issuesShown), \(Self.state(field)))")
            #expect(field.press(SuggestionKeys.up))
            #expect(field.issuesShown == Self.shown(19...23) && Self.state(field) == (4, "19–23 / 23"),
                    "↑ on the first row: around to the last (\(field.issuesShown), \(Self.state(field)))")
            for _ in 1...4 { field.press(SuggestionKeys.up) }
            #expect(field.issuesShown == Self.shown(19...23) && Self.state(field) == (0, "19–23 / 23"), "\(Self.state(field))")
            #expect(field.press(SuggestionKeys.up))
            #expect(field.issuesShown == Self.shown(18...22) && Self.state(field) == (0, "18–22 / 23"),
                    "↑ past the first row shown: the rows moved back by one (\(field.issuesShown), \(Self.state(field)))")
            #expect(field.press(SuggestionKeys.enter))
            #expect(field.document == "#7018", "\(field.document)")
        }
    }

    @Test func fiveRowsOrFewerShowNoPosition() async throws {
        try await inEnglish {
            let field = try Self.typedHash7(5)
            #expect(field.settle { field.issuesShown == Self.shown(1...5) }, "\(field.issuesShown)")
            #expect(Self.state(field) == (0, nil), "\(Self.state(field)), \(field.footer)")
            for _ in 1...5 { field.press(SuggestionKeys.down) }
            #expect(field.issuesShown == Self.shown(1...5) && Self.state(field) == (0, nil), "around: \(Self.state(field))")
        }
    }

    @Test func atMostAHundredRows() async throws {
        try await inEnglish {
            let field = try Self.typedHash7(150)
            #expect(field.settle { Self.state(field).position == "1–5 / 100" }, "\(field.footer)")
            #expect(field.press(SuggestionKeys.up))
            #expect(field.issuesShown == Self.shown(96...100) && Self.state(field) == (4, "96–100 / 100"),
                    "\(field.issuesShown) \(Self.state(field))")
        }
    }

    @Test func rowsPickedBeforeComeFirst() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            world.picks = [SuggestionPick(plugin: "github", source: "issues", match: "#7140"),
                           SuggestionPick(plugin: "github", source: "issues", match: "#7003")]
            let field = try Self.typedHash7(150, world: world)
            #expect(field.settle { field.issuesShown == ["#7003", "#7140", "#7001", "#7002", "#7004"] }, "\(field.issuesShown)")
            #expect(Self.state(field).position == "1–5 / 100", "\(field.footer)")
            #expect(field.press(SuggestionKeys.up))
            #expect(field.issuesShown == ["#7095", "#7096", "#7097", "#7098", "#7099"], "the 98 others after them: \(field.issuesShown)")
        }
    }

    @Test func theCountIsTheRowsThereAreFromTheFirstKey() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let items = Self.issues(12).enumerated().map { index, item in
                index % 3 == 2 ? CompletionItem(match: item.match, title: item.title, arg: item.arg) : item
            }
            try world.github(items: items, manifest: SuggestionsPlugins.githubManifest(
                query: false, insert: #"{ "default": "{url}", "chat": "{url}", "terminal": "{match}" }"#))
            let field = world.field()
            field.type("#7")
            #expect(field.settle { field.issuesShown == ["#7001", "#7002", "#7004", "#7005", "#7007"] }, "\(field.issuesShown)")
            #expect(Self.state(field) == (0, "1–5 / 8"), "the rows there are, from the first key: \(Self.state(field))")
            for _ in 1...5 { field.press(SuggestionKeys.down) }
            #expect(field.issuesShown == ["#7002", "#7004", "#7005", "#7007", "#7008"] && Self.state(field) == (4, "2–6 / 8"),
                    "↓: \(field.issuesShown) \(Self.state(field))")
            field.host.send(.scroll(100))
            #expect(field.issuesShown == ["#7005", "#7007", "#7008", "#7010", "#7011"] && Self.state(field) == (4, "4–8 / 8"),
                    "the wheel to the eighth: \(field.issuesShown) \(Self.state(field))")
            field.press(SuggestionKeys.down)
            #expect(Self.state(field) == (0, "1–5 / 8"), "around from the eighth: \(Self.state(field))")
            field.type("0")
            #expect(field.settle { Self.state(field) == (0, "1–5 / 8") }, "\"#70\": the same 8: \(Self.state(field))")
            field.type("1")
            #expect(field.settle { field.issuesShown == ["#7010", "#7011"] } && Self.state(field) == (0, nil),
                    "\"#701\": 2 rows of 3 items, no count: \(field.issuesShown) \(Self.state(field))")
        }
    }

    @Test func theWheelMovesTheChoice() async throws {
        try await inEnglish {
            let field = try Self.typedHash7(23)
            #expect(field.settle { field.issuesShown == Self.shown(1...5) }, "\(field.issuesShown)")
            field.host.send(.scroll(3))
            #expect(field.issuesShown == Self.shown(1...5) && Self.state(field) == (3, "1–5 / 23"), "\(field.issuesShown) \(Self.state(field))")
            field.host.send(.scroll(4))
            #expect(field.issuesShown == Self.shown(4...8) && Self.state(field) == (4, "4–8 / 23"),
                    "past the last row shown: the rows follow the choice (\(field.issuesShown), \(Self.state(field)))")
            field.host.send(.scroll(100))
            #expect(field.issuesShown == Self.shown(19...23) && Self.state(field) == (4, "19–23 / 23"), "to the last: \(Self.state(field))")
            field.host.send(.scroll(1))
            #expect(field.issuesShown == Self.shown(19...23) && Self.state(field) == (4, "19–23 / 23"),
                    "not around from the last: \(field.issuesShown) \(Self.state(field))")
            field.host.send(.scroll(-2))
            #expect(field.issuesShown == Self.shown(19...23) && Self.state(field) == (2, "19–23 / 23"), "\(Self.state(field))")
            field.host.send(.scroll(-100))
            #expect(field.issuesShown == Self.shown(1...5) && Self.state(field) == (0, "1–5 / 23"), "to the first: \(Self.state(field))")
            field.host.send(.scroll(-1))
            #expect(field.issuesShown == Self.shown(1...5) && Self.state(field) == (0, "1–5 / 23"),
                    "not around from the first: \(field.issuesShown) \(Self.state(field))")
            field.host.send(.scroll(9))
            #expect(field.issuesShown == Self.shown(6...10) && Self.state(field) == (4, "6–10 / 23"), "\(Self.state(field))")
            #expect(field.press(SuggestionKeys.up))
            #expect(field.issuesShown == Self.shown(6...10) && Self.state(field) == (3, "6–10 / 23"),
                    "↑ from the row the wheel chose: \(Self.state(field))")
            #expect(field.press(SuggestionKeys.enter))
            #expect(field.document == "#7009", "the row chosen, shown: \(field.document)")
        }
    }

    @Test func theWheelOverTheRowsIsNoClickInTheField() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: Self.issues(23), manifest: SuggestionsPlugins.githubManifest(query: false))
            let used = Locked<[TimeInterval]>(initialState: [])
            let clock = world.clock
            func use() { used.withLock { $0.append(clock.timestamp) } }
            func slack() -> SuggestionsField {
                world.field(app: SuggestionsApps.slack) { services in
                    services.pointerUsedWithin = { seconds in
                        let now = clock.timestamp
                        return used.withLock { $0.contains { now - $0 < seconds } }
                    }
                }
            }
            func wheel(_ field: SuggestionsField, _ steps: Int) {
                use()
                field.host.send(.scroll(steps))
            }

            let field = slack()
            field.type("#70")
            #expect(field.settle { field.issuesShown == Self.shown(1...5) }, "\(field.issuesShown)")
            clock.advance(0.5)
            wheel(field, 3)
            clock.advance(0.1)
            wheel(field, 5)
            clock.advance(0.05)
            wheel(field, 0)
            #expect(Self.state(field) == (4, "5–9 / 23"), "\(field.issuesShown) \(Self.state(field))")
            #expect(!field.host.session.caretMayHaveMoved(within: 60) && field.host.session.services.pointerUsedWithin(60))
            clock.advance(0.5)
            #expect(field.press(SuggestionKeys.up), "↑ is the rows'")
            #expect(field.press(SuggestionKeys.down))
            #expect(field.press(SuggestionKeys.enter), "Return puts the row in: \(field.document)")
            #expect(field.document.hasPrefix("#7009 "), "the row chosen, as a chat app has it: \(field.document)")

            let clicked = slack()
            clicked.type("#70")
            #expect(clicked.settle { !clicked.rows.isEmpty })
            clock.advance(0.5)
            wheel(clicked, 2)
            clock.advance(0.2)
            use()
            clock.advance(0.2)
            #expect(!clicked.press(SuggestionKeys.enter), "the app's")
            #expect(clicked.rows.isEmpty && clicked.document == "#70", "\(clicked.document)")
        }
    }

    @Test func aClickInTheFieldBeforeTheWheelStillCounts() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: Self.issues(23), manifest: SuggestionsPlugins.githubManifest(query: false))
            let clicks = Locked<[TimeInterval]>(initialState: []), wheels = Locked<[TimeInterval]>(initialState: [])
            let clock = world.clock
            func within(_ seconds: TimeInterval, _ times: [TimeInterval]) -> Bool {
                let now = clock.timestamp
                return times.contains { now - $0 < seconds }
            }
            func slack() -> SuggestionsField {
                world.field(app: SuggestionsApps.slack) { services in
                    services.buttonUsedWithin = { within($0, clicks.withLock { $0 }) }
                    services.pointerUsedWithin = { within($0, clicks.withLock { $0 } + wheels.withLock { $0 }) }
                }
            }
            func wheel(_ field: SuggestionsField, _ steps: Int) {
                wheels.withLock { $0.append(clock.timestamp) }
                field.host.send(.scroll(steps))
            }

            let clicked = slack()
            clicked.type("#70")
            #expect(clicked.settle { clicked.issuesShown == Self.shown(1...5) }, "\(clicked.issuesShown)")
            clock.advance(0.5)
            clicks.withLock { $0.append(clock.timestamp) }
            #expect(!clicked.rows.isEmpty)
            clock.advance(0.5)
            wheel(clicked, 3)
            clock.advance(0.1)
            wheel(clicked, 0)
            #expect(clicked.host.session.caretMayHaveMoved(within: 60))
            clock.advance(0.5)
            #expect(!clicked.press(SuggestionKeys.enter), "Slack's")
            #expect(clicked.rows.isEmpty && clicked.document == "#70", "\(clicked.document)")

            let scrolled = slack()
            clock.advance(10)
            scrolled.type("#70")
            #expect(scrolled.settle { scrolled.issuesShown == Self.shown(1...5) }, "\(scrolled.issuesShown)")
            clock.advance(0.5)
            wheel(scrolled, 3)
            #expect(!scrolled.host.session.caretMayHaveMoved(within: 5), "the click was before the token")
            clock.advance(0.5)
            #expect(scrolled.press(SuggestionKeys.enter), "the rows'")
            #expect(scrolled.document.hasPrefix("#700") && scrolled.document != "#70", "\(scrolled.document)")
        }
    }

    @Test func theWheelChoosesWhereNoneIsChosen() async throws {
        try await inEnglish {
            for steps in [1, -1] {
                let world = SuggestionsWorld()
                try world.github(items: Self.issues(23), manifest: SuggestionsPlugins.githubManifest(query: false))
                let field = world.field()
                field.type("#7001")
                #expect(field.settle { field.issuesShown == ["#7001"] }, "\(field.issuesShown)")
                #expect(Self.state(field) == (nil, nil), "\(Self.state(field))")
                field.host.send(.scroll(steps))
                #expect(Self.state(field) == (0, nil), "\(steps): \(Self.state(field))")
            }
        }
    }

    @Test func aClickAfterTheWheelPutsInTheRowClicked() async throws {
        try await inEnglish {
            let field = try Self.typedHash7(23)
            #expect(field.settle { field.issuesShown == Self.shown(1...5) }, "\(field.issuesShown)")
            field.host.send(.scroll(7))
            #expect(field.issuesShown == Self.shown(4...8) && Self.state(field) == (4, "4–8 / 23"), "\(field.issuesShown) \(Self.state(field))")
            field.host.send(.pick(1))
            #expect(field.document == "#7005", "\(field.document)")
        }
    }

    @Test func aNewTokenStartsAtTheFirstRow() async throws {
        try await inEnglish {
            let field = try Self.typedHash7(23)
            #expect(field.settle { field.issuesShown == Self.shown(1...5) }, "\(field.issuesShown)")
            for _ in 1...7 { field.press(SuggestionKeys.down) }
            #expect(Self.state(field) == (4, "4–8 / 23"), "\(Self.state(field))")
            field.host.send(.scroll(3))
            #expect(Self.state(field) == (4, "7–11 / 23"), "\(Self.state(field))")
            field.type("01")
            #expect(field.settle { field.issuesShown == Self.shown(10...14) } && Self.state(field) == (0, "1–5 / 10"),
                    "\"#701\": \(field.issuesShown) \(Self.state(field))")
        }
    }

    @Test func aCustomCommandsRowsScroll() async throws {
        try await inEnglish {
            final class Tickets: CommandCompletionRuntime, @unchecked Sendable {
                func list(_ command: CustomCommand) async throws -> Data {
                    Data((100...111).map { "JIRA-\($0)\tTicket \($0)" }.joined(separator: "\n").utf8)
                }
                func query(_ text: String, _ command: CustomCommand) async throws -> Data { Data() }
            }
            let world = SuggestionsWorld()
            world.switches.commands = [CustomCommand(name: "jira", type: .suggestions, argv: ["/Users/me/bin/jira-list"], prefix: "JIRA-")]
            let field = world.field { $0.suggestions.commandRuntime = Tickets() }
            field.type("JIRA-1")
            #expect(field.settle { field.rows.map(\.text) == (100...104).map { "JIRA-\($0)" } }, "\(field.rows.map(\.text))")
            #expect(Self.state(field) == (0, "1–5 / 12"), "\(Self.state(field))")
            for _ in 1...5 { field.press(SuggestionKeys.down) }
            #expect(field.rows.map(\.text) == (101...105).map { "JIRA-\($0)" } && Self.state(field) == (4, "2–6 / 12"),
                    "\(field.rows.map(\.text)) \(Self.state(field))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "JIRA-105", "\(field.document)")
        }
    }

    @Test func codesRowsScroll() async throws {
        try await inEnglish {
            let keywords = (1...12).map { String(format: "pa%02d", $0) }
            let world = SuggestionsWorld()
            world.addCode("example", packs: [CodingLanguagePack(language: "example", title: "Example", version: "1.0.0",
                                                                keywords: keywords, snippets: [])])
            let field = world.codeField()
            field.type("pa")
            #expect(field.settle { field.rows.map(\.text) == Array(keywords.prefix(5)) }, "\(field.rows.map(\.text))")
            #expect(Self.state(field) == (0, "1–5 / 12"), "\(Self.state(field))")
            for _ in 1...5 { field.press(SuggestionKeys.down) }
            #expect(field.rows.map(\.text) == Array(keywords[1...5]) && Self.state(field) == (4, "2–6 / 12"),
                    "\(field.rows.map(\.text)) \(Self.state(field))")
            #expect(field.press(SuggestionKeys.enter))
            #expect(field.document == "pa06", "\(field.document)")
        }
    }

    @Test func theKeysTheRowsTakeSaySo() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: Self.issues(8), manifest: SuggestionsPlugins.githubManifest(query: false))
            for key in [SuggestionKeys.down, SuggestionKeys.up, SuggestionKeys.right, SuggestionKeys.escape, SuggestionKeys.tab, SuggestionKeys.enter] {
                let field = world.field()
                field.type("#7")
                #expect(field.settle { !field.rows.isEmpty })
                let before = field.host.outputs.count
                #expect(field.press(key))
                let after = Array(field.host.outputs.dropFirst(before))
                let took = after.filter { $0 == .rowsTookKey }.count, rowByKey = after.filter { $0 == .rowByKey }.count
                if key == SuggestionKeys.tab || key == SuggestionKeys.enter {
                    #expect(took == 0 && rowByKey == 1, "\(key.key): \(after)")
                } else {
                    #expect(took == 1 && after.first == .rowsTookKey && rowByKey == 0, "\(key.key): \(after)")
                }
            }
            let field = world.field()
            field.type("#7")
            #expect(field.settle { !field.rows.isEmpty })
            let before = field.host.outputs.count
            field.type("0")
            #expect(!field.host.outputs.dropFirst(before).contains(.rowsTookKey))
        }
    }
}
