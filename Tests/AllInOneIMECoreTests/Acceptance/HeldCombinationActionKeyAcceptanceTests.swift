import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct HeldCombinationActionKeyAcceptanceTests {
    typealias Rig = SelectionReadRig
    typealias Outside = SelectionReadWithoutWaitingAcceptanceTests

    static let press = MagicChordAcceptanceTests.chordKey
    static let held = KeyEvent(keyCode: 0x31, characters: "\u{00A0}", charactersIgnoringModifiers: " ", modifiers: .option, isRepeat: true)
    static let aiDrafts = ["improve ", "translate to Japanese ", "make it shorter"]

    static func rig(actionKey: ActionKey = .optionSpace, told: Rig.Told = .notEmpty, selected: Bool = true, read: Bool = true) -> Rig {
        let rig = Rig(.combination, told: told, selected: selected)
        rig.composer.actionKey = actionKey
        rig.host.appTypesKeys = true
        if read { rig.host.answerFieldReads() }
        return rig
    }

    static func hold(_ rig: Rig, times: Int = 6, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for time in 1...times {
            #expect(rig.press(held), "\(note): repeat \(time) reaches the app: \(rig.shown)", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: aiDrafts)
    func theFirstPressAsksOnceAndTheRepeatsDoNothing(_ typed: String) async {
        await withInterfaceLanguage("en") {
            let rig = Self.rig()
            rig.type(typed)
            #expect(rig.press(Self.press), "\(rig.shown)")
            Self.hold(rig, "right after")
            rig.expectAskedOnce(aboutSelection: true, typed)
            #expect(rig.host.settle(timeout: 20) { rig.composer.phase == .choosing }, "the premise: the answer is in: \(rig.composer.phase)")
            Self.hold(rig, "with the answer shown")
            rig.quiet()
            rig.expectAskedOnce(aboutSelection: true, "\(typed), held on")
            #expect(rig.composer.phase == .choosing && rig.host.copied.isEmpty, "\(rig.composer.phase)")
        }
    }

    @Test(arguments: Outside.Doer.allCases)
    func aCommandThatClosesThePanelIsDoneOnceWhileTheKeyIsHeld(_ doer: Outside.Doer) async {
        await withInterfaceLanguage("en") {
            let (rig, outside) = Outside.reading(.combination)
            rig.composer.actionKey = .optionSpace
            rig.host.appTypesKeys = true
            rig.host.answerFieldReads()
            rig.type(doer.rawValue + " buy milk")
            #expect(rig.press(Self.press), "\(rig.shown)")
            Self.hold(rig, "\(doer)")
            Outside.expectDoneOnce(doer, "buy milk", rig, outside, "held")
            Self.hold(rig, "\(doer), once done")
            Outside.expectDoneOnce(doer, "buy milk", rig, outside, "held on")
        }
    }

    @Test func aResultGoesIntoTheFieldOnceAndTheRepeatsOpenNothing() async {
        await withInterfaceLanguage("en") {
            let rig = Self.rig(told: .empty, selected: false)
            rig.type("3*7")
            #expect(rig.press(Self.press), "\(rig.shown)")
            Self.hold(rig, "21 is in")
            #expect(rig.host.document == Rig.before + "21" + Rig.after, "\(rig.host.document)")
            #expect(!rig.composer.isComposing && rig.composer.draft.isEmpty && rig.host.panel == nil, "\(rig.shown)")
            #expect(rig.press(Self.press) && rig.composer.oneAt != nil && rig.host.panel != nil, "a new press opens it again: \(rig.shown)")
        }
    }

    @Test func theKeyThatOpenedThePanelAndIsHeldPicksNoRow() async {
        await withInterfaceLanguage("en") {
            for selected in [true, false] {
                let rig = Self.rig(told: selected ? .notEmpty : .empty, selected: selected)
                let shown = rig.host.panel
                Self.hold(rig, "selected \(selected)")
                rig.quiet()
                rig.expectNothingDone("selected \(selected)")
                #expect(rig.composer.draft == "@" && rig.composer.draftCommand == nil && rig.host.panel == shown, "\(rig.shown)")
            }
        }
    }

    @Test(arguments: aiDrafts)
    func whileTheSelectionIsReadOneHeldKeyStartsOnce(_ typed: String) async {
        await withInterfaceLanguage("en") {
            for told in Rig.Told.allCases {
                let rig = Self.rig(told: told, read: false)
                rig.type(typed)
                #expect(rig.press(Self.press), "\(told): \(rig.shown)")
                Self.hold(rig, "\(told), waiting")
                rig.expectStillReading("\(told), held")
                rig.host.answerFieldReads()
                Self.hold(rig, "\(told), read")
                rig.expectAskedOnce(aboutSelection: true, "\(told), \(typed)")
                Self.hold(rig, "\(told), answered")
                rig.expectAskedOnce(aboutSelection: true, "\(told), \(typed), held on")
            }
        }
    }

    @Test(arguments: aiDrafts + [""])
    func whileTheSelectionIsReadRepeatsAloneStartNothing(_ typed: String) async {
        await withInterfaceLanguage("en") {
            for told in Rig.Told.allCases {
                let rig = Self.rig(told: told, read: false)
                rig.type(typed)
                let draft = rig.composer.draft
                Self.hold(rig, "\(told)")
                rig.expectStillReading("\(told), repeats alone")
                #expect(rig.composer.parkedForSelection == nil && rig.composer.draft == draft, "\(told): \(rig.shown)")
                rig.host.answerFieldReads()
                rig.quiet()
                rig.expectNothingDone("\(told), once read")
                #expect(rig.composer.draft == draft && rig.composer.selection?.text == Rig.selected, "\(told): \(rig.shown)")
            }
        }
    }
}

extension HeldCombinationActionKeyAcceptanceTests {
    @Test(arguments: aiDrafts, [true, false])
    func withReturnAsTheActionKeyReturnStartsAndTheCombinationDoesNothing(_ typed: String, _ read: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = Self.rig(actionKey: .enter, read: read)
            rig.type(typed)
            let draft = rig.composer.draft
            #expect(rig.press(Self.press), "\(rig.shown)")
            Self.hold(rig, "the panel is open")
            rig.quiet()
            rig.expectNothingDone("the combination")
            #expect(rig.composer.draft == draft && rig.composer.selectionPending == !read, "\(rig.shown)")
            #expect(rig.press(FakeHost.enter), "\(rig.shown)")
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, typed)
        }
    }

    @Test(arguments: [ActionKey.enter, .optionTap, .optionSpace, .space])
    func aHeldFirstPressOpensThePanelOnce(_ actionKey: ActionKey) async {
        await withInterfaceLanguage("en") {
            let host = MagicChordAcceptanceTests.host { $0.actionKey = actionKey }
            #expect(host.press(Self.held) && host.composer.draft.isEmpty && host.panel == nil, "a repeat opens nothing")
            #expect(host.press(Self.press) && host.composer.draft == "~" && host.panel?.rows.isEmpty == false)
            let shown = host.panel
            for time in 1...6 { #expect(host.press(Self.held), "repeat \(time)") }
            #expect(host.composer.draft == "~" && host.panel == shown && host.document.isEmpty && host.composer.draftCommand == nil,
                    "\(host.composer.draft), \(host.document)")
        }
    }
}

