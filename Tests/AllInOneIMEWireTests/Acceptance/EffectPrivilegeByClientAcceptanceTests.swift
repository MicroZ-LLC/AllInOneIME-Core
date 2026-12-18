@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

// MARK: - The production code against the table, by client

/// What `ComposerSession.map` does with each row of the effect table (`EffectPrivilegeTable.swift`), by who asks (an
/// untrusted client, a trusted one in front or not) and from where (a key, a click in the engine's panel, later work).
struct EffectPrivilegeByClientAcceptanceTests {
    /// An untrusted client (and one in an AppContainer), whatever the origin: a privileged effect only gets the notice,
    /// with no `allowForeground`; the rest are done.
    @Test(arguments: EffectTable.rows)
    func anUntrustedClientGetsNoPrivilegedEffect(_ row: EffectRow) {
        for peer in [WirePeer.untrustedClient, .sandboxedClient] {
            for origin in [ComposerSession.Origin.key, .click, .async] {
                let rig = Rig(peer)
                let outputs = rig.map([row.effect], from: origin)
                let kind = ComposerSession.kind(of: row.effect)
                let notice = "sid 1: notice \(ComposerSession.untrustedNotice)"
                if row.privileged {
                    #expect(rig.performed == [notice], "\(row.label) from \(origin)")
                    #expect(!outputs.contains(.allowForeground), "\(row.label) from \(origin)")
                } else {
                    #expect(!rig.performed.contains(notice), "\(row.label) from \(origin)")
                    if row.route == .host, EffectCase(row.effect) != .notice {
                        #expect(rig.performed == ["sid 1: \(kind)"], "\(row.label) from \(origin)")
                    }
                }
            }
        }
    }

    /// A trusted client: everything is done; `allowForeground` comes first exactly for the effects that take the
    /// foreground, and only for a client that asked for it.
    @Test(arguments: EffectTable.rows)
    func aTrustedClientInTheForegroundGetsEverything(_ row: EffectRow) {
        for allows in [true, false] {
            let rig = Rig(.trustedClient, foreground: true, allowsForeground: allows)
            let outputs = rig.map([row.effect], from: .key)
            #expect(outputs.contains(.allowForeground) == (allows && row.foreground), "\(row.label), allows: \(allows)")
            if row.foreground, allows { #expect(outputs.first == .allowForeground, "\(row.label)") }
            if row.route == .host, EffectCase(row.effect) != .notice {
                #expect(rig.performed == ["sid 1: \(ComposerSession.kind(of: row.effect))"], "\(row.label)")
            } else if row.route == .output {
                #expect(rig.performed.isEmpty, "\(row.label): \(rig.performed)")
            }
        }
    }

    /// A trusted client whose window isn't in front: the check column. From a key every privileged effect is refused;
    /// from a click in the engine's panel or later work only the delayed window read is.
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
            }
        }
    }

    /// From a key, the foreground is asked once for all the key's effects, not once per effect.
    @Test func theForegroundIsAskedOncePerKey() {
        final class CountingHost: WireHost, @unchecked Sendable {
            var asked = 0
            var performed: [String] = []
            func perform(_ effect: Composer.Effect, in session: ComposerSession) { performed.append(ComposerSession.kind(of: effect)) }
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
