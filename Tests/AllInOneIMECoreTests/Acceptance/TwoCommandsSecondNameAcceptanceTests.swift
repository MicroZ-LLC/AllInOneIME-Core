import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TwoCommandsSecondNameAcceptanceTests {
    typealias Rig = TwoCommandsRig

    enum Way: CaseIterable, Sendable {
        case enter, commandEnter, keypadEnter, space, tab, digit, click

        func pick(_ name: String, in rig: Rig) throws {
            let row = try #require(rig.rows.firstIndex { $0.text == name }, "\(name) is not in the list: \(rig.listed), draft \(rig.composer.draft)")
            switch self {
            case .enter: rig.host.press(FakeHost.enter)
            case .commandEnter: rig.host.press(SelectionReadRig.commandReturn)
            case .keypadEnter: rig.host.press(SelectionReadRig.keypadEnter)
            case .space: rig.host.press(FakeHost.space)
            case .tab: rig.host.press(FakeHost.tab)
            case .digit: rig.type(rig.rows[row].label)
            case .click: rig.host.send(.pick(row))
            }
        }
    }

    static let starts: [(mode: Language, selecting: Bool, keys: String, text: String)] = [
        (.english, false, "", ""), (.english, true, "", ""), (.english, false, "see you ", "see you "),
        (.chinese, false, "", ""), (.chinese, true, "", ""), (.chinese, false, "nihao ", "你好"),
    ]

    @Test(arguments: TwoCommands.all, starts.indices)
    func theRowStaysInTheListUpToAndIncludingTheLastLetter(_ pair: TwoCommands, _ start: Int) async {
        await withInterfaceLanguage("en") {
            let (mode, selecting, keys, text) = Self.starts[start]
            let rig = Rig(pair, selecting: selecting)
            rig.host.composer.setInputMode(mode)
            rig.open(pair.opening + keys + pair.trigger)
            #expect(rig.composer.draft == pair.opening + text + pair.trigger, "the premise: \(rig.composer.draft)")
            #expect(rig.listed.contains(pair.second) && !rig.listed.contains(pair.first), "no letter: \(rig.listed)")
            for end in pair.second.indices {
                rig.type(String(pair.second[end]))
                let typed = String(pair.second[...end])
                #expect(rig.composer.draft == pair.opening + text + pair.trigger + typed, "\(rig.composer.draft)")
                #expect(rig.listed.contains(pair.second), "\(typed): \(rig.listed)")
            }
            #expect(rig.listed.first == pair.second && rig.host.panel?.highlighted == 0, "the complete name: \(rig.listed)")
            #expect(rig.host.document == (selecting ? Rig.documentWithSelection : ""), "\(rig.host.document)")
        }
    }

    @Test(arguments: TwoCommands.some)
    func theRowIsThereAgainWhenTheUserGoesBackIntoTheName(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(pair)
            rig.open(pair.written + " ")
            #expect(rig.listed.isEmpty, "\(rig.listed)")
            for count in stride(from: pair.second.count, through: 1, by: -1) {
                rig.host.press(KRRig.delete)
                #expect(rig.composer.draft == pair.opening + pair.trigger + pair.second.prefix(count), "\(rig.composer.draft)")
                #expect(rig.listed.contains(pair.second), "\(rig.composer.draft): \(rig.listed)")
            }
        }
    }

    @Test(arguments: TwoCommands.some, Way.allCases)
    func theCompleteNameIsPickedLikeAPartOfIt(_ pair: TwoCommands, _ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            for selecting in [false, true] {
                func after(_ typed: Substring, _ way: Way) throws -> Rig.State {
                    let rig = Rig(pair, selecting: selecting)
                    rig.open(pair.opening + pair.trigger + typed)
                    try way.pick(pair.second, in: rig)
                    return rig.state
                }
                let part = try after(pair.second.dropLast(), .enter), whole = try after(pair.second[...], way)
                #expect(whole == part, "selecting \(selecting)")
                #expect(whole.draft == pair.written + " " && whole.phase == .drafting && whole.requests == 0, "\(whole)")
                #expect(whole.document == (selecting ? Rig.documentWithSelection : ""), "\(whole.document)")
                let panel = try #require(whole.panel, "the panel stays")
                #expect(panel.rows.isEmpty && panel.input?.text.hasSuffix("\(pair.second) › ") == true, "\(panel)")
            }
        }
    }

    @Test(arguments: TwoCommands.all)
    func theNextReturnStartsOneRequestForTheTextTypedAfterTheNames(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair)
            rig.open(pair.written)
            rig.host.press(FakeHost.enter)
            rig.type(Rig.text)
            #expect(rig.composer.draft == pair.written + " " + Rig.text && rig.rig.requests == 0 && rig.host.document.isEmpty, "\(rig.state)")
            try rig.act()
            try rig.expectOnlyRequest(about: Rig.text)
            #expect(rig.host.document.isEmpty)
        }
    }

    @Test(arguments: TwoCommands.some)
    func theNextReturnStartsOneRequestForTheTextBeforeTheSecondName(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair)
            rig.open(pair.opening + Rig.text + " " + pair.alsoSecond)
            rig.host.press(FakeHost.enter)
            #expect(rig.composer.draft == pair.opening + Rig.text + " " + pair.alsoSecond + " " && rig.rig.requests == 0, "\(rig.state)")
            #expect(rig.host.document.isEmpty)
            try rig.act()
            try rig.expectOnlyRequest(about: Rig.text)
            #expect(rig.host.document.isEmpty)
        }
    }

    @Test(arguments: TwoCommands.some, Way.allCases)
    func theNextReturnStartsOneRequestForTheSelectedText(_ pair: TwoCommands, _ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair, selecting: true)
            rig.open(pair.written)
            try way.pick(pair.second, in: rig)
            #expect(rig.rig.requests == 0 && rig.host.document == Rig.documentWithSelection)
            try rig.act()
            try rig.expectOnlyRequest(about: Rig.selected)
            #expect(rig.host.document == Rig.documentWithSelection)
        }
    }

    @Test(arguments: TwoCommands.some)
    func withASelectionAndATextTheRequestDoesBothAsTheTextSays(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair, selecting: true)
            rig.open(pair.written)
            rig.host.press(FakeHost.enter)
            rig.type("for the whole company")
            #expect(rig.rig.requests == 0 && rig.host.document == Rig.documentWithSelection)
            try rig.act(answering: ["The board meets on Thursday, colleagues."])
            #expect(rig.rig.requests == 1)
            let asked = try rig.sent().messages.map(\.text).joined(separator: "\n")
            #expect(Rig.times(Rig.selected, in: asked) == 1 && Rig.times("for the whole company", in: asked) == 1, "\(asked)")
            #expect(asked.contains("translate, and improve it"), "\(asked)")
            #expect(!asked.contains(pair.trigger + pair.first) && !asked.contains(pair.alsoSecond), "\(asked)")
        }
    }

    @Test(arguments: TwoCommands.some)
    func anotherCommandThatBeginsLikeTheSecondNameComesAfterIt(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            let longer = CustomCommand(name: pair.second + "r", type: .snippet, text: "Better and better")
            let rig = Rig(pair, used: Array(repeating: longer.name, count: 12)) { $0.customCommands = [longer] }
            rig.open(pair.written)
            #expect(rig.listed.contains(longer.name) && rig.listed.first == pair.second && rig.host.panel?.highlighted == 0, "\(rig.listed)")
            rig.host.press(FakeHost.enter)
            #expect(rig.composer.draft == pair.written + " " && rig.host.document.isEmpty, "\(rig.composer.draft)")
        }
    }
}

