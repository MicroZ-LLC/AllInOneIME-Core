import Foundation

public protocol KeyTranslator: Sendable {
    func translate(usage: UInt16, _ modifiers: KeyModifiers, state: inout UInt32, deadKeys: Bool) -> String
}

public struct DeadKeyComposer {
    private var state: UInt32 = 0

    public init() {}

    public mutating func reset() { state = 0 }

    public mutating func compose(_ event: KeyEvent, in layout: (any KeyTranslator)?) -> KeyEvent {
        let before = state
        state = 0
        guard let layout, event.modifiers.isDisjoint(with: [.command, .control]) else { return event }
        var none: UInt32 = 0
        let alone = layout.translate(usage: event.usage, event.modifiers, state: &none, deadKeys: false)
        guard !alone.isEmpty, event.characters.isEmpty || event.characters == alone else { return event }
        var after = before
        let typed = layout.translate(usage: event.usage, event.modifiers, state: &after, deadKeys: true)
        var key = event
        if typed.isEmpty, after != 0 {
            state = after
            key.isDeadKey = true
            key.characters = alone
            return key
        }
        guard before != 0, !typed.isEmpty, typed.unicodeScalars.allSatisfy(KeyEvent.isPrintable) else { return event }
        key.composed = typed
        return key
    }
}
