import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct WindowsAutocompleteLineAcceptanceTests {
    typealias Rig = WindowsAutocompleteLineRig

    func withASum(_ cloud: Rig.Cloud = .signedOut) -> Rig {
        let rig = Rig(cloud)
        rig.focus()
        rig.type("3+5=")
        #expect(rig.ghost == "8" && rig.line.shown == "8" && rig.before == "3+5=", "\(rig.actions)")
        return rig
    }

    @Test func aSumIsAnsweredOnItsLastKeyWithNoRequest() {
        let rig = Rig()
        rig.focus()
        rig.type("3+5")
        #expect(rig.ghost == nil && rig.line.shown == nil)
        rig.type("=")
        #expect(rig.ghost == "8" && rig.line.shown == "8" && rig.http.allRequests.isEmpty)
    }

    @Test(arguments: ["", "\nthe next line"])
    func theFieldsOwnTextCountsAndTheNextLineDoesNot(after: String) {
        let rig = Rig()
        (rig.before, rig.after) = ("The bill was 1", after)
        rig.focus()
        rig.type("2+5=")
        #expect(rig.ghost == "17", "\(rig.actions)")
    }

    @Test func textAfterTheCaretMeansNoAnswer() {
        let rig = Rig()
        rig.after = " kg of rice"
        rig.focus()
        rig.type("3+5=")
        #expect(rig.ghost == nil && !rig.pressTab() && rig.before == "3+5=", "\(rig.actions)")
    }

    @Test func whenItIsUnknownWhatFollowsOtherTextInTheFieldMeansNoAnswer() {
        let rig = Rig()
        (rig.before, rig.after) = ("100+", nil)
        rig.focus()
        rig.type("2*3=")
        rig.pauseEnds()
        #expect(rig.ghost == nil && !rig.pressTab(), "\(rig.actions)")
    }

    @Test func tabPutsItInAndControlZIsTheApps() {
        let rig = withASum()
        #expect(rig.pressTab() && rig.before == "3+5=8" && rig.ghost == nil && rig.line.shown == nil)
        #expect(rig.actions.filter { $0 == .put("8") }.count == 1, "\(rig.actions)")
        rig.pass(0.5)
        #expect(!rig.press(Rig.undo) && rig.actions.last != .put("8"))
        #expect(!rig.pressTab(), "nothing is left to take")
    }

    @Test func aTabRightAsItAppearsIsTheApps() {
        let rig = withASum()
        #expect(!rig.press(Rig.tab) && rig.ghost == nil && rig.before == "3+5=")
    }

    @Test func escapeRemovesItAndTheNextTabIsTheApps() {
        let rig = withASum()
        #expect(rig.press(Rig.escape) && rig.ghost == nil && rig.line.shown == nil && rig.before == "3+5=")
        #expect(!rig.pressTab() && rig.before == "3+5=", "\(rig.actions)")
        rig.pass(0.5)
        #expect(!rig.press(Rig.escape), "the next Escape too")
    }

    @Test(arguments: ["8", "  ", " x", "7", "x"])
    func typingOnRemovesIt(typed: String) {
        let rig = withASum()
        rig.type(typed)
        #expect(rig.ghost == nil && rig.line.shown == nil && rig.before == "3+5=" + typed)
        #expect(!rig.pressTab() && rig.before == "3+5=" + typed, "\(rig.actions)")
    }

    @Test func oneSpaceKeepsItAndASecondRemovesIt() {
        let rig = withASum()
        rig.type(" ")
        #expect(rig.ghost == "8" && rig.line.shown == "8" && rig.before == "3+5= ", "\(rig.actions)")
        #expect(rig.pressTab() && rig.before == "3+5= 8" && rig.ghost == nil && rig.line.shown == nil)
        #expect(rig.actions.filter { $0 == .put("8") }.count == 1, "\(rig.actions)")
        let twice = withASum()
        twice.type(" ")
        #expect(twice.ghost == "8")
        twice.type(" ")
        #expect(twice.ghost == nil && twice.line.shown == nil)
        #expect(!twice.pressTab() && twice.before == "3+5=  " && !twice.actions.contains(.put("8")), "\(twice.actions)")
    }

    enum Elsewhere: CaseIterable { case earlierInTheLine, otherText, selected }

    @Test(arguments: Elsewhere.allCases)
    func theCaretElsewhereRemovesItAndTabIsTheApps(place: Elsewhere) {
        let rig = withASum()
        #expect(rig.line.standing(in: rig.field) == .here)
        switch place {
        case .earlierInTheLine: (rig.before, rig.after) = ("3+", "5=")
        case .otherText: rig.before = "Dear all"
        case .selected: rig.selects = true
        }
        #expect(rig.line.standing(in: rig.field) == .elsewhere)
        #expect(!rig.pressTab() && rig.ghost == nil && !rig.actions.contains(.put("8")), "\(rig.actions)")
    }

    @Test func anArrowKeyRemovesIt() {
        let rig = withASum()
        rig.pass(0.5)
        #expect(!rig.press(Rig.left) && rig.ghost == nil && !rig.pressTab())
    }

    @Test func aFieldWithoutTheLastCharacterHasNotTakenItYet() {
        let rig = withASum()
        let earlier = AutocompleteLine.Field(before: "3+5", after: "", selection: 3..<3)
        #expect(rig.line.standing(in: earlier) == .notYet && rig.line.standing(in: rig.field) == .here)
        #expect(rig.ghost == "8", "asking changes nothing")
    }

    @Test func leavingTheFieldOrFocusingAnotherRemovesIt() {
        for leaves in [true, false] {
            let rig = withASum()
            if leaves { rig.leave() } else { rig.focus() }
            #expect(rig.ghost == nil && rig.line.shown == nil && !rig.pressTab(), "leaves: \(leaves)")
        }
    }

    @Test func turningItOffRemovesItAndOnBringsItBackForTheNext() {
        let rig = withASum()
        rig.changeSettings { $0.autocomplete = false }
        #expect(rig.ghost == nil && !rig.pressTab())
        rig.type("; 1+1=")
        #expect(rig.ghost == nil)
        rig.changeSettings { $0.autocomplete = true }
        rig.type("; 2+2=")
        #expect(rig.ghost == "4", "\(rig.actions)")
    }

    enum Nowhere: CaseIterable { case keepsNothing, password, terminal, switchedOff, passwordManager }

    @Test(arguments: Nowhere.allCases)
    func nothingIsOfferedReadOrSent(place: Nowhere) async {
        await WindowsPC.whileOnIt {
            let rig = Rig(.signedIn, on: place != .switchedOff)
            rig.focus(place == .passwordManager ? "win:keepassxc.exe" : Rig.notepad, terminal: place == .terminal,
                      secure: place == .password, keepsNothing: place == .keepsNothing)
            _ = await rig.settle(0.2) { false }
            for text in ["3+5=", " Sounds good, see you", " I'll send you the quote tomorrow at 3pm."] {
                rig.type(text)
                rig.pauseEnds()
                rig.pauseEnds()
                #expect(rig.ghost == nil && !rig.pressTab(), "\(place), \(text)")
            }
            #expect(rig.reads == 0, "\(place): \(rig.actions)")
            #expect(await rig.nothingGoes(), "\(place)")
        }
    }

    @Test(arguments: ["I'll send you the quote tomorrow at 3pm", "I'll send you the quote tomorrow at 3pm!", "我明天下午三点把报价发给你。"])
    func aPromiseIsNotOfferedAsAReminder(promise: String) async {
        await WindowsPC.whileOnIt {
            let rig = Rig()
            await rig.focusAndLookUpTheSignIn()
            rig.config.withLock { $0.setOrder([Language.chinese, Language.english]) }
            rig.type(promise)
            for _ in 0..<3 { rig.pauseEnds() }
            #expect(rig.ghost == nil && rig.line.shown == nil && !rig.pressTab() && rig.before == promise, "\(rig.actions)")
        }
    }

    @Test func signedOutPlainWordsOfferNothingAndNothingIsSentButSumsAreAnswered() async {
        await WindowsPC.whileOnIt {
            let rig = Rig(.signedOut)
            await rig.focusAndLookUpTheSignIn()
            rig.type("Sounds good, see you")
            rig.pauseEnds()
            #expect(await rig.nothingGoes())
            #expect(rig.ghost == nil && !rig.pressTab(), "\(rig.actions)")
            rig.type(" 3+5=")
            #expect(rig.ghost == "8" && rig.http.allRequests.isEmpty)
        }
    }

    @Test func signedInTheCloudIsAskedAfterThePauseAndTabPutsItsAnswerIn() async {
        await WindowsPC.whileOnIt {
            let rig = Rig(.signedIn)
            await rig.focusAndLookUpTheSignIn()
            rig.type("Sounds good, see you")
            #expect(await rig.nothingGoes(), "not before the pause")
            rig.pauseEnds()
            let shown = await rig.settle { rig.ghost != nil }
            #expect(shown, "\(rig.actions)")
            #expect(rig.ghost == " tomorrow at noon." && rig.http.allRequests.count == 1)
            #expect(rig.http.allRequests.allSatisfy { $0.url?.host == HostedService.host })
            #expect(rig.pressTab() && rig.before == "Sounds good, see you tomorrow at noon.", "\(rig.before)")
        }
    }

    @Test func signedInWithoutTheAgreementOnThisPCNothingIsSent() async {
        await WindowsPC.whileOnIt {
            let rig = Rig(.signedInWithoutAgreement)
            rig.focus()
            rig.type("Sounds good, see you")
            rig.pauseEnds()
            #expect(await rig.nothingGoes())
            #expect(rig.ghost == nil)
        }
    }

    @Test func aFieldThatTurnsOutToHaveASelectionIsNotSent() async {
        await WindowsPC.whileOnIt {
            let rig = Rig(.signedIn)
            await rig.focusAndLookUpTheSignIn()
            rig.type("Sounds good, see you")
            rig.selects = true
            rig.pauseEnds()
            #expect(await rig.nothingGoes())
            #expect(rig.ghost == nil)
        }
    }
}
