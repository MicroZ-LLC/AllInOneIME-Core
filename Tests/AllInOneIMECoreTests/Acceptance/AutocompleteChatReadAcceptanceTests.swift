import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteChatReadAcceptanceTests {
    static let draft = AutocompleteChatToday.draft

    @Test func p2_theLastMessagesGoAlongAfterThePause() async throws {
        try await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig.readInTime { rig in
                rig.type(Self.draft)
                rig.pauseEndsAndAnswerComes()
            }
            #expect(rig.requests.count == 1 && rig.reader.runs == 1)
            #expect(rig.user == """
                <conversation>
                Alex Chen 10:02 AM Are we still on for Friday?
                Alex Chen 10:03 AM The room is booked at three
                Mia Park 10:05 AM I can bring the slides
                </conversation>
                <before>Sounds good, see you</before>
                """)
            #expect(rig.host.ghost == " tomorrow at noon.")
            #expect(!rig.reader.ranOnMain)
        }
    }

    @Test(arguments: [true, false])
    func p3_withNothingToReadTodaysRequestGoes(hasReader: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(messages: [])
            if !hasReader { rig.reader.apps.withLock { $0 = [] } }
            rig.type(Self.draft)
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == (hasReader ? 1 : 0))
            #expect(rig.requests == [AutocompleteChatRecorded.chat])
            #expect(rig.host.ghost == " tomorrow at noon.")
        }
    }

    @Test func p4_itReadsOnceForEachPauseAndNeverAtAKey() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.type(Self.draft)
            #expect(rig.nothingGoes() && rig.reader.runs == 0, "20 letters with no pause")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 1 && rig.requests.count == 1)

            rig.reader.gives(AutocompleteChatRig.friday + AutocompleteChatRig.budget)
            rig.type(" soon")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 2 && rig.requests.count == 2)
            #expect(rig.user.contains("The budget needs one more look"), "a message that came in between")

            rig.backspace(6)
            rig.pauseEnds()
            #expect(rig.nothingGoes(beyond: 2) && rig.reader.runs == 2, "⌫ alone asks for nothing")

            rig.type("u")
            #expect(rig.host.ghost == nil, "nothing at the key")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 3 && rig.requests.count == 3)
        }
    }

    @Test func p4_nothingIsReadAtFocusOrOnATimer() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.host.document = Self.draft
            rig.host.focus()
            rig.es.clock.advance(30)
            rig.host.fireTimers()
            #expect(rig.nothingGoes() && rig.reader.runs == 0)
        }
    }

    @Test func p4_anInlineAnswerNeedsNoRead() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.type("The total is 12*3=")
            rig.pauseEnds()
            #expect(rig.nothingGoes() && rig.reader.runs == 0 && rig.host.ghost == "→ 36")
        }
    }

    @Test func p5_aKeyDuringTheReadIsNotHeldUpAndNothingGoes() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.reader.holds(AutocompleteChatRig.friday)
            rig.type(Self.draft)
            rig.pauseEnds()
            #expect(rig.readerRuns())
            rig.type("x")
            #expect(rig.host.document == Self.draft + "x" && rig.reader.isRunning, "the key is in before the reader returns")
            #expect(rig.reader.isStopped, "the reader is told to stop")
            rig.readerEnds()
            #expect(rig.nothingGoes() && rig.host.ghost == nil)
        }
    }

    enum Leaving: String, CaseIterable, Sendable { case anotherField, blur, passwordField, escape, arrow }

    @Test(arguments: Leaving.allCases)
    func p7_leavingTheFieldDuringTheReadSendsNothing(_ leaving: Leaving) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.reader.holds(AutocompleteChatRig.friday)
            rig.type(Self.draft)
            rig.pauseEnds()
            #expect(rig.readerRuns())
            switch leaving {
            case .anotherField: rig.host.focus()
            case .blur: rig.host.send(.blur)
            case .passwordField: rig.host.send(.passwordField(true, focus: rig.host.session.fieldSession))
            case .escape: rig.host.press(FakeHost.escape)
            case .arrow: rig.host.press(AutocompleteAtOnceTests.left)
            }
            #expect(rig.reader.isStopped, "the reader is told to stop")
            rig.readerEnds()
            #expect(rig.nothingGoes() && rig.host.ghost == nil)
        }
    }

    @Test func p6_aSlowReaderIsNotWaitedForAndWhatItGivesLaterIsThrownAway() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.reader.holds(AutocompleteChatRig.friday)
            rig.type(Self.draft)
            rig.pauseEnds()
            rig.answered()
            #expect(rig.reader.isRunning, "the request went before the reader returned")
            #expect(rig.requests == [AutocompleteChatRecorded.chat])
            #expect(rig.reader.isStopped, "and the reader is told that nobody waits")
            #expect(rig.host.ghost == " tomorrow at noon.")
            rig.readerEnds()
            #expect(rig.nothingGoes(beyond: 1) && rig.host.ghost == " tomorrow at noon.")
        }
    }

    enum When: String, CaseIterable, Sendable { case afterTheRequest, duringTheRead }

    @Test(arguments: UsedInputs.Kind.allCases, When.allCases)
    func p19_nothingShowsAfterAClickAScrollOrAShortcut(_ kind: UsedInputs.Kind, _ when: When) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            if when == .duringTheRead { rig.reader.holds(AutocompleteChatRig.friday) }
            rig.type(Self.draft)
            rig.pauseEnds()
            if when == .duringTheRead {
                #expect(rig.readerRuns())
            } else {
                #expect(rig.answerIsIn())
            }
            rig.es.clock.advance(0.1)
            rig.used.use(kind)
            rig.es.clock.advance(0.1)
            if when == .duringTheRead { rig.readerEnds() }
            rig.answered()
            #expect(rig.host.ghost == nil)
        }
    }

    @Test(arguments: UsedInputs.Kind.allCases)
    func p19_nothingShowsInAnAppThatIsNoChatAppEither(_ kind: UsedInputs.Kind) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(app: ESRig.editor)
            rig.type(Self.draft)
            rig.pauseEnds()
            #expect(rig.answerIsIn())
            rig.es.clock.advance(0.1)
            rig.used.use(kind)
            rig.es.clock.advance(0.1)
            rig.answered()
            #expect(rig.host.ghost == nil && rig.requests.count == 1)
        }
    }

    @Test func p19_whatWasUsedBeforeThePauseEndedDoesNotCount() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.used.use(.systemShortcut)
            rig.es.clock.advance(0.1)
            rig.type(Self.draft)
            rig.pauseEnds()
            #expect(rig.answerIsIn())
            rig.es.clock.advance(0.2)
            rig.answered()
            #expect(rig.host.ghost == " tomorrow at noon.")
        }
    }

    @Test(arguments: [(2.7, true), (2.9, false)])
    func p20_theLateLimitCountsFromBeforeTheRead(waitsAfterTheRead: TimeInterval, shows: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.reader.holds(AutocompleteChatRig.friday)
            rig.type(Self.draft)
            rig.pauseEnds()
            #expect(rig.readerRuns())
            rig.es.clock.advance(0.2)
            rig.reader.release()
            #expect(rig.answerIsIn())
            rig.es.clock.advance(waitsAfterTheRead)
            rig.answered()
            #expect(rig.host.ghost == (shows ? " tomorrow at noon." : nil))
        }
    }

    @Test(arguments: ["", "S"])
    func p21_aShortDraftReadsAndAsksNothing(draft: String) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.type("S")
            if draft.isEmpty { rig.backspace(1) }
            rig.pauseEnds()
            #expect(rig.nothingGoes() && rig.reader.runs == 0 && rig.host.document == draft)
        }
    }
}
