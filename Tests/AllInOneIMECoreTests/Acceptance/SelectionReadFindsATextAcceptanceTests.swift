import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, FrontContextOn())
struct SelectionReadFindsATextAcceptanceTests {
    typealias Window = SelectionReadWindowsRowAcceptanceTests
    typealias Rows = AskRowsRig
    typealias Front = FrontContextAcceptanceTests
    typealias Place = Window.Place
    typealias Told = Window.Told
    typealias Request = Window.Request
    typealias Way = Window.Way
    typealias Moment = Window.Moment

    static let firstCharacter = Told(place: Place(document: "7 of 9", selection: 0..<1))
    static let texts = [firstCharacter, Told(place: Place(document: "one seven three", selection: 4..<9), text: " \n "),
                        Told(place: Place(document: "one   seven", selection: 6..<11), range: 3..<6, text: "   ")]
    static let later = (Place.laterCharacters + [.twoCharacters]).map { Told(place: $0) }

    static func inEveryText(_ way: Way, inTheFirst others: [Way]) -> [(Told, Way)] { texts.map { ($0, way) } + others.map { (firstCharacter, $0) } }

    static func expectNothingMoreOnceTheWindowIsRead(_ field: Front.Field, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) async {
        field.shell.letGo(4)
        await field.wait(0.2)
        #expect(field.model.requests.count == 1 && !Rows.sentTheWindow(field), "\(note), once the window is read: \(Rows.prompts(field))",
                sourceLocation: sourceLocation)
    }

    static func expectAsked(_ expected: String, _ way: Way, _ moment: Moment, _ told: Told, _ request: Request,
                            sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let note = "\(request.draft), \(moment)"
        let field = try await Window.does(way, moment, told, request, thenTheReadEndsWith: .whatIsSelected, note, sourceLocation: sourceLocation)
        await Window.expectAskedOnce(field, expected, told, note, sourceLocation: sourceLocation)
        if moment == .whileTheWindowIsRead { await expectNothingMoreOnceTheWindowIsRead(field, note, sourceLocation: sourceLocation) }
    }

    @Test(arguments: later)
    func whereALaterTextIsToldTheRowWaitsForTheRead(told: Told) async throws {
        for request in [Window.english, Window.chinese] {
            let expected = try await Window.firstRowOfTheSelection(told, request), field = try Window.reading(told, request)
            await field.wait(Rows.quiet)
            #expect(!Rows.everShownSecond(field) && field.shell.asks == 0, "\(request.draft): asked \(field.shell.asks); \(Rows.shown(field))")
            Way.enter.go(field)
            field.host.answerFieldReads()
            await Window.expectAskedOnce(field, expected, told, request.draft)
        }
    }

    @Test(arguments: inEveryText(.enter, inTheFirst: [.tab, .optionSpace, .optionTap]))
    func aKeyGoesToATextTheReadFinds(told: Told, way: Way) async throws {
        for request in [Window.english, Window.chinese, Window.notPointing] where way == .enter || request.draft == Window.english.draft {
            let expected = try await Window.firstRowOfTheSelection(told, request)
            for moment in Moment.allCases where moment != .beforeTheListChanges || request.draft == Window.english.draft {
                try await Self.expectAsked(expected, way, moment, told, request)
            }
        }
    }

    @Test(arguments: inEveryText(.click, inTheFirst: [.digit, .movedAwayAndBack] + Way.secondRowChosen))
    func aChosenRowAsksAboutATextTheReadFinds(told: Told, way: Way) async throws {
        for request in [Window.english, Window.chinese, Window.notPointing] where way == .click || request.draft == Window.english.draft {
            let expected = try await Window.questionAboutTheSelection(told, request)
            for moment in Moment.allCases where moment != .beforeTheListChanges || request.draft == Window.english.draft {
                try await Self.expectAsked(expected, way, moment, told, request)
            }
        }
    }

    @Test(arguments: inEveryText(.enter, inTheFirst: [.optionSpace, .optionTap]))
    func theQuestionIsAboutATextTheReadFinds(told: Told, way: Way) async throws {
        let expected = try await Window.firstRowOfTheSelection(told, Window.englishQuestion)
        for moment in Moment.allCases { try await Self.expectAsked(expected, way, moment, told, Window.englishQuestion) }
    }

    @Test(arguments: texts, Window.commands)
    func onceTheReadFindsATextTheWindowGoesAway(told: Told, draft: String) async throws {
        let request = Request(draft), known = try Window.selectedFromTheStart(told, request)
        let (header, expected) = (known.header, try #require(await known.returnSends()?.prompt))
        try #require(expected.contains(told.selected) && !expected.contains(Front.marker), "the premise: \(expected)")
        for held in [false, true] {
            let field = try Window.reading(told, request, held: held), note = "still being read: \(held)"
            let named = await field.settle { held ? field.shell.reads == 1 && Window.names(field, Rows.reading) : Window.names(field, Rows.windowChip) }
            try #require(named, "\(note): the premise: \(field.header)")
            field.host.answerFieldReads()
            #expect(field.host.composer.selection?.text == told.selected && field.header == header, "\(note): \(field.header); known from the start: \(header)")
            field.shell.letGo(4)
            await field.wait(0.3)
            #expect(field.header == header && field.host.composer.attachment == nil, "\(note), once the window is read: \(field.header)")
            #expect(field.model.requests.isEmpty, "\(note): \(Rows.prompts(field))")
            guard told.range == nil else { continue }
            Window.press(field, FakeHost.enter)
            await Window.expectAskedOnce(field, expected, told, note)
        }
    }

    @Test(arguments: texts, Window.commands.filter { $0 != "reply " })
    func returnOnACommandBeforeTheReadFindsATextGoesToIt(told: Told, draft: String) async throws {
        let request = Request(draft), known = try Window.selectedFromTheStart(told, request)
        let expected = try #require(await known.returnSends()?.prompt)
        for held in [false, true] {
            let field = try Window.reading(told, request, held: held), note = "the window still being read: \(held)"
            let named = await field.settle { held ? field.shell.reads == 1 && Window.names(field, Rows.reading) : Window.names(field, Rows.windowChip) }
            try #require(named, "\(note): the premise: \(field.header)")
            Window.press(field, FakeHost.enter)
            #expect(field.host.composer.selectionPending && field.model.requests.isEmpty, "\(note): Return didn't wait for the read")
            field.host.answerFieldReads()
            await Window.expectAskedOnce(field, expected, told, note)
            if held { await Self.expectNothingMoreOnceTheWindowIsRead(field, note) }
        }
    }
}
