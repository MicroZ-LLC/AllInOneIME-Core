import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteChatTurnedOffAcceptanceTests {
    typealias Rig = AutocompleteChatRig

    enum Place: String, CaseIterable, Sendable { case everywhere, thisApp }

    static func turn(_ on: Bool, _ place: Place, in config: inout Config) {
        switch place {
        case .everywhere: config.autocomplete = on
        case .thisApp: config.appProfiles = on ? [:] : [ESRig.chatApp: AppProfile(autocomplete: false)]
        }
    }

    @Test(arguments: Place.allCases, [true, false])
    func turnedOffDuringTheReadNothingGoesAtAll(_ place: Place, sessionIsTold: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try #require(Rig.changedDuringTheRead(sessionIsTold: sessionIsTold) { Self.turn(false, place, in: &$0) })
            #expect(rig.nothingGoes() && rig.host.ghost == nil, "went: \(rig.requests)")

            rig.es.edit { Self.turn(true, place, in: &$0) }
            rig.reader.gives(Rig.friday)
            rig.type(" soon")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.requests.count == 1, "only what was asked once it was on again: \(rig.requests)")
            #expect(rig.user.hasSuffix("<before>\(AutocompleteChatToday.draft) soon</before>"), "\(rig.user)")
        }
    }

    @Test(arguments: [true, false])
    func turnedOffForAnotherAppDuringTheReadTheMessagesAndTheLineGo(sessionIsTold: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = Rig.readInTime { rig in
                rig.reader.holds(Rig.friday)
                rig.type(AutocompleteChatToday.draft)
                rig.pauseEnds()
                _ = rig.readerRuns()
                rig.es.config.withLock { $0.appProfiles = ["com.apple.mail": AppProfile(autocomplete: false)] }
                if sessionIsTold { rig.host.send(.configChanged) }
                rig.readerEnds()
                rig.answered()
            }
            #expect(rig.requests.count == 1 && rig.user.contains("The room is booked at three"), "\(rig.requests)")
            #expect(rig.user.hasSuffix("<before>\(AutocompleteChatToday.draft)</before>") && rig.host.ghost == " tomorrow at noon.")
        }
    }

    @Test(arguments: [true, false])
    func theWindowSwitchTurnedOffDuringTheReadTheLineGoesAlone(sessionIsTold: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try #require(Rig.changedDuringTheRead(sessionIsTold: sessionIsTold) { $0.agentPageContext = false })
            rig.answered()
            #expect(rig.requests == [AutocompleteChatRecorded.chat])
            #expect(rig.host.ghost == " tomorrow at noon.")
        }
    }
}