extension HeldCombinationActionKeyAcceptanceTests {
    static let firstSteps = ["impr", "tran", "reminder buy milk tomorrow at 9:00", "question why", "reply ", "stats ", "open notes", "hello"]

    static func outcome(_ typed: String, repeats: Int) -> (state: [String], reminders: Int) {
        let added = Locked<Int>(initialState: 0)
        let rig = Rig(.combination, told: .empty, selected: false) { $0.addReminder = { _ in added.withLock { $0 += 1 } } }
        rig.composer.actionKey = .optionSpace
        rig.host.appTypesKeys = true
        rig.host.answerFieldReads()
        rig.type(typed)
        #expect(rig.press(press), "\(typed): \(rig.shown)")
        func isAtRest() -> Bool { if case .translating = rig.composer.phase { false } else { true } }
        rig.host.settle(timeout: 20) { isAtRest() }
        rig.quiet()
        if repeats > 0 { hold(rig, times: repeats, typed) }
        rig.host.settle(timeout: 20) { isAtRest() }
        rig.quiet()
        return (rig.state + ["\(rig.composer.phase)"], added.withLock { $0 })
    }

    @Test(arguments: firstSteps)
    func whatTheFirstPressShowsIsNotTakenByTheRepeats(_ typed: String) async {
        await withInterfaceLanguage("en") {
            let once = Self.outcome(typed, repeats: 0), held = Self.outcome(typed, repeats: 6)
            #expect(held.state == once.state && held.reminders == once.reminders, "\(typed): \(once) and held \(held)")
        }
    }
}
