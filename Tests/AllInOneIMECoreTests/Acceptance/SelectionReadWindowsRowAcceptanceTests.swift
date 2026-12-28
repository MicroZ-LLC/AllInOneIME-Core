import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, FrontContextOn())
struct SelectionReadWindowsRowAcceptanceTests {
    typealias Rows = AskRowsRig
    typealias Front = FrontContextAcceptanceTests
    typealias Place = SelectionReadSlacksEmptyBoxAcceptanceTests.Place

    struct Told: Sendable, CustomTestStringConvertible {
        let place: Place
        var range: Range<Int>?
        var text: String?

        var selected: String { (place.document as NSString).substring(with: NSRange(place.selection)) }

        var testDescription: String {
            "told \(range ?? place.selection)\(text.map { " " + $0.debugDescription } ?? ""), selected \(place.testDescription)"
        }
    }

    struct Request: Sendable, CustomTestStringConvertible {
        let keys: String
        let draft: String
        var pointsAtOnce = false

        init(_ keys: String, _ draft: String? = nil, pointsAtOnce: Bool = false) {
            (self.keys, self.draft, self.pointsAtOnce) = (keys, draft ?? keys, pointsAtOnce)
        }

        var english: Bool { keys == draft }
        var testDescription: String { draft }
    }

    enum Ending: CaseIterable, Sendable {
        case nothing, anEmptyText, whatIsSelected

        func end(_ field: Front.Field) {
            switch self {
            case .nothing: field.host.selectionReadsGiveUp()
            case .whatIsSelected: field.host.answerFieldReads()
            case .anEmptyText:
                let empty = Composer.Selection(text: "", range: 0..<0)
                for id in field.host.selectionReads { field.host.send(.selection(empty, id: id)) }
            }
        }
    }

    enum Way: CaseIterable, Sendable {
        case enter, tab, optionSpace, optionTap
        case click, digit, movedAwayAndBack
        case secondRow, secondRowClicked, secondRowByDigit

        static let keys: [Way] = [.enter, .tab, .optionSpace, .optionTap]
        static let chosen: [Way] = [.click, .digit, .movedAwayAndBack]
        static let secondRowChosen: [Way] = [.secondRow, .secondRowClicked, .secondRowByDigit]

        var actionKey: ActionKey {
            switch self {
            case .optionSpace: .optionSpace
            case .optionTap: .optionTap
            default: .enter
            }
        }

