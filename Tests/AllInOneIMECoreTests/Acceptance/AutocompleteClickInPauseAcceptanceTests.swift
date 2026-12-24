import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteClickInPauseAcceptanceTests {
    static let draft = AutocompleteChatToday.draft
    static let betweenKeys: TimeInterval = 0.9

    enum LongPause: TimeInterval, CaseIterable, Sendable {
        case aHalfLonger = 1.8, longest = 2.4

        var suggestionsNotTaken: Int { self == .longest ? 10 : 5 }
    }

    static func slowTypist(_ pause: LongPause) -> AutocompleteChatRig {
        let rig = AutocompleteChatRig()
        rig.store.learn { learning in
            for _ in 0..<pause.suggestionsNotTaken { _ = learning.record(false, in: ESRig.chatApp, mayStop: false) }
        }
        return rig
    }

    static func write(_ rig: AutocompleteChatRig, beforeTheLastKey: (kind: UsedInputs.Kind, seconds: TimeInterval)? = nil) {
        for character in draft.dropLast() {
            rig.type(String(character))
            rig.es.clock.advance(betweenKeys - (beforeTheLastKey?.seconds ?? 0))
            if let beforeTheLastKey {
                rig.used.use(beforeTheLastKey.kind)
                rig.es.clock.advance(beforeTheLastKey.seconds)
            }
        }
        rig.type(String(draft.suffix(1)))
    }

    static func scheduledPause(_ rig: AutocompleteChatRig) -> TimeInterval? {
        let last = rig.host.timers.last { if case .autocomplete = $0 { true } else { false } }
        return last.flatMap { rig.host.timerDelays[$0] }
    }

    static func rest(_ rig: AutocompleteChatRig, _ pause: LongPause, using kind: UsedInputs.Kind? = nil, at seconds: TimeInterval = 0) {
        #expect(scheduledPause(rig).map { abs($0 - pause.rawValue) < 0.001 } == true, "\(String(describing: scheduledPause(rig)))")
        rig.es.clock.advance(seconds)
        if let kind { rig.used.use(kind) }
        rig.pauseEnds(after: pause.rawValue - seconds)
        rig.answered()
    }

    static func expectNoMessageLeft(_ rig: AutocompleteChatRig) {
        #expect(rig.reader.runs == 0, "nothing is read")
        #expect(rig.requests.count == 1 && rig.user.contains(draft), "the line goes alone")
        for message in AutocompleteChatRig.friday {
            #expect(!rig.requests.contains { $0.contains(message.text) }, "\(message.text)")
        }
        #expect(!rig.requests.contains { $0.contains("<conversation>") })
    }

    static func expectTheMessagesWent(_ rig: AutocompleteChatRig) {
        #expect(rig.reader.runs == 1 && rig.requests.count == 1)
        #expect(rig.user.hasPrefix("<conversation>\n"))
        for message in AutocompleteChatRig.friday { #expect(rig.user.contains(message.text), "\(message.text)") }
    }

    @Test(arguments: LongPause.allCases, [0.1, 0.2, 0.3, 0.7])
    func aClickEarlyInALongPauseKeepsTheMessagesHere(_ pause: LongPause, at seconds: TimeInterval) async {
        await withInterfaceLanguage("en") {
            let rig = Self.slowTypist(pause)
            Self.write(rig)
            Self.rest(rig, pause, using: .click, at: seconds)
            Self.expectNoMessageLeft(rig)
        }
    }

    @Test(arguments: LongPause.allCases, [0.1, 0.2, 0.3, 0.7])
    func aScrollEarlyInALongPauseKeepsTheMessagesHere(_ pause: LongPause, at seconds: TimeInterval) async {
        await withInterfaceLanguage("en") {
            let rig = Self.slowTypist(pause)
            Self.write(rig)
            Self.rest(rig, pause, using: .scroll, at: seconds)
            Self.expectNoMessageLeft(rig)
        }
    }

    @Test(arguments: LongPause.allCases, [UsedInputs.Kind.click, .scroll])
    func aClickOrAScrollBeforeTheLastKeyLetsTheMessagesGo(_ pause: LongPause, _ kind: UsedInputs.Kind) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig.readInTime({ Self.slowTypist(pause) }, { rig in
                Self.write(rig, beforeTheLastKey: (kind, 0.2))
                Self.rest(rig, pause)
            })
            Self.expectTheMessagesWent(rig)
        }
    }

    @Test(arguments: LongPause.allCases)
    func aLongPauseWithNoClickLetsTheMessagesGo(_ pause: LongPause) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig.readInTime({ Self.slowTypist(pause) }, { rig in
                Self.write(rig)
                Self.rest(rig, pause)
            })
            Self.expectTheMessagesWent(rig)
        }
    }

    @Test(arguments: LongPause.allCases, [UsedInputs.Kind.click, .scroll])
    func aClickOrAScrollInTheLastSecondOfALongPauseKeepsTheMessagesHere(_ pause: LongPause, _ kind: UsedInputs.Kind) async {
        await withInterfaceLanguage("en") {
            let rig = Self.slowTypist(pause)
            Self.write(rig)
            Self.rest(rig, pause, using: kind, at: pause.rawValue - 0.5)
            Self.expectNoMessageLeft(rig)
        }
    }
}
