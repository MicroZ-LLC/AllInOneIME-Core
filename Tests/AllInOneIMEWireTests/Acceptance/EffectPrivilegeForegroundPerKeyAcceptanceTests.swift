@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct EffectPrivilegeForegroundPerKeyAcceptanceTests {
    static func returnKey(t: UInt64) -> KeyFrame {
        KeyFrame(sid: 1, t: t, key: WireKey(vk: 0x0D, scan: 0x1C, text: "\r"))
    }

    static func askQuestion(_ rig: Rig, t: UInt64) -> (handled: Bool, delivered: [Composer.Effect]) {
        _ = rig.composer.typeKeys("@question hi")
        let before = rig.host.delivered.count
        let handled = rig.session.keyDown(returnKey(t: t)).handled
        return (handled, Array(rig.host.delivered.dropFirst(before)))
    }

    @Test(arguments: [true, false])
    func theNextKeyAsksTheForegroundAgain(firstInFront: Bool) throws {
        let rig = Rig(.trustedClient, foreground: firstInFront)

        let first = Self.askQuestion(rig, t: 1000)
        try Self.expectKey(first, inFront: firstInFront, rig, key: "key 1")

        _ = rig.composer.leaveField()
        rig.host.foreground = !firstInFront

        let second = Self.askQuestion(rig, t: 2000)
        try Self.expectKey(second, inFront: !firstInFront, rig, key: "key 2")
        #expect(rig.host.askedForeground == 2)
    }

    static func expectKey(_ key: (handled: Bool, delivered: [Composer.Effect]), inFront: Bool, _ rig: Rig,
                          key name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        #expect(key.handled, "\(name)", sourceLocation: sourceLocation)
        let requests = key.delivered.filter { EffectCase($0) == .startCommand }
        let notice = Composer.Effect.notice(ComposerSession.backgroundNotice)
        if inFront {
            let request = try #require(requests.first, "\(name): \(key.delivered)", sourceLocation: sourceLocation)
            #expect(requests.count == 1, "\(name): \(key.delivered)", sourceLocation: sourceLocation)
            guard case let .startCommand(command, input, id) = request else { return }
            #expect(command == .question && input == "hi", "\(name): \(request)", sourceLocation: sourceLocation)
            #expect(!key.delivered.contains(notice), "\(name): \(key.delivered)", sourceLocation: sourceLocation)
            #expect(!RefusalPath.startCommand.complete(rig.composer, id: id).isEmpty, "\(name): not waiting",
                    sourceLocation: sourceLocation)
        } else {
            #expect(requests.isEmpty, "\(name): \(key.delivered)", sourceLocation: sourceLocation)
            #expect(key.delivered == [notice, .commandUsed("question")], "\(name)", sourceLocation: sourceLocation)
            #expect(rig.composer.phase == .failed(ComposerSession.backgroundNotice), "\(name)",
                    sourceLocation: sourceLocation)
        }
    }
}
