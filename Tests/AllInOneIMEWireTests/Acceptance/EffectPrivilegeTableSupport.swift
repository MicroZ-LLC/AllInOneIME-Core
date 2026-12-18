@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

// MARK: - A session to check the effect table's rows in (`EffectPrivilegeTable.swift`)

/// A session whose composer is driven by hand; `RigHost` keeps what the host was asked to do.
struct Rig {
    let composer: Composer
    let host = RigHost()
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

    /// What the host was asked to do, as `TestHost` logs it: "sid 1: notice …", "sid 1: startCommand" …
    var performed: [String] {
        host.delivered.map { effect in
            if case let .notice(text) = effect { return "sid 1: notice \(text)" }
            return "sid 1: \(ComposerSession.kind(of: effect))"
        }
    }

    /// `row` done, and nothing else: an output row handed to the client exactly as the table says
    /// (`EffectTable.outputs`: the commit's text, its `afterKey`) with nothing for the host; a host row delivered to the
    /// host once, as it is (its payload, its request id), with `allowForeground` before it exactly when it takes the
    /// foreground and the client asked for that.
    func expectDone(_ row: EffectRow, _ outputs: [Output], _ comment: String,
                    sourceLocation: SourceLocation = #_sourceLocation) {
        switch row.route {
        case .output:
            #expect(EffectTable.outputs[EffectCase(row.effect)] != nil, "\(comment): no outputs in the table",
                    sourceLocation: sourceLocation)
            #expect(outputs == EffectTable.outputs[EffectCase(row.effect)], "\(comment)", sourceLocation: sourceLocation)
            #expect(host.delivered.isEmpty, "\(comment): \(host.delivered)", sourceLocation: sourceLocation)
        case .host:
            let allowed: [Output] = session.allowsForeground && row.foreground ? [.allowForeground] : []
            #expect(outputs == allowed, "\(comment)", sourceLocation: sourceLocation)
            #expect(host.delivered == [row.effect], "\(comment)", sourceLocation: sourceLocation)
            #expect(host.delivered.map { carriedID($0) } == [row.id], "\(comment)", sourceLocation: sourceLocation)
        }
    }
}

/// The engine's side for the rig: each effect it is asked to perform, kept as it came, and how many times it was asked
/// whether the client owns the foreground.
final class RigHost: WireHost, @unchecked Sendable {
    /// Whether the client owns the foreground (§8): what `ownsForeground` answers now.
    var foreground = true
    private(set) var delivered: [Composer.Effect] = []
    private(set) var askedForeground = 0

    func perform(_ effect: Composer.Effect, in session: ComposerSession) { delivered.append(effect) }

    func panel(shown: Bool, in session: ComposerSession) {}

    func ownsForeground(_ peer: WirePeer) -> Bool {
        askedForeground += 1
        return foreground
    }
}

extension Composer {
    /// `text`'s keys straight into the Composer, not through a session: their effects.
    func typeKeys(_ text: String) -> [Composer.Effect] {
        var effects: [Composer.Effect] = []
        for ch in text {
            let event = switch ch {
            case "@": KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
            case "\t": KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
            case "\r": KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r")
            case " ": KeyEvent(keyCode: VirtualKey.space, characters: " ")
            default: KeyEvent(keyCode: 0, characters: String(ch))
            }
            effects += handleKeyDown(event).effects
        }
        return effects
    }
}

extension WirePeer {
    static let untrustedClient = WirePeer(pid: 9999, integrity: .untrusted)
    static let sandboxedClient = WirePeer(pid: 9998, integrity: .medium, appContainer: true)
}

extension EffectTable {
    /// Where the rows of `effect`'s case say it goes.
    static func route(of effect: Composer.Effect) -> Route? {
        rows.first { EffectCase($0.effect) == EffectCase(effect) }?.route
    }
}

/// The request id in an effect's payload, by reflection: a check on the table's own `id` column.
func carriedID(_ value: Any) -> Int? {
    for child in Mirror(reflecting: value).children {
        if child.label == "id", let id = child.value as? Int { return id }
        if let id = carriedID(child.value) { return id }
    }
    return nil
}
