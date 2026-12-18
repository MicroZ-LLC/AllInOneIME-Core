@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

// MARK: - A session to check the effect table's rows in (`EffectPrivilegeTable.swift`)

/// A session whose composer is driven by hand; `TestHost` records what the host was asked to do.
struct Rig {
    let composer: Composer
    let host = TestHost()
    let session: ComposerSession

    init(_ peer: WirePeer, foreground: Bool = true, allowsForeground: Bool = true) {
        composer = Composer(engine: LatinEngine(), voiceEnabled: true, actionKey: .enter)
        composer.setInputMode(.english)
        host.foreground = foreground
        session = ComposerSession(sid: 1, field: GoldenWriter.notepad, peer: peer, composer: composer, host: host,
                                  allowsForeground: allowsForeground, enqueue: { $0() })
    }

    func map(_ effects: [Composer.Effect], from origin: ComposerSession.Origin) -> [Output] {
        session.map(effects, from: origin)
    }

    var performed: [String] { host.performed }
}

extension WirePeer {
    static let untrustedClient = WirePeer(pid: 9999, integrity: .untrusted)
    static let sandboxedClient = WirePeer(pid: 9998, integrity: .medium, appContainer: true)
}

/// The request id in an effect's payload, by reflection: a check on the table's own `id` column.
func carriedID(_ value: Any) -> Int? {
    for child in Mirror(reflecting: value).children {
        if child.label == "id", let id = child.value as? Int { return id }
        if let id = carriedID(child.value) { return id }
    }
    return nil
}
