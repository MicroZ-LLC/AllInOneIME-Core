@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

// MARK: - The foreground check is each key's own

/// From a key, a privileged effect needs the client to own the foreground "when the key arrives" (§8). The session asks
/// once per key (`theForegroundIsAskedOncePerKey`) and keeps the answer while it handles that key: the next key must
/// ask again. One session, two keys through it (`ComposerSession.keyDown`), who owns the foreground changed between
/// them; the second key is decided by the table (`startCommand`: privileged, checked from a key, handed back with
/// `fail` when refused) for the foreground as it is now, never by the answer kept for the first.
struct EffectPrivilegeForegroundPerKeyAcceptanceTests {
    /// Return, as the Windows client sends it.
    static func returnKey(t: UInt64) -> KeyFrame {
        KeyFrame(sid: 1, t: t, key: WireKey(vk: 0x0D, scan: 0x1C, text: "\r"))
    }

    /// `@question hi` typed straight into the Composer (only the Returns go through the session), then Return through
    /// the session: what the host was handed for that key.
    static func askQuestion(_ rig: Rig, t: UInt64) -> (handled: Bool, delivered: [Composer.Effect]) {
        _ = rig.composer.typeKeys("@question hi")
        let before = rig.host.delivered.count
        let handled = rig.session.keyDown(returnKey(t: t)).handled
        return (handled, Array(rig.host.delivered.dropFirst(before)))
    }

    /// Key 1 with the client in front (or not), then the client goes to the background (or comes to the front), then
    /// key 2: each key done or refused for the foreground it arrived in.
    @Test(arguments: [true, false])
    func theNextKeyAsksTheForegroundAgain(firstInFront: Bool) throws {
        let rig = Rig(.trustedClient, foreground: firstInFront)

        let first = Self.askQuestion(rig, t: 1000)
        try Self.expectKey(first, inFront: firstInFront, rig, key: "key 1")

        // Between the keys: the question given up (straight into the Composer: no key), and the foreground changed.
        _ = rig.composer.leaveField()
        rig.host.foreground = !firstInFront

        let second = Self.askQuestion(rig, t: 2000)
        try Self.expectKey(second, inFront: !firstInFront, rig, key: "key 2")
        // Asked once for each key: the second key's answer is its own.
        #expect(rig.host.askedForeground == 2)
    }

    /// A Return on `@question hi` as the table says for a trusted client: in front, `startCommand` handed to the host
    /// once (`question`, "hi", its request id), and the request waits for it; in the background, not handed to the
    /// host, the background notice and the request handed back (`fail`: the Composer shows the notice).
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