extension TwoCommandsSecondNameAcceptanceTests {
    enum OtherActionKey: CaseIterable, Sendable {
        case optionTap, optionSpace, space, controlJ

        var key: ActionKey {
            switch self {
            case .optionTap: .optionTap
            case .optionSpace: .optionSpace
            case .space: .space
            case .controlJ: .shortcut(KeyShortcut(keyCode: 0x26, modifiers: .control, name: "⌃J"))
            }
        }

        func press(in host: FakeHost) {
            switch self {
            case .optionTap:
                host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [.option, .leftOption], timestamp: 100))
                host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [], timestamp: 100.1))
            case .optionSpace: host.press(AllInOneIMETestSupport.optionSpace)
            case .space: host.press(FakeHost.space)
            case .controlJ: host.press(KeyEvent(keyCode: 0x26, characters: "\n", charactersIgnoringModifiers: "j", modifiers: .control))
            }
        }
    }

    @Test(arguments: TwoCommands.some, OtherActionKey.allCases)
    func withAnotherActionKeyReturnStillCompletesTheName(_ pair: TwoCommands, _ action: OtherActionKey) async {
        await withInterfaceLanguage("en") {
            for (selecting, returnKey) in [(false, FakeHost.enter), (true, FakeHost.enter), (false, SelectionReadRig.keypadEnter)] {
                let rig = Rig(pair, selecting: selecting) { $0.actionKey = action.key }
                rig.open(pair.written)
                rig.host.press(returnKey)
                #expect(rig.composer.draft == pair.written + " " && rig.composer.phase == .drafting && rig.rig.requests == 0, "\(rig.state)")
                #expect(rig.host.document == (selecting ? Rig.documentWithSelection : "") && rig.host.panel != nil, "\(rig.host.document)")
            }
        }
    }

    @Test(arguments: TwoCommands.some, OtherActionKey.allCases)
    func theOtherActionKeyCompletesTheNameAndThenStartsOneRequest(_ pair: TwoCommands, _ action: OtherActionKey) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(pair, selecting: true) { $0.actionKey = action.key }
            rig.open(pair.written)
            action.press(in: rig.host)
            #expect(rig.composer.draft == pair.written + " " && rig.composer.phase == .drafting && rig.rig.requests == 0, "\(rig.state)")
            rig.rig.answers(Rig.versions)
            action.press(in: rig.host)
            try rig.rig.finish()
            try rig.expectOnlyRequest(about: Rig.selected)
            #expect(rig.host.document == Rig.documentWithSelection)
        }
    }

    @Test(arguments: TwoCommands.some, [nil] + OtherActionKey.allCases)
    func withoutATextReturnNeverPutsTheNamesIntoTheField(_ pair: TwoCommands, _ action: OtherActionKey?) async {
        await withInterfaceLanguage("en") {
            let keys = action == nil ? [FakeHost.enter, SelectionReadRig.keypadEnter, SelectionReadRig.commandReturn] : [FakeHost.enter]
            for (key, ending) in keys.map({ ($0, "") }) + [(FakeHost.enter, " ")] {
                for document in action == nil ? ["", "Dear all,\n"] : [""] {
                    let rig = Rig(pair) { if let action { $0.actionKey = action.key } }
                    rig.host.document = document
                    rig.open(pair.written + ending)
                    for number in 1...4 {
                        rig.host.press(key)
                        rig.settleRequest()
                        #expect(rig.host.document == document, "Return \(number): \(rig.host.document.debugDescription)")
                    }
                }
            }
        }
    }

    @Test(arguments: TwoCommands.all)
    func aCommandWrittenEarlierInTheRequestIsNotOfferedAgain(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            for request in [pair.written + " ", pair.written + " see you ", pair.opening + "see you " + pair.alsoSecond + " tomorrow "] {
                let rig = Rig(pair)
                rig.open(request + pair.trigger)
                #expect(rig.listed.contains("sig"), "the premise: the list is open after \(request): \(rig.listed)")
                #expect(!rig.listed.contains(pair.first) && !rig.listed.contains(pair.second), "after \(request): \(rig.listed)")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func norWhenItsNameStandsRightAfterATextWithoutASpace(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            for (mode, keys) in [(Language.chinese, "nihao "), (.english, "see you.")] {
                let rig = Rig(pair)
                rig.composer.setInputMode(mode)
                rig.open(pair.opening + keys + pair.alsoSecond + " " + pair.trigger)
                #expect(rig.listed.contains("sig"), "the premise: the list is open: \(rig.composer.draft) \(rig.listed)")
                #expect(!rig.listed.contains(pair.first) && !rig.listed.contains(pair.second), "\(rig.composer.draft): \(rig.listed)")
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func afterTheFirstCommandOnlyTheOtherOneIsOffered(_ pair: TwoCommands) async {
        await withInterfaceLanguage("en") {
            for request in [pair.opening, pair.opening + "see you "] {
                let rig = Rig(pair)
                rig.open(request + pair.trigger)
                #expect(rig.listed.contains(pair.second) && !rig.listed.contains(pair.first), "after \(request): \(rig.listed)")
            }
        }
    }
}
