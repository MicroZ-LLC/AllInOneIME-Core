import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct TranslateModeWireTests {
    typealias Client = ComposerSessionTests.Client

    private func client() -> Client {
        let client = Client()
        client.engine.host.timers = client.engine.clock
        return client
    }

    private func shift(_ client: Client, down: Bool, isRepeat: Bool = false) {
        client.t += 10
        var key = WireKey(vk: 0x10, scan: 0x2A, text: "", textIgnoringModifiers: "", modifiers: down ? [.shift, .leftShift] : [])
        key.isRepeat = isRepeat
        let frame = KeyFrame(sid: 1, t: client.t, key: key)
        client.send(down ? .keyDown(frame) : .keyUp(frame))
    }

    private func wait(_ client: Client, _ seconds: Double) {
        client.engine.clock.advance(by: seconds)
        client.engine.runUntilIdle()
    }

    private func held(_ client: Client) -> [String] { client.engine.host.performed.filter { $0.hasPrefix("shift") } }

    @Test func holdingShiftTwoSecondsHintsThenToggles() {
        let client = client()
        shift(client, down: true)
        shift(client, down: true, isRepeat: true)
        wait(client, 0.9)
        #expect(held(client) == [])
        wait(client, 0.2)
        #expect(held(client) == ["shift held: hint"])
        wait(client, 1)
        #expect(held(client) == ["shift held: hint", "shift hold ended", "shift held: toggle"])
        wait(client, 5)
        #expect(held(client).count == 3)
    }

    @Test func aTapOrAnotherKeyEndsTheHold() {
        let client = client()
        shift(client, down: true)
        shift(client, down: false)
        wait(client, 3)
        #expect(held(client) == [])
        shift(client, down: true)
        wait(client, 1.1)
        client.type("A")
        wait(client, 3)
        #expect(held(client) == ["shift held: hint", "shift hold ended"])
    }

    @Test func aHoldIsForTheFieldItBeganIn() {
        let client = client()
        shift(client, down: true)
        client.send(.blur(sid: 1))
        wait(client, 3)
        #expect(held(client) == [])
    }

    @Test func withTheSwitchOffHoldingDoesNothing() {
        let client = client()
        client.engine.host.holdsToTranslate = false
        shift(client, down: true)
        wait(client, 3)
        #expect(held(client) == [])
    }

    @Test func theChipIsUpWhileTheModeIsOnAndGoesWithTheField() throws {
        let client = client()
        client.type("@")
        client.press(vk: 0x1B, scan: 0x01, text: "\u{1B}")
        let session = try #require(client.engine.host.sessions[1])
        session.feed { $0.setTranslateMode(.init(target: .english)) }
        client.engine.runUntilIdle()
        #expect(session.showsTranslateChip)
        #expect(client.type("@") == [])
        #expect(client.press(vk: 0x1B, scan: 0x01, text: "\u{1B}") == [])
        let id = client.nextID
        #expect(client.send(.blur(sid: 1)).contains(.result(re: id, outputs: [.panel(shown: false)])))
        #expect(!session.showsTranslateChip)
    }

    @Test func aFieldEnteredWhileTheModeIsOnGetsIt() throws {
        let client = client()
        client.type("@")
        let session = try #require(client.engine.host.sessions[1])
        client.send(.blur(sid: 1))
        client.engine.host.translating = .init(target: .english)
        #expect(client.send(.focus(sid: 1, focus: 2, field: nil)).contains { "\($0)".contains("panel(shown: true)") })
        #expect(session.composer.translateMode?.target == .english)
    }

    @Test(arguments: [0.5, 1.5])
    func switchedOffDuringTheHoldItTurnsNothingOn(_ after: Double) {
        let client = client()
        shift(client, down: true)
        wait(client, after)
        client.engine.host.holdsToTranslate = false
        wait(client, 3)
        #expect(held(client) == (after < 1 ? [] : ["shift held: hint", "shift hold ended"]))
    }
}
