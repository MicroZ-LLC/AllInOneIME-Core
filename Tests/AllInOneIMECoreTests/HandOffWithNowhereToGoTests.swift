import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

struct HandOffWithNowhereToGoTests {
    static let roles = [ModifierRoles.mac, .windows]

    func type(_ text: String, _ c: Composer) {
        for ch in text { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) }
    }

    func answered(handoff: [ChatHandoff.Destination], roles: ModifierRoles) throws -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.modifierRoles = roles
        c.handoffChoices = handoff
        c.remembersQuestions = false
        c.setInputMode(.english)
        _ = c.handleKeyDown(KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift))
        type("question", c)
        _ = c.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
        type("what is rust", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("A systems language.")]), isFinal: true, id: 1)
        try #require(c.isQuestionChat && c.phase == .choosing)
        try #require(c.handoffShown == handoff)
        return c
    }

    func primaryReturn(_ roles: ModifierRoles, keyCode: UInt16 = VirtualKey.returnKey) -> KeyEvent {
        KeyEvent(keyCode: keyCode, characters: "\r", modifiers: Modifiers.kind(roles.primary))
    }

    @Test(arguments: roles, [VirtualKey.returnKey, VirtualKey.keypadEnter])
    func primaryReturnIsConsumedAndDoesNothing(roles: ModifierRoles, keyCode: UInt16) throws {
        let c = try answered(handoff: [], roles: roles)
        #expect(c.handleKeyDown(primaryReturn(roles, keyCode: keyCode)) == .consumed())
        #expect(!c.handoffRequested && !c.showsHandoff)
        #expect(c.isQuestionChat && c.phase == .choosing && c.chatRound == 1)
    }

    @Test(arguments: roles)
    func aFollowUpBeingTypedStaysAndCanStillBeAsked(roles: ModifierRoles) throws {
        let c = try answered(handoff: [], roles: roles)
        type("who made it", c)
        #expect(c.handleKeyDown(primaryReturn(roles)) == .consumed())
        #expect(c.refineText == "who made it" && !c.handoffRequested)
        let asked = c.handleKeyDown(enterKey).effects.compactMap { if case let .startRefine(request, _) = $0 { request } else { nil } }
        #expect(asked.map { $0.turns.last?.instruction } == ["who made it"])
    }

    @Test(arguments: roles)
    func primaryReturnOpensTheListWhenThereIsSomethingToHandItTo(roles: ModifierRoles) throws {
        let c = try answered(handoff: [.copy], roles: roles)
        #expect(c.handleKeyDown(primaryReturn(roles)) == .consumed([.showPanel]))
        #expect(c.handoffRequested && c.showsHandoff)
    }
}
