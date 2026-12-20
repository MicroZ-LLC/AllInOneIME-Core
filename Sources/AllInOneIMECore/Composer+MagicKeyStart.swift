import Foundation

extension Composer {
    func magicKeyAtStart() -> Bool { Self.opensList(after: characterBeforeCaret()) }

    public static func opensList(after before: Character?) -> Bool { before?.isNewline ?? true }

    func afterPutting(_ effects: [Effect], _ handle: () -> Response) -> Response {
        let put = effects.last { if case .commit = $0 { true } else { false } }
        guard case let .commit(text)? = put, let last = text.last else { return handle() }
        let told = characterBeforeCaret
        characterBeforeCaret = { last }
        defer { characterBeforeCaret = told }
        return handle()
    }
}
