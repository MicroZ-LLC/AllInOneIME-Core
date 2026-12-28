import Foundation

enum KeyboardLockName {
    private static let shortestStart = 4
    private static let names = [
        "lock keyboard", "lock the keyboard", "keyboard lock", "clean keyboard", "clean the keyboard", "clean keyboard mode",
        "锁键盘", "锁住键盘", "锁定键盘", "键盘锁", "擦键盘", "清洁键盘",
        "鎖鍵盤", "鎖住鍵盤", "鎖定鍵盤", "鍵盤鎖", "擦鍵盤", "清潔鍵盤",
    ].map(plain)

    static func isMeant(by typed: [String], language: String) -> Bool {
        let names = names + [plain(InterfaceWords(language: language).lockKeyboard)]
        return typed.map(plain).contains { typed in
            names.contains(typed) || typed.count >= shortestStart && Command.lockKeyboard.name.hasPrefix(typed)
        }
    }

    private static func isStarted(by typed: [String], language: String) -> Bool {
        let names = names + [plain(InterfaceWords(language: language).lockKeyboard)]
        return typed.map(plain).contains { typed in
            guard let first = typed.first else { return false }
            return (!first.isASCII || typed.count >= shortestStart) && names.contains { $0.hasPrefix(typed) }
        }
    }

    static func matches(_ found: [Command], for letters: String, language: String) -> [Command] {
        letters.isEmpty || isMeant(by: [letters], language: language) ? found : found.filter { $0 != .lockKeyboard }
    }

    static func placing(_ input: OneAt.Input) -> (input: OneAt.Input, listed: [OneAt.Action]) {
        let typed = [input.text, input.letters].compactMap { $0 }.filter { !$0.isEmpty }
        guard !typed.isEmpty else { return (input, []) }
        var input = input
        input.named.removeAll { $0 == .lockKeyboard }
        guard input.commands.contains(.lockKeyboard) else { return (input, []) }
        if isMeant(by: typed, language: input.language) {
            let spelledOut = input.named.first.map { typed.contains($0.name) } ?? false
            input.named.insert(.lockKeyboard, at: spelledOut ? 1 : 0)
            return (input, [])
        }
        return (input, isStarted(by: typed, language: input.language) ? [.command(.lockKeyboard)] : [])
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { !$0.isWhitespace }
    }
}

extension Command {
    public static let lockKeyboard = Command(name: "lockkeyboard", kind: .settings)

    static var builtinNames: Set<String> { Set(builtins.filter(\.isOnThisPlatform).map(\.name)) }

    var runsHere: Bool { isOnThisPlatform && (!needsChildProcess || Platform.current.processes.canLaunch) }

    private var isOnThisPlatform: Bool { self != .lockKeyboard || Platform.current.terms.device == .mac }
}

extension InterfaceWords {
    public var lockKeyboard: String { tr("锁住键盘", "Lock Keyboard") }
}
