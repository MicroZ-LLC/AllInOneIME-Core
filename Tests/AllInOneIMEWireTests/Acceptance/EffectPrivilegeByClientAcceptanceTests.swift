@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct EffectPrivilegeByClientAcceptanceTests {
    @Test(arguments: EffectTable.rows)
    func anUntrustedClientGetsNoPrivilegedEffect(_ row: EffectRow) {
        for peer in [WirePeer.untrustedClient, .sandboxedClient] {
            for origin in [ComposerSession.Origin.key, .click, .async] {
                let rig = Rig(peer)
                let outputs = rig.map([row.effect], from: origin)
                let notice = "sid 1: notice \(ComposerSession.untrustedNotice)"
                if row.privileged {
                    #expect(rig.performed == [notice], "\(row.label) from \(origin)")
                    #expect(!outputs.contains(.allowForeground), "\(row.label) from \(origin)")
                } else {
                    rig.expectDone(row, outputs, "\(row.label) from \(origin)")
                }
            }
        }
    }

    @Test(arguments: EffectTable.rows)
    func aTrustedClientInTheForegroundGetsEverything(_ row: EffectRow) {
        for allows in [true, false] {
            let rig = Rig(.trustedClient, foreground: true, allowsForeground: allows)
            let outputs = rig.map([row.effect], from: .key)
            rig.expectDone(row, outputs, "\(row.label), allows: \(allows)")
        }
    }

    @Test(arguments: EffectTable.rows)
    func aTrustedClientInTheBackground(_ row: EffectRow) {
        let refusedNotice = "sid 1: notice \(ComposerSession.backgroundNotice)"
        for origin in [ComposerSession.Origin.key, .click, .async] {
            let rig = Rig(.trustedClient, foreground: false)
            let outputs = rig.map([row.effect], from: origin)
            let refused = switch row.check {
            case .none: false
            case .fromAKey: origin == .key
            case .always: true
            }
            #expect(rig.performed.contains(refusedNotice) == refused, "\(row.label) from \(origin): \(rig.performed)")
            if refused {
                #expect(rig.performed == [refusedNotice], "\(row.label) from \(origin)")
                #expect(!outputs.contains(.allowForeground), "\(row.label) from \(origin)")
            } else {
                rig.expectDone(row, outputs, "\(row.label) from \(origin)")
            }
        }
    }

    @Test func theForegroundIsAskedOncePerKey() {
        final class CountingHost: WireHost, @unchecked Sendable {
            var asked = 0
            var performed: [String] = []
            func takes(_ effect: Composer.Effect, in session: ComposerSession) -> Bool {
                performed.append(ComposerSession.kind(of: effect))
                return true
            }
            func perform(_ output: SessionOutput, in session: ComposerSession) {}
            func panel(shown: Bool, in session: ComposerSession) {}
            func ownsForeground(_ peer: WirePeer) -> Bool {
                asked += 1
                return true
            }
        }
        let host = CountingHost()
        let composer = Composer(engine: LatinEngine(), actionKey: .enter)
        let session = ComposerSession(sid: 1, field: GoldenWriter.notepad, peer: .trustedClient, composer: composer, host: host,
                                      allowsForeground: false, enqueue: { $0() })
        _ = session.map([.copy("a"), .saveNote(text: "b"), .openSettings], from: .key)
        #expect(host.asked == 1)
        #expect(host.performed == ["copy", "saveNote", "openSettings"])
    }
}