        func go(_ field: Front.Field) {
            func press(_ keys: KeyEvent...) { keys.forEach { SelectionReadWindowsRowAcceptanceTests.press(field, $0) } }
            switch self {
            case .enter: press(FakeHost.enter)
            case .tab: press(FakeHost.tab)
            case .optionSpace: press(AllInOneIMETestSupport.optionSpace)
            case .optionTap:
                field.host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [.option, .leftOption], timestamp: 100))
                field.host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [], timestamp: 100.1))
            case .click: field.host.send(.pick(0))
            case .digit: press(Rows.optionDigit(1))
            case .movedAwayAndBack: press(FakeHost.down, FakeHost.up, FakeHost.enter)
            case .secondRow: press(FakeHost.down, FakeHost.enter)
            case .secondRowClicked:
                Rows.waitForTheList(field.host)
                field.host.send(.pick(1))
            case .secondRowByDigit:
                Rows.waitForTheList(field.host)
                press(Rows.optionDigit(2))
            }
        }
    }

    enum Moment: CaseIterable, Sendable {
        case atOnce, beforeTheListChanges, whileTheWindowIsRead, afterThePause
    }

    static let english = Request("summarize this page"), englishQuestion = Request("question summarize this page")
    static let chinese = Request("zongjiezhege ", "总结这个", pointsAtOnce: true)
    static let chineseQuestion = Request("question zongjiezhege ", "question 总结这个", pointsAtOnce: true)
    static let notPointing = Request("what is the capital of France")
    static let commands = ["translate this", "improve this", "brief this", "reply "]
    static let brief = CustomCommand(name: "brief", type: .prompt, prompt: "Answer in one line.")

    static let slack = Told(place: .slack)
    static let blanks = [slack, Told(place: .slack, text: "\n"), Told(place: Place(document: "Hi\n\nBob", selection: 2..<4), text: "\n\n"),
                         Told(place: Place(document: "\u{FEFF}", selection: 0..<1))]

    static func press(_ field: Front.Field, _ key: KeyEvent) {
        var told = field.host.context
        (told.selection, told.selectionFollows) = (nil, false)
        field.host.press(key, with: told)
    }

    static func write(_ request: Request, in field: Front.Field) {
        for character in request.keys { press(field, character == " " ? FakeHost.space : k(String(character))) }
    }

    static func field(_ told: Told?, _ request: Request, actionKey: ActionKey = .enter, held: Bool = false, reads: Bool) -> Front.Field {
        var config = Front.config()
        config.actionKey = actionKey
        config.customCommands.append(brief)
        let field = Front.Field(Front.Shell(Front.window, held: held), config: config, app: Front.slackApp, english: request.english) { host in
            guard let told else { return }
            (host.document, host.selection, host.selectionReadsWait) = (told.place.document, told.place.selection, true)
        }
        var context = field.host.context
        if reads, let told {
            context.selectedRange = told.range ?? told.place.selection
            context.selection = told.text.map { Composer.Selection(text: $0, range: context.selectedRange) }
            context.selectionFollows = true
        }
        field.host.press(FakeHost.at, with: context)
        write(request, in: field)
        return field
    }

    static func reading(_ told: Told, _ request: Request, actionKey: ActionKey = .enter, held: Bool = false,
                        sourceLocation: SourceLocation = #_sourceLocation) throws -> Front.Field {
        let field = Self.field(told, request, actionKey: actionKey, held: held, reads: true)
        try #require(field.host.composer.selectionPending && field.host.composer.draft == "@" + request.draft,
                     "the premise: a read goes on: \(field.host.composer.draft); \(Rows.shown(field))", sourceLocation: sourceLocation)
        return field
    }

    static func nothingSelected(_ request: Request) -> Front.Field { Self.field(nil, request, reads: false) }

    static func selectedFromTheStart(_ told: Told, _ request: Request, sourceLocation: SourceLocation = #_sourceLocation) throws -> Front.Field {
        let field = Self.field(told, request, reads: false)
        try #require(field.host.composer.selection?.text == told.selected && !field.host.composer.selectionPending,
                     "the premise: \(Rows.shown(field))", sourceLocation: sourceLocation)
        return field
    }

    @discardableResult
    static func windowIsRead(_ field: Front.Field) async -> Bool {
        guard Rows.secondIndex(field) != nil else { return false }
        return await field.settle { Rows.comment(field).contains(Rows.windowChip) }
    }

    @discardableResult
    static func windowsRowIsFirst(_ field: Front.Field) async -> Bool {
        guard Rows.secondIndex(field) != nil else { return false }
        return await field.settle { Rows.secondIndex(field) == 0 && Rows.comment(field).contains(Rows.windowChip) }
    }

    static func does(_ way: Way, _ moment: Moment, _ told: Told, _ request: Request, thenTheReadEndsWith ending: Ending, _ note: String,
                     sourceLocation: SourceLocation = #_sourceLocation) async throws -> Front.Field {
        let field = try reading(told, request, actionKey: way.actionKey, held: moment == .whileTheWindowIsRead, sourceLocation: sourceLocation)
        let points = request.draft != notPointing.draft
        switch moment {
        case .atOnce:
            way.go(field)
        case .beforeTheListChanges:
            try #require(Rows.highlighted(field) == Rows.plain, "\(note): the premise: \(Rows.shown(field))", sourceLocation: sourceLocation)
            way.go(field)
            try #require(await windowsRowIsFirst(field), "\(note): the premise: the list changes: \(Rows.shown(field))", sourceLocation: sourceLocation)
        case .whileTheWindowIsRead:
            try #require(Rows.secondIndex(field) != nil, "\(note): not offered: \(Rows.shown(field))", sourceLocation: sourceLocation)
            try #require(await field.settle { field.shell.reads == 1 && (Rows.secondIndex(field) == 0 || !points) }, "\(note): \(Rows.shown(field))",
                         sourceLocation: sourceLocation)
            way.go(field)
        case .afterThePause:
            let ready = points ? await windowsRowIsFirst(field) : await windowIsRead(field)
            try #require(ready, "\(note): not offered or not read: \(Rows.shown(field))", sourceLocation: sourceLocation)
            way.go(field)
        }
        #expect(field.host.composer.selectionPending && field.model.requests.isEmpty, "\(note): it didn't wait for the read", sourceLocation: sourceLocation)
        ending.end(field)
        return field
    }

    static func expectAskedOnce(_ field: Front.Field, _ expected: String?, _ told: Told, _ note: String,
                                sourceLocation: SourceLocation = #_sourceLocation) async {
        guard field.host.composer.isLevelTwo || field.host.composer.startsWhenFrontRead else {
            Issue.record("\(note): nothing was asked: \(Rows.shown(field))", sourceLocation: sourceLocation)
            return
        }
        let sent = await Rows.sent(field)
        #expect(sent == expected, "\(note): \(sent ?? "nothing sent"); expected \(expected ?? "nothing")", sourceLocation: sourceLocation)
        await field.wait(0.3)
        #expect(field.model.requests.count == 1, "\(note): \(Rows.prompts(field))", sourceLocation: sourceLocation)
        #expect(field.host.document == told.place.document && field.host.selection == told.place.selection,
                "\(note): \(field.host.document.debugDescription)", sourceLocation: sourceLocation)
    }

    static func plainQuestion(_ request: Request) async throws -> String {
        let field = nothingSelected(request)
        try #require(Rows.highlighted(field) == Rows.plain, "the premise: \(Rows.shown(field))")
        let sent = try #require(await field.returnSends()?.prompt)
        try #require(!sent.contains(Front.marker), "the premise: \(sent)")
        return sent
    }

    static func questionWithTheWindow(_ request: Request) async throws -> String {
        let field = nothingSelected(request)
        try #require(await windowsRowIsFirst(field), "the premise: \(Rows.shown(field))")
        let sent = try #require(await field.returnSends()?.prompt)
        try #require(sent.contains(Rows.windowLine), "the premise: \(sent)")
        return sent
    }

    static func firstRowOfTheSelection(_ told: Told, _ request: Request) async throws -> String {
        let field = try selectedFromTheStart(told, request)
        let sent = try #require(await field.returnSends()?.prompt)
        try #require(sent.contains(">\n\(told.selected)\n</") && !sent.contains(Front.marker), "the premise: \(sent)")
        return sent
    }

    static func questionAboutTheSelection(_ told: Told, _ request: Request) async throws -> String {
        let field = try selectedFromTheStart(told, request)
        let ask = try #require(Rows.plainIndex(field), "the premise: \(Rows.shown(field))")
        Rows.waitForTheList(field.host)
        field.host.send(.pick(ask))
        let sent = try #require(await Rows.sent(field))
        try #require(sent.contains("<selected_text>\n\(told.selected)\n</selected_text>") && !sent.contains(Front.marker), "the premise: \(sent)")
        return sent
    }

    @Test(arguments: blanks, [english, chinese])
    func theWindowsRowIsOfferedBeforeTheReadEnds(told: Told, request: Request) async throws {
        let field = try Self.reading(told, request), usual = Self.nothingSelected(request)
        #expect(Rows.shown(field) == Rows.shown(usual), "at once: \(Rows.shown(field)); where nothing is read: \(Rows.shown(usual))")
        try #require(await Self.windowsRowIsFirst(usual), "the premise: \(Rows.shown(usual))")
        #expect(await Self.windowsRowIsFirst(field), "after the pause: \(Rows.shown(field))")
        #expect(field.host.composer.selectionPending, "the read was ended: \(Rows.shown(field))")
        #expect(Rows.highlighted(field) == Rows.second, "highlighted: \(Rows.highlighted(field) ?? "nothing")")
        #expect(Rows.shown(field) == Rows.shown(usual), "after the pause: \(Rows.shown(field)); where nothing is read: \(Rows.shown(usual))")
        #expect(field.model.requests.isEmpty, "\(Rows.prompts(field))")
    }

    static func expectAskedWithTheWindow(_ request: Request, _ way: Way, _ moment: Moment, _ told: Told, _ ending: Ending) async throws {
        let expected = try await questionWithTheWindow(request), note = "\(request.draft), \(moment)"
        let field = try await does(way, moment, told, request, thenTheReadEndsWith: ending, note)
        if moment == .whileTheWindowIsRead {
            await field.wait(0.2)
            #expect(field.model.requests.isEmpty, "\(note): it didn't wait for the window: \(Rows.prompts(field))")
            field.shell.letGo(4)
        }
        await expectAskedOnce(field, expected, told, note)
    }

    @Test(arguments: blanks, Ending.allCases)
    func returnOnItBeforeTheReadEndsAsksWithTheWindow(told: Told, ending: Ending) async throws {
        try await Self.expectAskedWithTheWindow(Self.english, .enter, .afterThePause, told, ending)
    }

    @Test(arguments: [english, chinese, englishQuestion, chineseQuestion], Ending.allCases)
    func returnOnItInSlacksEmptyBoxAsksWithTheWindow(request: Request, ending: Ending) async throws {
        for moment in [Moment.atOnce, .whileTheWindowIsRead, .afterThePause] where moment != .atOnce || request.pointsAtOnce {
            try await Self.expectAskedWithTheWindow(request, .enter, moment, Self.slack, ending)
        }
    }

    @Test(arguments: Way.keys + Way.chosen)
    func everyWayToDoItAsksWithTheWindow(way: Way) async throws {
        try await Self.expectAskedWithTheWindow(Self.english, way, .afterThePause, Self.slack, .whatIsSelected)
    }

    @Test(arguments: Way.keys + Way.chosen, Ending.allCases)
    func theRowThatStoodThereIsDoneWhenTheListChangesMeanwhile(way: Way, ending: Ending) async throws {
        let expected = try await Self.plainQuestion(Self.english)
        for told in way == .enter ? Self.blanks : [Self.slack] {
            let field = try await Self.does(way, .beforeTheListChanges, told, Self.english, thenTheReadEndsWith: ending, told.testDescription)
            await Self.expectAskedOnce(field, expected, told, told.testDescription)
        }
    }

    @Test(arguments: [Way.enter, .optionSpace, .optionTap], Ending.allCases)
    func theQuestionsRowThatStoodThereIsDoneWhenTheListChangesMeanwhile(way: Way, ending: Ending) async throws {
        let expected = try await Self.plainQuestion(Self.englishQuestion)
        let field = try await Self.does(way, .beforeTheListChanges, Self.slack, Self.englishQuestion, thenTheReadEndsWith: ending, "\(way)")
        await Self.expectAskedOnce(field, expected, Self.slack, "\(way)")
    }

    @Test(arguments: Way.secondRowChosen, Ending.allCases)
    func theWindowsRowChosenWhileItWasTheSecondAsksWithTheWindow(way: Way, ending: Ending) async throws {
        try await Self.expectAskedWithTheWindow(Self.english, way, .beforeTheListChanges, Self.slack, ending)
    }

    static func names(_ field: Front.Field, _ words: String) -> Bool { field.header.contains { $0.contains(words) } }

    static func windowIsNamed(_ field: Front.Field) async -> Bool { await field.settle { names(field, Rows.windowChip) } }

    @Test(arguments: commands)
    func aCommandAboutWhatIsInFrontTakesTheWindowBeforeTheReadEnds(draft: String) async throws {
        let request = Request(draft)
        for told in Self.blanks {
            let usual = Self.field(told, request, reads: false)
            try #require(await Self.windowIsNamed(usual), "the premise: \(usual.header)")
            let expected = try #require(await usual.returnSends()?.prompt)
            try #require(expected.contains(Front.marker), "the premise: \(expected)")
            for ending in told.text == nil ? Ending.allCases : [.whatIsSelected] {
                let field = try Self.reading(told, request), note = "\(told.testDescription), \(ending)"
                try #require(await Self.windowIsNamed(field), "\(note): not named before the read ends: \(field.header)")
                #expect(field.host.composer.selectionPending, "\(note): the read was ended: \(field.header)")
                ending.end(field)
                #expect(Self.names(field, Rows.windowChip), "\(note): the window went away: \(field.header)")
                Self.press(field, FakeHost.enter)
                await Self.expectAskedOnce(field, expected, told, note)
            }
            let field = try Self.reading(told, request), note = "\(told.testDescription), Return before the read ends"
            try #require(await Self.windowIsNamed(field), "\(note): not named: \(field.header)")
            Self.press(field, FakeHost.enter)
            field.host.answerFieldReads()
            await Self.expectAskedOnce(field, expected, told, note)
        }
    }

    enum Gone: CaseIterable, Sendable {
        case aiTurnedOffForTheApp, secureInputOn

        func happens(to field: Front.Field) {
            switch self {
            case .secureInputOn: field.secureInput.withLock { $0 = true }
            case .aiTurnedOffForTheApp:
                var config = field.host.session.services.loadSettings()
                config.changeProfile(for: Front.slackApp) { $0.noAI = true }
                let changed = config
                field.host.session.services.loadSettings = { changed }
            }
        }
    }

    static func expectNothingDone(_ field: Front.Field, _ told: Told, _ request: Request, _ note: String) async {
        #expect(field.host.document == told.place.document && field.host.selection == told.place.selection,
                "\(note): \(field.host.document.debugDescription)")
        #expect(field.host.panel != nil && field.host.composer.draft == "@" + request.draft, "\(note): \(field.host.composer.draft)")
        await field.wait(0.2)
        #expect(field.model.requests.isEmpty, "\(note): \(Rows.prompts(field))")
        #expect(field.host.panel != nil, "\(note): the panel went away")
    }

    @Test(arguments: Gone.allCases, Way.keys + Way.chosen)
    func whereTheRowIsGoneWhenTheReadEndsNothingIsDone(gone: Gone, way: Way) async throws {
        for (told, ending) in zip(Self.blanks, way == .enter ? Ending.allCases : [.nothing]) {
            let field = try Self.reading(told, Self.english, actionKey: way.actionKey), note = "\(told.testDescription), \(ending)"
            try #require(await Self.windowsRowIsFirst(field), "\(note): not offered: \(Rows.shown(field))")
            way.go(field)
            gone.happens(to: field)
            ending.end(field)
            #expect(!Rows.texts(field).contains(Rows.second), "\(note): the premise: the row is gone: \(Rows.shown(field))")
            await Self.expectNothingDone(field, told, Self.english, note)
            #expect(!field.host.composer.isLevelTwo, "\(note): \(Rows.shown(field))")
        }
    }

    @Test(arguments: Gone.allCases, [Way.enter, .optionSpace, .optionTap])
    func whereTheQuestionMayNotTakeTheWindowWhenTheReadEndsNothingIsSent(gone: Gone, way: Way) async throws {
        let field = try Self.reading(Self.slack, Self.englishQuestion, actionKey: way.actionKey)
        try #require(await Self.windowsRowIsFirst(field), "not offered: \(Rows.shown(field))")
        way.go(field)
        gone.happens(to: field)
        field.host.answerFieldReads()
        await Self.expectNothingDone(field, Self.slack, Self.englishQuestion, "\(way)")
    }
}
