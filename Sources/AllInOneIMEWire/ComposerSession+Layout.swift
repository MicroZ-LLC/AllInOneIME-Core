import AllInOneIMECore
import Foundation

public enum LayoutStroke: Equatable, Sendable {
    case text(String, unmodified: String)
    case dead(String)
}

public struct TypingLayout: Sendable {
    public var stroke: @Sendable (_ key: WireKey) -> LayoutStroke?
    public var compose: @Sendable (_ dead: String, _ text: String) -> String?

    public init(
        stroke: @escaping @Sendable (_ key: WireKey) -> LayoutStroke?,
        compose: @escaping @Sendable (_ dead: String, _ text: String) -> String?
    ) {
        (self.stroke, self.compose) = (stroke, compose)
    }
}

extension ComposerSession {
    func typedOnLayout(_ frame: KeyFrame, _ key: ReadKey) -> (handled: Bool, outputs: [Output]) {
        guard !field.secure, composer.input == .language(.french), let layout = host.frenchLayout(in: self)
        else {
            deadKey = nil
            return keyPressed(frame, key)
        }
        let waiting = deadKey
        deadKey = nil
        let typesHere = key.key == .character || key.key == .space && waiting != nil
        guard Self.types(key), typesHere, let stroke = layout.stroke(frame.key) else {
            return withoutStroke(frame, key, after: waiting)
        }
        switch stroke {
        case let .dead(accent):
            deadKey = accent
            return (true, waiting.map { typed($0, unmodified: $0, as: key, in: frame) } ?? [])
        case let .text(text, unmodified):
            let whole = waiting.map { layout.compose($0, text) ?? $0 + text }
            return (true, typed(whole ?? text, unmodified: whole ?? unmodified, as: key, in: frame))
        }
    }

    private func withoutStroke(_ frame: KeyFrame, _ key: ReadKey, after waiting: String?) -> (handled: Bool, outputs: [Output]) {
        guard let waiting else { return keyPressed(frame, key) }
        if key.key == .backspace || key.key == .escape { return (true, []) }
        let accent = typed(waiting, unmodified: waiting, as: key, in: frame)
        let (handled, outputs) = keyPressed(frame, key)
        return (handled, accent + outputs)
    }

    private func typed(_ text: String, unmodified: String, as key: ReadKey, in frame: KeyFrame) -> [Output] {
        var laidOut = key
        (laidOut.key, laidOut.text, laidOut.textIgnoringModifiers, laidOut.isDeadKey) = (.character, text, unmodified, false)
        laidOut.modifiers = key.modifiers.intersection([.shift, .leftShift, .rightShift, .capsLock])
        let (handled, outputs) = keyPressed(frame, laidOut)
        return handled ? outputs : outputs + put(text)
    }

    private static func types(_ key: ReadKey) -> Bool {
        let held = key.modifiers
        return !held.contains(.command) && (held.isDisjoint(with: [.control, .option]) || held.contains(.rightOption))
    }
}
