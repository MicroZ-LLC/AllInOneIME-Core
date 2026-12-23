import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadGearAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum Row: CaseIterable, Sendable {
        case click, enter, tab, optionSpace, optionTap

        func take(_ rig: Rig) {
            switch self {
            case .click: rig.host.send(.pick(0))
            case .enter: rig.press(FakeHost.enter)
            case .tab: rig.press(FakeHost.tab)
            case .optionSpace:
                rig.composer.actionKey = .optionSpace
                rig.press(AllInOneIMETestSupport.optionSpace)
            case .optionTap:
                rig.composer.actionKey = .optionTap
                rig.tapOption()
            }
        }
    }

    static let sentence = "make it shorter"

    func reading(_ magicKey: Rig.MagicKey, selected: Bool) -> Rig {
        let rig = Rig(magicKey, told: .empty, selected: selected)
        rig.type(Self.sentence)
        return rig
    }

    func expectOnlySettings(_ rig: Rig, document: String, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        rig.quiet()
        #expect(rig.host.settingsOpened == [nil], "\(note): \(rig.host.settingsOpened)", sourceLocation: sourceLocation)
        #expect(rig.requests.isEmpty && !rig.composer.isLevelTwo && !rig.composer.isComposing, "\(note): the row ran", sourceLocation: sourceLocation)
        #expect(rig.host.document == document, "\(note): \(rig.host.document)", sourceLocation: sourceLocation)
    }

    @Test(arguments: Row.allCases, Rig.MagicKey.allCases)
    func aRowTakenAfterTheGearRunsAndTheSettingsStayShut(row: Row, magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            for selected in [true, false] where !(row == .tab && !selected) && !(row == .optionSpace && magicKey == .combination) {
                let note = "\(row), selected \(selected)"
                let rig = reading(magicKey, selected: selected)
                rig.host.send(.openSettings)
                rig.expectStillReading("\(note), gear")
                row.take(rig)
                rig.expectStillReading("\(note), row")
                rig.host.answerFieldReads()
                if row == .tab {
                    rig.quiet()
                    #expect(rig.host.settingsOpened.isEmpty && rig.composer.isComposing, "\(note): \(rig.shown)")
                } else {
                    rig.expectAskedOnce(aboutSelection: selected, holding: [Self.sentence], note)
                }
            }
        }
    }

    @Test(arguments: Row.allCases, [true, false])
    func theGearAfterARowOpensTheSettingsAndTheRowDoesNotRun(row: Row, selected: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = reading(.at, selected: selected)
            row.take(rig)
            rig.host.send(.openSettings)
            rig.host.answerFieldReads()
            expectOnlySettings(rig, document: selected ? rig.document : rig.holding(Self.sentence), "\(row)")
        }
    }

    @Test(arguments: [true, false])
    func gearRowGearOpensTheSettingsOnce(selected: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = reading(.at, selected: selected)
            rig.host.send(.openSettings)
            rig.press(FakeHost.enter)
            rig.host.send(.openSettings)
            rig.host.send(.openSettings)
            rig.host.answerFieldReads()
            expectOnlySettings(rig, document: selected ? rig.document : rig.holding(Self.sentence), "gear, row, gear")
        }
    }

    @Test(arguments: [true, false])
    func escapeAfterTheGearCloses(selected: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = reading(.at, selected: selected)
            rig.host.send(.openSettings)
            rig.press(FakeHost.escape)
            rig.host.answerFieldReads()
            rig.expectLeft(document: selected ? rig.document : rig.holding(Self.sentence), "Escape after the gear")
            #expect(rig.host.panel == nil)
        }
    }

    @Test func aSpaceTypedAfterTheGearTakesItBack() async {
        await withInterfaceLanguage("en") {
            let rig = reading(.at, selected: true)
            rig.host.send(.openSettings)
            rig.type(" please")
            rig.expectStillReading("typed on")
            rig.host.answerFieldReads()
            rig.quiet()
            rig.expectNothingDone("the gear was taken back")
            #expect(rig.composer.draft == "@make it shorter please", "\(rig.shown)")
        }
    }
}
