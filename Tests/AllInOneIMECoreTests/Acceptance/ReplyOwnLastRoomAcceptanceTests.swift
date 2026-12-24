import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ReplyOwnLastRoomAcceptanceTests {
    typealias Rig = ReplyOwnLastRig

    struct Room: Sendable, CustomTestStringConvertible {
        let setting: Int
        let appClass: AppClass
        let withPage: Int
        let without: Int
        var testDescription: String { "\(setting) in \(appClass)" }
    }

    static let low = [200, 1000, 1999].flatMap { setting in
        [AppClass.chat, .mail, .other].map { Room(setting: setting, appClass: $0, withPage: 2000, without: setting) }
    }
    static let high = [2001, 3000, 4000].flatMap { setting in
        [AppClass.chat, .mail, .other].map { Room(setting: setting, appClass: $0, withPage: setting, without: setting) }
    }
    static let asShipped = [
        Room(setting: Config.default.maxTokens, appClass: .chat, withPage: 2000, without: 2000),
        Room(setting: Config.default.maxTokens, appClass: .mail, withPage: 2048, without: 2048),
        Room(setting: Config.default.maxTokens, appClass: .other, withPage: 2000, without: 2000),
    ]
    static let withoutPage = [
        ReplyContext(intent: "say yes"), ReplyContext(selection: Rig.body), ReplyContext(message: Rig.body),
        ReplyContext(screenshot: "them: " + Rig.body), ReplyContext(window: "me\nto Ann\n" + Rig.body),
        ReplyContext(window: "them: hi\nme: " + Rig.body),
    ]

    static func limit(_ message: String, _ room: Room, _ turns: [Refinement.Turn] = []) -> Int? {
        Rig.request(message, room.appClass, setting: room.setting, turns: turns).inferenceConfig.maxTokens
    }

    @Test(arguments: low)
    func aPageGetsRoomForTheAnswerWhenTheSettingIsLow(_ room: Room) {
        #expect(Self.limit(Rig.message(), room) == room.withPage)
        #expect(Self.limit(Rig.message(), room, Rig.turns(["shorter"])) == room.withPage, "refined")
    }

    @Test(arguments: high + asShipped)
    func aHigherSettingAndTheDefaultStayWithAPage(_ room: Room) {
        #expect(Self.limit(Rig.message(), room) == room.withPage)
        #expect(Self.limit(Rig.message(), room, Rig.turns(["shorter"])) == room.withPage, "refined")
    }

    @Test(arguments: low + high + asShipped)
    func withoutAPageTheLimitIsAsBefore(_ room: Room) {
        for context in Self.withoutPage {
            var context = context
            for followUp in [false, true] {
                context.followUp = followUp
                #expect(Self.limit(Prompt.replyMessage(context), room) == room.without, "\(context)")
                #expect(Self.limit(Prompt.replyMessage(context), room, Rig.turns(["shorter"])) == room.without, "\(context), refined")
            }
        }
    }

    static let page = PromptText(Rig.message())
    static let chat = PromptText(Prompt.replyMessage(ReplyContext(intent: "say yes", window: "them: hi\nme: " + Rig.body)))

    static func expect(_ limit: Int, _ service: Rig.Service, _ prompt: PromptText, setting: Int?, app: String = "com.google.Chrome",
                       sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let bodies = await service.bodies(prompt, setting: setting, app: app)
        try #require(!bodies.isEmpty, "nothing was sent", sourceLocation: sourceLocation)
        let limits = bodies.map(service.limit(in:))
        #expect(limits.allSatisfy { $0 == limit }, "\(limits), not \(limit)", sourceLocation: sourceLocation)
    }

    @Test(arguments: Rig.Service.allCases)
    func theServiceIsSentTheRoomOfAPage(_ service: Rig.Service) async throws {
        try await Self.expect(2000, service, Self.page, setting: 1000)
    }

    @Test(arguments: [Rig.Service.anthropic, .gemini])
    func theRoomToThinkIsOnTopOfTheRoomOfAPage(_ service: Rig.Service) async throws {
        let bodies = await service.bodies(Self.page, setting: 1000, effort: "low")
        try #require(!bodies.isEmpty, "nothing was sent")
        #expect(bodies.map(service.limit(in:)).allSatisfy { $0 == 2000 + HTTPProviders.thinkingHeadroom }, "\(bodies.map(service.limit(in:)))")
    }

    @Test(arguments: Rig.Service.allCases)
    func theServiceIsSentTheLimitAsBeforeOtherwise(_ service: Rig.Service) async throws {
        try await Self.expect(3000, service, Self.page, setting: 3000)
        try await Self.expect(1000, service, Self.chat, setting: 1000)
        try await Self.expect(2000, service, Self.chat, setting: nil)
        try await Self.expect(2048, service, Self.chat, setting: nil, app: "com.apple.mail")
    }
}
