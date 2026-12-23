import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadBlanksToldWithTheKeyAcceptanceTests {
    typealias Slack = SelectionReadSlacksEmptyBoxAcceptanceTests
    typealias Box = Slack.Box
    typealias Place = Slack.Place
    typealias Ending = Slack.Ending
    typealias Failure = Slack.Failure
    typealias MagicKey = Slack.MagicKey

    enum Way: CaseIterable, Sendable {
        case escape, shiftReturn, gear, right, click, commit, escapeAfterTheFocusWasElsewhere

        static let waitingForTheRead: [Way] = [.escape, .shiftReturn, .gear]
        static let endingTheRead: [Way] = [.right, .click, .commit, .escapeAfterTheFocusWasElsewhere]

        var opens: [SettingsPlace?] { self == .gear ? [nil] : [] }

        func go(_ box: Box, sourceLocation: SourceLocation = #_sourceLocation) {
            switch self {
            case .escape: box.press(FakeHost.escape)
            case .shiftReturn: box.press(shiftEnterKey)
            case .gear: box.clickTheGear()
            case .right:
                let taken = box.press(FakeHost.right)
                #expect(!taken, "the right arrow didn't reach the app", sourceLocation: sourceLocation)
            case .click: box.host.send(.pointerDown)
            case .commit: box.host.send(.commit)
            case .escapeAfterTheFocusWasElsewhere:
                box.host.send(.blur)
                box.host.focus()
                box.press(FakeHost.escape)
            }
        }
    }

    struct Late: Sendable, CustomTestStringConvertible {
        let word: Place
        let told: Range<Int>

        var testDescription: String { "\(told) told, \(word.testDescription) read" }
    }

    static let blanks = Place.blanksOfAnApp.filter { $0.selection != Place.slack.selection }
    static let late = [Late(word: Place(document: "one   two", selection: 6..<9), told: 3..<6),
                       Late(word: Place(document: "\n\nBye", selection: 2..<5), told: 0..<2)]

    static func box(_ place: Place, _ magicKey: MagicKey = .at, actionKey: ActionKey = .enter, noAI: Bool = false) -> Box {
        Box(place, magicKey, actionKey: actionKey, telling: .withTheKeyAndAfterIt, noAI: noAI)
    }

    @Test(arguments: blanks, Ending.unread)
    func onceTheReadEndedWithoutAnAnswerTheWordsGoIn(place: Place, ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            for magicKey in MagicKey.allCases {
                for way in Way.allCases where way != .right || ending == .gaveUp {
                    let box = Self.box(place, magicKey), note = "\(way), \(magicKey)"
                    try box.type("tr hello", thenEndingTheReadBy: ending)
                    box.expectEscSays("as typed", note)
                    way.go(box)
                    box.expectHolds(magicKey.rawValue + "tr hello", opening: way.opens, note)
                }
            }
        }
    }

    @Test(arguments: blanks, Way.waitingForTheRead)
    func whatWaitsForTheReadPutsTheWordsInWhereItBringsNothing(place: Place, way: Way) async throws {
        try await withInterfaceLanguage("en") {
            for ending in [Ending.gaveUp, .answered] {
                for sentence in Slack.sentences {
                    let box = Self.box(place), note = "\(sentence), \(ending)"
                    try box.type(sentence)
                    way.go(box)
                    #expect(box.host.composer.selectionPending && box.host.settingsOpened.isEmpty, "\(note): it didn't wait")
                    #expect(box.host.document == place.document && box.host.panel != nil, "\(note), while it waits: \(box.shown)")
                    ending.end(box)
                    box.expectHolds("@" + sentence, opening: way.opens, note)
                }
            }
        }
    }

    @Test(arguments: blanks, Way.endingTheRead)
    func whatEndsTheReadPutsTheWordsIn(place: Place, way: Way) async throws {
        try await withInterfaceLanguage("en") {
            for magicKey in MagicKey.allCases {
                for typed in ["hello", "tr hello"] {
                    let box = Self.box(place, magicKey), note = "\(typed), \(magicKey)"
                    try box.type(typed)
                    way.go(box)
                    box.expectHolds(magicKey.rawValue + typed, "\(note), at once")
                    box.host.answerFieldReads()
                    box.expectHolds(magicKey.rawValue + typed, "\(note), after the late answer")
                }
            }
        }
    }

    @Test(arguments: blanks, Failure.allCases)
    func returnAfterAFailedCommandPutsTheWordsIn(place: Place, failure: Failure) async throws {
        try await withInterfaceLanguage("en") {
            for ending in Ending.unread {
                let box = Self.box(place, actionKey: .optionSpace)
                try box.type(failure.command + " hello", thenEndingTheReadBy: ending)
                try box.fail(failure)
                let taken = box.press(FakeHost.enter)
                #expect(taken, "\(ending)")
                box.expectHolds("hello", opening: failure.opens, "\(ending)")
            }
        }
    }

    @Test(arguments: blanks, [ActionKey.enter, .optionSpace])
    func whereNothingIsOfferedReturnAndTheActionKeyPutTheWordsIn(place: Place, actionKey: ActionKey) async throws {
        try await withInterfaceLanguage("en") {
            for pressedWhileTheReadGoesOn in [false, true] {
                let box = Self.box(place, actionKey: actionKey, noAI: true), note = "while the read goes on: \(pressedWhileTheReadGoesOn)"
                try box.type("hello there")
                try #require(box.host.composer.oneAtRows.isEmpty, "the premise: nothing is offered: \(box.shown)")
                if !pressedWhileTheReadGoesOn { box.host.selectionReadsGiveUp() }
                let taken = box.press(actionKey == .enter ? FakeHost.enter : optionSpace)
                #expect(taken, "\(note)")
                if pressedWhileTheReadGoesOn {
                    #expect(box.host.document == place.document, "\(note): \(box.shown)")
                    box.host.selectionReadsGiveUp()
                }
                box.expectHolds("@hello there", note)
            }
        }
    }

    @Test(arguments: blanks)
    func whileTheReadGoesOnTheHintSaysAsTyped(place: Place) async throws {
        try await withInterfaceLanguage("en") {
            for typed in ["hello", "tr hello"] {
                let box = Self.box(place)
                try box.type(typed)
                box.expectEscSays("as typed", typed)
            }
        }
    }

    @Test(arguments: late, Way.allCases)
    func aWordTheReadFindsIsLeftAlone(late: Late, way: Way) async throws {
        try await withInterfaceLanguage("en") {
            for goneAfterTheRead in [true, false] where goneAfterTheRead || Way.waitingForTheRead.contains(way) {
                let box = Box(late.word, telling: .withTheKeyAndAfterIt, toldWithTheKey: late.told)
                try box.type("tr hello")
                if !goneAfterTheRead { way.go(box) }
                box.host.answerFieldReads()
                if goneAfterTheRead {
                    try #require(box.host.composer.selection?.range == late.word.selection, "the premise: the word was read: \(box.shown)")
                    box.expectEscSays("cancel, the selection stays", "\(way)")
                    way.go(box)
                }
                box.expectUntouched(opening: way.opens, "after the read: \(goneAfterTheRead)")
            }
        }
    }

    @Test(arguments: blanks, Way.allCases)
    func whereTheKeyToldNoTextAndTheReadBringsNothingNothingGoesIn(place: Place, way: Way) async throws {
        try await withInterfaceLanguage("en") {
            let box = Box(place)
            try box.type("tr hello", thenEndingTheReadBy: .gaveUp)
            box.expectEscSays("cancel, the selection stays", "\(way)")
            way.go(box)
            box.expectUntouched(opening: way.opens, "\(way)")
        }
    }

    @Test(arguments: blanks)
    func theGearDropsAShortWord(place: Place) async throws {
        try await withInterfaceLanguage("en") {
            for word in Slack.shortWords {
                for clickedAfterTheRead in [true, false] {
                    let box = Self.box(place), note = "\(word), after the read: \(clickedAfterTheRead)"
                    try box.type(word)
                    if clickedAfterTheRead { box.host.selectionReadsGiveUp() }
                    box.clickTheGear()
                    box.host.selectionReadsGiveUp()
                    box.expectUntouched(opening: [nil], note)
                }
            }
        }
    }
}
