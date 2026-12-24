import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadSecondNameAcceptanceTests {
    typealias Rig = SelectionReadRig

    struct Names: Sendable, CustomTestStringConvertible {
        let key: Rig.MagicKey
        let first: PresetCommand
        var second: PresetCommand { first.other }
        var trigger: String { key.rawValue }
        var opening: String { first.defaultName + " " + trigger }
        var written: String { trigger + opening + second.defaultName }
        var testDescription: String { written }

        static let all = [Rig.MagicKey.at, .tilde].flatMap { key in [PresetCommand.translate, .improve].map { Names(key: key, first: $0) } }
    }

    enum Completing: CaseIterable, Sendable {
        case enter, keypadEnter, tab, space, click

        func complete(_ name: String, in rig: Rig) throws {
            switch self {
            case .enter: rig.press(FakeHost.enter)
            case .keypadEnter: rig.press(Rig.keypadEnter)
            case .tab: rig.press(FakeHost.tab)
            case .space: rig.press(FakeHost.space)
            case .click:
                let row = try #require(rig.host.panel?.rows.firstIndex { $0.text == name }, "\(rig.shown)")
                rig.host.send(.pick(row))
            }
        }
    }

    static let selections: [Rig.Told] = [.notEmpty, .untold]

    static func listed(_ rig: Rig) -> [String] { rig.host.panel?.rows.map(\.text) ?? [] }

    static func expectOneRequestForBoth(_ rig: Rig, _ names: Names, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        rig.expectAskedOnce(aboutSelection: true, note, sourceLocation: sourceLocation)
        let sent = rig.requests.first.map(rig.texts) ?? ""
        for preset in PresetCommand.allCases {
            #expect(sent.contains(preset.defaultPrompt(language: "en")), "\(note): not told to \(preset): \(sent)", sourceLocation: sourceLocation)
        }
        let prompt = rig.requests.first?.prompt ?? ""
        #expect(!prompt.contains(names.trigger + names.second.defaultName), "\(note): \(prompt)", sourceLocation: sourceLocation)
    }

    static func reads(_ rig: Rig, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
        rig.expectStillReading(note, sourceLocation: sourceLocation)
        return rig.composer.selectionPending
    }

    static func startAndExpectBoth(_ rig: Rig, _ names: Names, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(rig.composer.draft == names.written + " ", "\(note), the names: \(rig.shown)", sourceLocation: sourceLocation)
        guard reads(rig, "\(note), the names", sourceLocation: sourceLocation) else { return }
        rig.press(FakeHost.enter)
        guard reads(rig, "\(note), Return", sourceLocation: sourceLocation) else { return }
        rig.host.answerFieldReads()
        expectOneRequestForBoth(rig, names, note, sourceLocation: sourceLocation)
    }

    @Test(arguments: Names.all, Completing.allCases)
    func aSecondNameTypedLetterByLetterAsksForBothAboutTheSelectedText(_ names: Names, _ completing: Completing) async throws {
        try await withInterfaceLanguage("en") {
            let name = names.second.defaultName
            let others: [(Rig.Told, String)] = completing == .enter ? [(.untold, name), (.notEmpty, String(name.prefix(3)))] : []
            for (told, letters) in [(Rig.Told.notEmpty, name)] + others {
                let rig = Rig(names.key, told: told), note = "told \(told), \(letters)"
                rig.type(names.opening)
                rig.expectStillReading("\(note), \(names.trigger)")
                for letter in letters {
                    rig.type(String(letter))
                    #expect(rig.composer.selectionPending && Self.listed(rig).contains(name), "\(note), \(letter): \(rig.shown)")
                }
                try completing.complete(name, in: rig)
                Self.startAndExpectBoth(rig, names, note)
            }
        }
    }

    @Test(arguments: Names.all)
    func theArrowKeysMoveInTheListOfTheSecondName(_ names: Names) async throws {
        try await withInterfaceLanguage("en") {
            for told in Self.selections {
                let rig = Rig(names.key, told: told) { services in
                    let load = services.loadSettings
                    services.loadSettings = {
                        var config = load()
                        config.customCommands = [TwoCommandsRig.snippet]
                        return config
                    }
                }
                rig.type(names.opening)
                let rows = Self.listed(rig)
                try #require(rows.first == names.second.defaultName && rows.count > 1, "the premise: \(rig.shown)")
                rig.press(FakeHost.down)
                rig.expectStillReading("told \(told), down")
                #expect(rig.host.panel?.highlighted == 1, "told \(told): \(String(describing: rig.host.panel?.highlighted))")
                rig.press(FakeHost.up)
                rig.expectStillReading("told \(told), up")
                #expect(rig.host.panel?.highlighted == 0, "told \(told): \(String(describing: rig.host.panel?.highlighted))")
                rig.press(FakeHost.tab)
                Self.startAndExpectBoth(rig, names, "told \(told)")
            }
        }
    }

    @Test(arguments: Names.all)
    func aLetterOfTheSecondNameIsTakenBackWithBackspace(_ names: Names) async {
        await withInterfaceLanguage("en") {
            for told in Self.selections {
                for wrong in ["", "q"] {
                    let rig = Rig(names.key, told: told), note = "told \(told), \(wrong)", name = names.second.defaultName
                    rig.type(names.opening + name.prefix(3) + wrong)
                    rig.press(backspaceKey)
                    rig.expectStillReading("\(note), Backspace")
                    let left = name.prefix(wrong.isEmpty ? 2 : 3)
                    #expect(rig.composer.draft == names.trigger + names.opening + left, "\(note): \(rig.shown)")
                    rig.type(String(name.dropFirst(left.count)))
                    rig.press(FakeHost.enter)
                    Self.startAndExpectBoth(rig, names, note)
                }
            }
        }
    }

    @Test(arguments: Names.all, ["", "hello "])
    func escapeTakesTheSecondNameAwayAndTheFirstIsDoneWithTheSelectedText(_ names: Names, _ words: String) async {
        await withInterfaceLanguage("en") {
            for told in Self.selections {
                let rig = Rig(names.key, told: told), opening = names.first.defaultName + " " + words
                rig.type(opening + names.trigger + names.second.defaultName.prefix(3))
                rig.press(FakeHost.escape)
                rig.expectStillReading("told \(told), Esc")
                #expect(rig.composer.draft == names.trigger + opening && Self.listed(rig).isEmpty, "told \(told): \(rig.shown)")
                rig.press(FakeHost.enter)
                guard Self.reads(rig, "told \(told), Return") else { continue }
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: true, holding: [words.trimmingCharacters(in: .whitespaces)].filter { !$0.isEmpty }, "told \(told)")
                #expect(rig.composer.activeCommand?.preset == names.first, "told \(told): \(rig.composer.activeCommand?.name ?? "-")")
                let sent = rig.requests.first.map(rig.texts) ?? ""
                #expect(!sent.contains(names.second.defaultPrompt(language: "en")), "told \(told): \(sent)")
            }
        }
    }

    @Test(arguments: [Rig.MagicKey.at, .tilde])
    func aQuestionWithAPersonsNameInItKeepsTheSelectedText(_ key: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            for told in Self.selections {
                for question in ["what does \(key.rawValue)john mean", "is \(key.rawValue)irene right", "who is \(key.rawValue)jack"] {
                    let rig = Rig(key, told: told), note = "told \(told), \(question)"
                    rig.type("question " + question)
                    rig.expectStillReading("\(note), typed")
                    rig.press(FakeHost.enter)
                    rig.expectStillReading("\(note), Return")
                    rig.host.answerFieldReads()
                    rig.expectAskedOnce(aboutSelection: true, holding: [question], note)
                    #expect(rig.composer.activeCommand == .question, "\(note)")
                }
            }
        }
    }
}
