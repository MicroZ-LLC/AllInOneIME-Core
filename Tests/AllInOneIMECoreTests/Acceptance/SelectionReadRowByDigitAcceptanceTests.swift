import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadRowByDigitAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum Again: CaseIterable, Sendable {
        case once, twice, held

        func press(_ key: KeyEvent, in rig: Rig) {
            rig.press(key)
            switch self {
            case .once: break
            case .twice: rig.press(key)
            case .held:
                let repeated = KeyEvent(keyCode: key.keyCode, characters: key.characters,
                                        charactersIgnoringModifiers: key.charactersIgnoringModifiers, modifiers: key.modifiers, isRepeat: true)
                for _ in 0..<6 { rig.press(repeated) }
            }
        }
    }

    static func digit(of id: String, in rig: Rig, sourceLocation: SourceLocation = #_sourceLocation) throws -> KeyEvent {
        let row = try #require(rig.composer.oneAtRows.firstIndex { $0.id == id }, "\(rig.shown)", sourceLocation: sourceLocation)
        if row > 0 { AskRowsRig.waitForTheList(rig.host) }
        return AskRowsRig.optionDigit(row + 1)
    }

    @Test(arguments: Again.allCases, Rig.MagicKey.allCases)
    func aCommandsRowIsTakenOnceAndNothingIsTyped(_ again: Again, _ magicKey: Rig.MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for told in magicKey == .at ? [Rig.Told.notEmpty, .untold] : [.notEmpty] {
                let rig = Rig(magicKey, told: told)
                rig.type("tr")
                let draft = rig.composer.draft
                again.press(try Self.digit(of: "command:translate", in: rig), in: rig)
                rig.expectStillReading("told \(told)")
                #expect(rig.composer.draft == draft, "told \(told): \(rig.shown)")
                rig.host.answerFieldReads()
                rig.quiet()
                rig.expectNothingDone("told \(told), the text is there")
                #expect(rig.composer.draftCommand == .translate && rig.composer.sentText.isEmpty, "told \(told): \(rig.shown)")
                #expect(rig.composer.selection?.text == Rig.selected, "told \(told): \(rig.shown)")
                rig.press(FakeHost.enter)
                rig.expectAskedOnce(aboutSelection: true, "told \(told), Return")
                #expect(rig.composer.activeCommand == .translate, "told \(told)")
            }
        }
    }

    @Test(arguments: Again.allCases, [false, true])
    func aRowThatAsksIsDoneOnceAndNothingIsTyped(_ again: Again, _ chinese: Bool) async throws {
        try await withInterfaceLanguage("en") {
            for told in [Rig.Told.notEmpty, .untold] {
                let rig = Rig(told: told, chinese: chinese), words = chinese ? "改短一点" : "make it shorter"
                rig.type(chinese ? "gaiduanyidian " : words)
                again.press(try Self.digit(of: "write:translate", in: rig), in: rig)
                rig.expectStillReading("told \(told)")
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: true, holding: [words], "told \(told)")
                #expect(rig.composer.activeCommand == .translate, "told \(told)")
                let sent = rig.requests.first.map(rig.texts) ?? ""
                #expect(!"¡™£¢".contains { sent.contains($0) }, "told \(told): \(sent)")
            }
        }
    }

    @Test(arguments: Again.allCases)
    func whereNothingIsSelectedNothingIsTypedEither(_ again: Again) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(told: .empty, selected: false)
            rig.type("tr")
            again.press(try Self.digit(of: "command:translate", in: rig), in: rig)
            rig.host.answerFieldReads()
            rig.quiet()
            rig.expectNothingDone("\(again)")
            #expect(rig.composer.draft == "@translate ", "\(rig.shown)")
        }
    }
}
