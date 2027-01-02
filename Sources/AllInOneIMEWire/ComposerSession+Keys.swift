import AllInOneIMECore
import Foundation

extension ComposerSession {
    struct ReadKey {
        var key: Key
        var usage: UInt16
        var text: String
        var textIgnoringModifiers: String
        var modifiers: Modifiers
        var isRepeat: Bool
        var isDeadKey: Bool

        func event(modifiers: Modifiers) -> KeyEvent {
            var event = KeyEvent(
                key: key, usage: usage, characters: text, charactersIgnoringModifiers: textIgnoringModifiers,
                modifiers: modifiers, isRepeat: isRepeat)
            event.isDeadKey = isDeadKey
            return event
        }
    }

    static func read(_ wire: WireKey) -> ReadKey? {
        var modifiers = wire.modifiers
        let key: Key, usage: UInt16
        if let vk = wire.vk {
            let scan = UInt8(truncatingIfNeeded: wire.scan ?? 0)
            if [0x10, 0xA0, 0xA1].contains(vk), WindowsKeyCodes.isFakeShift(scanCode: scan, extended: wire.extended) { return nil }
            usage = wire.scan == nil ? 0 : WindowsKeyCodes.usage(scanCode: scan, extended: wire.extended)
            key = WindowsKeyCodes.key(virtualKey: vk, usage: usage)
            modifiers = WindowsKeyCodes.markingAltGraph(modifiers, rightAltDown: modifiers.contains(.rightOption))
        } else {
            usage = wire.usage ?? 0
            key = wire.key ?? .other
        }
        return ReadKey(
            key: key, usage: usage, text: wire.text, textIgnoringModifiers: wire.textIgnoringModifiers ?? wire.text,
            modifiers: modifiers, isRepeat: wire.isRepeat, isDeadKey: wire.isDeadKey)
    }
}
