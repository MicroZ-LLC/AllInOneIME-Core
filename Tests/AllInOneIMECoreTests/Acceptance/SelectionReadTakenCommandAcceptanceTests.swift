import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadTakenCommandAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum Take: CaseIterable, Sendable {
        case tab, click, optionDigit

        func take(_ rig: Rig) throws {
            let row = try #require(rig.host.panel?.rows.firstIndex { $0.text == "translate" }, "\(rig.shown)")
            if self != .tab, row > 0 { AskRowsRig.waitForTheList(rig.host) }
            switch self {
            case .tab:
                for _ in 0..<row { rig.press(FakeHost.down) }
                rig.press(FakeHost.tab)
            case .click: rig.host.send(.pick(row))
            case .optionDigit: rig.press(AskRowsRig.optionDigit(row + 1))
            }
        }
    }

    @Test(arguments: Take.allCases, Rig.MagicKey.allCases)
    func typingGoesOnInTheCommandThatWasTaken(take: Take, magicKey: Rig.MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for (told, selected) in [(Rig.Told.notEmpty, true), (.untold, true), (.empty, false)] {
                let note = "told \(told)"
                let rig = Rig(magicKey, told: told, selected: selected)
                rig.type("tr")
                try take.take(rig)
                rig.expectStillReading("\(note), taken")
                rig.type("hello")
                rig.expectStillReading("\(note), typed on")
                #expect(rig.composer.draftCommand == .translate && rig.composer.sentText == "hello", "\(note): \(rig.shown)")
                rig.press(FakeHost.enter)
                rig.expectStillReading("\(note), Return")
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: selected, holding: ["hello"], note)
                #expect(rig.composer.activeCommand == .translate, "\(note)")
            }
        }
    }

    @Test(arguments: Take.allCases)
    func pinyinTypedOnBecomesItsText(take: Take) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(chinese: true)
            rig.type("tr")
            [FakeHost.down, FakeHost.up].forEach { rig.press($0) }
            try #require(rig.host.panel?.shown.rows.contains { $0.text == "translate" } == true, "the list is open: \(rig.shown)")
            try take.take(rig)
            rig.type("gaiduanyidian ")
            rig.expectStillReading("typed on")
            rig.press(FakeHost.enter)
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, holding: ["改短一点"], "\(take)")
            #expect(rig.composer.activeCommand == .translate)
        }
    }

    @Test(arguments: Take.allCases)
    func aNoteTakenAndTypedIsWrittenAtOnce(take: Take) async throws {
        try await withInterfaceLanguage("en") {
            let (rig, outside) = SelectionReadWithoutWaitingAcceptanceTests.reading()
            rig.type("note")
            let row = try #require(rig.host.panel?.rows.firstIndex { $0.text == "note" })
            if take != .tab, row > 0 { AskRowsRig.waitForTheList(rig.host) }
            switch take {
            case .tab: rig.press(FakeHost.tab)
            case .click: rig.host.send(.pick(row))
            case .optionDigit: rig.press(AskRowsRig.optionDigit(row + 1))
            }
            rig.type("buy milk")
            rig.press(FakeHost.enter)
            SelectionReadWithoutWaitingAcceptanceTests.expectDoneOnce(.note, "buy milk", rig, outside, "\(take)")
        }
    }

    @Test func aReturnOnACommandsRowIsTakenBackByTyping() async {
        await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.type("tr")
            rig.press(FakeHost.enter)
            rig.type("x")
            rig.expectStillReading("typed on")
            #expect(rig.composer.draft == "@trx" && rig.composer.draftCommand == nil, "\(rig.shown)")
        }
    }

    @Test func aReturnOnAValueIsNotTakenForACommand() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(told: .empty, selected: false)
            rig.type("12*3")
            try #require(rig.host.panel?.rows.first?.text == "= 36", "\(rig.shown)")
            rig.host.appTypesKeys = true
            #expect(rig.press(FakeHost.enter))
            #expect(rig.host.document == Rig.before + "36" + Rig.after, "\(rig.host.document)")
            #expect(rig.host.panel == nil && !rig.composer.selectionPending && rig.composer.draftCommand == nil, "\(rig.shown)")
            #expect(!rig.press(k("x")), "x is the app's")
            #expect(rig.composer.draftCommand == nil, "\(rig.shown)")
            rig.expectLeft(document: Rig.before + "36x" + Rig.after, "Return on a value")
        }
    }
}
