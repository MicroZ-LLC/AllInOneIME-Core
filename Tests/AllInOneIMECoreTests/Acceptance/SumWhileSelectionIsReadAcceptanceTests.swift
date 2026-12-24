import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SumWhileSelectionIsReadAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum PutIn: CaseIterable, Sendable {
        case enter, keypadEnter, tab, optionSpace, optionTap

        func press(_ rig: Rig) {
            switch self {
            case .enter: #expect(rig.press(FakeHost.enter))
            case .keypadEnter: #expect(rig.press(Rig.keypadEnter))
            case .tab: #expect(rig.press(FakeHost.tab))
            case .optionSpace:
                rig.composer.actionKey = .optionSpace
                #expect(rig.press(AllInOneIMETestSupport.optionSpace))
            case .optionTap:
                rig.composer.actionKey = .optionTap
                rig.tapOption()
            }
        }
    }

    static let signature = "Best,\nWei"
    static let nothingSelected = [Rig.Told.untold, .empty]
    static let done = Rig.before + "21" + Rig.after

    static func reading(_ typed: String, _ magicKey: Rig.MagicKey = .at, told: Rig.Told = .empty, selected: Bool = false) -> Rig {
        let rig = Rig(magicKey, told: told, selected: selected) { services in
            let load = services.loadSettings
            services.loadSettings = {
                var config = load()
                config.customCommands = [CustomCommand(name: "sig", type: .snippet, summary: "Signature", text: signature)]
                return config
            }
        }
        rig.host.appTypesKeys = true
        rig.type(typed)
        rig.expectStillReading("\(magicKey), told \(told), \(typed) typed")
        return rig
    }

    static func isClosed(_ rig: Rig) -> Bool {
        !rig.composer.isComposing && rig.composer.draft.isEmpty && !rig.composer.selectionPending && rig.host.panel == nil
    }

    @Test(arguments: PutIn.allCases, Rig.MagicKey.allCases)
    func theResultIsTheFirstRowAndGoesInAtOnce(_ key: PutIn, _ magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            for told in Self.nothingSelected {
                let note = "\(magicKey), \(told)"
                let rig = Self.reading("3*7", magicKey, told: told)
                #expect(rig.composer.oneAtRows.first == .value("21") && rig.composer.oneAtHighlighted == 0, "\(note): \(rig.shown)")
                key.press(rig)
                #expect(rig.host.document == Self.done && Self.isClosed(rig), "\(note): \(rig.shown)")
                #expect(!rig.press(FakeHost.enter), "\(note): the next Return is the app's: \(rig.shown)")
                rig.host.answerFieldReads()
                rig.quiet()
                #expect(rig.host.document == Self.done && Self.isClosed(rig), "\(note), the late answer: \(rig.shown)")
                #expect(rig.requests.isEmpty && !rig.composer.isLevelTwo, "\(note)")
            }
        }
    }

    @Test(arguments: PutIn.allCases, [Rig.Told.untold, .empty, .notEmpty])
    func whereATextIsSelectedTheLateAnswerChangesNothingEither(_ key: PutIn, _ told: Rig.Told) async {
        await withInterfaceLanguage("en") {
            let rig = Self.reading("3*7", told: told, selected: true)
            key.press(rig)
            let document = rig.host.document
            #expect(MessageDaysAcceptanceTests.times("21", in: document) == 1 && Self.isClosed(rig), "\(rig.shown)")
            #expect(!rig.press(FakeHost.enter), "\(rig.shown)")
            rig.host.answerFieldReads()
            rig.quiet()
            #expect(rig.host.document == document && Self.isClosed(rig) && rig.requests.isEmpty, "\(rig.shown)")
        }
    }

    @Test(arguments: [false, true])
    func anotherSumTypedKeyByKeyGoesInAtOnceToo(_ chinese: Bool) async {
        await withInterfaceLanguage("en") {
            for (sum, value) in [("3*7", "21"), ("(1+2)^3", "27"), ("200*15%", "30")] {
                let rig = Rig(.at, told: .empty, selected: false, chinese: chinese)
                rig.type(sum)
                rig.expectStillReading(sum)
                #expect(rig.press(FakeHost.enter))
                #expect(rig.host.document == Rig.before + value + Rig.after && Self.isClosed(rig), "\(sum): \(rig.shown)")
            }
        }
    }

    @Test(arguments: PutIn.allCases, Rig.MagicKey.allCases)
    func onAnotherRowTheKeyWaitsForTheRead(_ key: PutIn, _ magicKey: Rig.MagicKey) async {
        guard key != .optionSpace || magicKey != .combination else { return }
        await withInterfaceLanguage("en") {
            let after = Self.reading("3*7", magicKey)
            after.host.answerFieldReads()
            after.press(FakeHost.down)
            key.press(after)
            after.quietOnceAnswered(0.4)
            let rig = Self.reading("3*7", magicKey)
            rig.press(FakeHost.down)
            #expect(rig.composer.oneAtHighlighted == 1 && rig.composer.oneAtRows.count > 1, "the premise: \(rig.shown)")
            key.press(rig)
            rig.expectStillReading("\(magicKey)")
            rig.host.answerFieldReads()
            rig.quietOnceAnswered(0.4)
            #expect(rig.state == after.state && rig.host.document == rig.document, "\(rig.state) / \(after.state)")
        }
    }

    @Test func backOnTheResultTheKeyPutsItIn() async {
        await withInterfaceLanguage("en") {
            let rig = Self.reading("3*7")
            for key in [FakeHost.down, FakeHost.up, FakeHost.enter] { rig.press(key) }
            #expect(rig.host.document == Self.done && Self.isClosed(rig), "\(rig.shown)")
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, [FakeHost.enter, Rig.keypadEnter])
    func returnOnASnippetAndOnACommandWaits(_ magicKey: Rig.MagicKey, _ key: KeyEvent) async {
        await withInterfaceLanguage("en") {
            let snippet = Self.reading("sig", magicKey)
            snippet.press(key)
            snippet.expectStillReading("sig, \(magicKey)")
            snippet.host.answerFieldReads()
            #expect(snippet.host.document == Rig.before + Self.signature + Rig.after && Self.isClosed(snippet), "\(snippet.shown)")

            let command = Self.reading("improve", magicKey, told: .notEmpty, selected: true)
            command.press(key)
            command.expectStillReading("improve, \(magicKey)")
            command.host.answerFieldReads()
            #expect(command.composer.draftCommand == .improve && command.composer.selection?.text == Rig.selected, "\(command.shown)")
            #expect(command.host.document == command.document, "\(command.shown)")
        }
    }
}
