@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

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
        if effects == [.showPanel] { opensSomethingToShow() }
        return session.map(effects, from: origin)
    }

    private func opensSomethingToShow() {
        _ = composer.typeKeys("@")
        #expect(composer.wantsPanel, "the premise: there is something to show")
    }

    var performed: [String] {
        host.delivered.map { effect in
            if case let .notice(text) = effect { return "sid 1: notice \(text)" }
            return "sid 1: \(ComposerSession.kind(of: effect))"
        }
    }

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

final class RigHost: WireHost, @unchecked Sendable {
    var foreground = true
    private(set) var delivered: [Composer.Effect] = []
    private(set) var askedForeground = 0

    func takes(_ effect: Composer.Effect, in session: ComposerSession) -> Bool {
        delivered.append(effect)
        return true
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {
        if case let .moveCaret(back, _) = output { delivered.append(.moveCaret(back: back)) }
    }

    func panel(shown: Bool, in session: ComposerSession) {}

    func ownsForeground(_ peer: WirePeer) -> Bool {
        askedForeground += 1
        return foreground
    }
}

extension Composer {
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
    static func route(of effect: Composer.Effect) -> Route? {
        rows.first { EffectCase($0.effect) == EffectCase(effect) }?.route
    }
}

func carriedID(_ value: Any) -> Int? {
    for child in Mirror(reflecting: value).children {
        if child.label == "id", let id = child.value as? Int { return id }
        if let id = carriedID(child.value) { return id }
    }
    return nil
}
