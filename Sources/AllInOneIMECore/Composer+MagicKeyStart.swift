import Foundation

extension Composer {
    func magicKeyAtStart() -> Bool { Self.opensList(after: characterBeforeCaret()) }

    public static let zeroWidthFillers: Set<Character> = ["\u{200B}", "\u{FEFF}", "\u{2060}"]

    public static func opensList(after before: Character?) -> Bool {
        guard let before else { return true }
        return before.isNewline || zeroWidthFillers.contains(before)
    }

    func afterPutting(_ effects: [Effect], _ handle: () -> Response) -> Response {
        let put = effects.last { if case .commit = $0 { true } else { false } }
        guard case let .commit(text)? = put, let last = text.last else { return handle() }
        let told = characterBeforeCaret
        characterBeforeCaret = { last }
        defer { characterBeforeCaret = told }
        return handle()
    }
}
