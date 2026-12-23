import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TwoCommandsRowsAcceptanceTests {
    typealias Rig = TwoCommandsRig

    enum Order: CaseIterable, Sendable {
        case textLast, textBetween, textAroundTheSecondName

        func request(_ pair: TwoCommands) -> String {
            switch self {
            case .textLast: pair.written + " see you at the station"
            case .textBetween: pair.opening + "see you at the station " + pair.alsoSecond + " "
            case .textAroundTheSecondName: pair.opening + "see you " + pair.alsoSecond + " at the station"
            }
        }
    }

    enum Ending: CaseIterable, Sendable {
        case chinese, fullStop

        var mode: Language { self == .chinese ? .chinese : .english }
        var keys: String { self == .chinese ? "nihao " : text }
        var text: String { self == .chinese ? "你好" : "see you at the station." }
    }

    enum Pick: CaseIterable, Sendable {
        case zero, click

        func original(in rig: Rig) throws {
            switch self {
            case .zero: rig.type("0")
            case .click: rig.host.send(.pick(try #require(rig.rows.firstIndex { $0.comment == "Original" }, "\(rig.listed)")))
            }
        }
    }

    @Test(arguments: TwoCommands.some, Order.allCases)
    func bothRowsShowWhatTheUserWroteWithoutTheSecondName(_ pair: TwoCommands, _ order: Order) async throws {
        try await withInterfaceLanguage("en") {
            for pick in Pick.allCases {
                let rig = Rig(pair)
                try rig.ask(order.request(pair))
                rig.expectShown(Rig.text)
                #expect(!rig.rows.contains { $0.text.contains(pair.alsoSecond) }, "\(rig.listed)")
                #expect(rig.listed.filter(Rig.versions.contains) == Rig.versions, "\(rig.listed)")
                try pick.original(in: rig)
                #expect(rig.host.document == Rig.text && rig.composer.phase == .idle, "\(pick): \(rig.host.document)")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func overASelectionBothRowsShowTheSelectedText(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for pick in Pick.allCases {
                let rig = Rig(pair, selecting: true)
                try rig.ask(pair.written + " ")
                rig.expectShown(Rig.selected)
                #expect(!rig.rows.contains { $0.text.contains(pair.alsoSecond) }, "\(rig.listed)")
                try pick.original(in: rig)
                #expect(rig.host.document == Rig.documentWithSelection && rig.composer.phase == .idle, "\(pick): \(rig.host.document)")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func withASelectionAndATextTheOriginalIsTheSelectedText(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair, selecting: true)
            try rig.ask(pair.written + " for the whole company", answering: ["The board meets on Thursday, colleagues."])
            let zero = try #require(rig.rows.first { $0.label == "0" }, "\(rig.listed)")
            #expect(zero.text == Rig.selected && !rig.rows.contains { $0.text.contains(pair.alsoSecond) }, "\(rig.listed)")
            rig.type("0")
            #expect(rig.host.document == Rig.documentWithSelection, "\(rig.host.document)")
        }
    }

    @Test(arguments: TwoCommands.some)
    func theRowsShowItWhileTheAnswerIsAwaitedAndAfterAFailure(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for (selecting, request, text) in [(false, pair.written + " " + Rig.text, Rig.text), (true, pair.written + " ", Rig.selected)] {
                let rig = Rig(pair, selecting: selecting)
                rig.open(request)
                RAStubProtocol.enqueue(rig.rig.world.server, .status(400))
                rig.host.press(FakeHost.enter)
                guard case .translating = rig.composer.phase else {
                    Issue.record("the premise: a request runs, not \(rig.composer.phase)")
                    return
                }
                rig.expectShown(text, numbered: false, "waiting:")
                try rig.rig.finish()
                #expect(!rig.listed.contains(where: Rig.versions.contains) && rig.composer.refineError != nil, "the premise: it failed: \(rig.listed)")
                rig.expectShown(text, "failed:")
                let before = rig.rig.requests
                try rig.act()
                rig.expectShown(text, "again:")
                #expect(rig.rig.requests == before + 1)
                rig.expectBoth(try rig.sent(before), about: text)
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func aKeptResultThatIsOpenedAgainShowsTheTextWithoutTheName(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for (selecting, request, text) in [(false, pair.written + " " + Rig.text, Rig.text), (true, pair.written + " ", Rig.selected)] {
                for pick in Pick.allCases {
                    let rig = Rig(pair, selecting: selecting)
                    try rig.ask(request)
                    try rig.reopenKept()
                    #expect(rig.rig.requests == 1 && rig.listed.filter(Rig.versions.contains) == Rig.versions, "the premise: \(rig.listed)")
                    rig.expectShown(text, "opened again:")
                    try pick.original(in: rig)
                    #expect(rig.host.document == text, "\(pick): \(rig.host.document)")
                }
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func afterAFollowUpTheFirstRoundShowsTheTextWithoutTheName(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for (selecting, request, text) in [(false, pair.written + " " + Rig.text, Rig.text), (true, pair.written + " ", Rig.selected)] {
                for again in [false, true] {
                    let rig = Rig(pair, selecting: selecting)
                    try rig.ask(request)
                    if again { try rig.reopenKept() }
                    rig.type("shorter")
                    try rig.act(answering: ["Until then."])
                    #expect(rig.you == [text, "shorter"], "opened again \(again): \(rig.you)")
                    #expect(rig.rows.first { $0.roundName == "Round 1" }?.said == text, "\(rig.rows.map(\.roundName))")
                    rig.expectBoth(try rig.sent(1), about: text)
                    #expect(try rig.sent(1).lastUser.contains("shorter"))
                }
            }
        }
    }
}

extension TwoCommandsRowsAcceptanceTests {
    @Test(arguments: TwoCommands.some, Order.allCases)
    func theModelGetsTheTextOnceWithoutANameAndIsAskedForBoth(_ pair: TwoCommands, _ order: Order) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair)
            try rig.ask(order.request(pair))
            try rig.expectOnlyRequest(about: Rig.text)
        }
    }

    @Test(arguments: TwoCommands.some, Ending.allCases)
    func rightAfterATextWithoutASpaceTheNameIsNoPartOfItEither(_ pair: TwoCommands, _ typed: Ending) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair)
            rig.composer.setInputMode(typed.mode)
            rig.open(pair.opening + typed.keys + pair.alsoSecond)
            #expect(rig.listed.contains(pair.second), "the premise: the name is offered: \(rig.listed)")
            rig.host.press(FakeHost.enter)
            #expect(rig.rig.requests == 0 && rig.host.document.isEmpty, "the name is completed: \(rig.composer.draft)")
            try rig.act()
            rig.expectShown(typed.text)
            try rig.expectOnlyRequest(about: typed.text)
        }
    }

    @Test(arguments: TwoCommands.some)
    func theModelGetsTheUsersOwnPromptsOfBoth(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let own = ["improve": "Say it like a pirate.", "translate": "Say it like a lawyer."]
            let rig = Rig(pair) { config in
                for (preset, prompt) in own { config.presetCommands[preset] = PresetOverride(name: pair.names.overrides[preset]?.name, prompt: prompt) }
            }
            try rig.ask(pair.written + " " + Rig.text)
            let sent = try rig.sent()
            #expect(own.values.allSatisfy(sent.system.contains), "\(sent.system)")
            #expect(sent.messages.map(\.text) == [Rig.text], "\(sent.messages)")
            rig.expectShown(Rig.text)
        }
    }

    @Test(arguments: TwoCommands.some, Order.allCases)
    func withAKeyCombinationTheStoredCharacterIsText(_ pair: TwoCommands, _ order: Order) async throws {
        try await withInterfaceLanguage("en") {
            let request = order.request(pair).trimmingCharacters(in: .whitespaces), text = String(request.dropFirst(pair.opening.count))
            #expect(text.contains(pair.alsoSecond), "the premise")
            for pick in Pick.allCases {
                let rig = Rig.byChord(pair)
                try rig.ask(request)
                rig.expectShown(text)
                #expect(rig.rig.requests == 1)
                rig.expectOnlyTheFirst(try rig.sent(), about: text)
                try rig.reopenKept()
                rig.expectShown(text, "opened again:")
                try pick.original(in: rig)
                #expect(rig.host.document == text, "\(pick): \(rig.host.document)")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func withAKeyCombinationAFollowUpKeepsTheCharacterToo(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig.byChord(pair), text = pair.alsoSecond + " " + Rig.text
            try rig.ask(pair.opening + text)
            rig.type("shorter")
            try rig.act(answering: ["Until then."])
            #expect(rig.you == [text, "shorter"], "\(rig.you)")
            #expect(Rig.times(text, in: try rig.sent(1).messages.map(\.text).joined(separator: "\n")) == 1)
        }
    }

    @Test(arguments: TwoCommands.some, Pick.allCases)
    func oneCommandAloneIsAsBefore(_ pair: TwoCommands, _ pick: Pick) async throws {
        try await withInterfaceLanguage("en") {
            for text in ["see you", "mail me at a\(pair.alsoSecond).com", "\(pair.second) it", "see \(pair.alsoSecond)x too"] {
                let rig = Rig(pair)
                try rig.ask(pair.opening + text)
                rig.expectShown(text)
                #expect(rig.rig.requests == 1)
                rig.expectOnlyTheFirst(try rig.sent(), about: text)
                try pick.original(in: rig)
                #expect(rig.host.document == text, "\(rig.host.document)")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func oneCommandAloneOverASelectionIsAsBefore(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair, selecting: true)
            try rig.ask(pair.opening)
            rig.expectShown(Rig.selected)
            #expect(rig.rig.requests == 1)
            rig.expectOnlyTheFirst(try rig.sent(), about: Rig.selected)
            rig.type("0")
            #expect(rig.host.document == Rig.documentWithSelection)
        }
    }
}
