import Foundation

enum KeyboardLockName {
    private static let shortestStart = 4
    private static let names = [
        "lock keyboard", "lock the keyboard", "keyboard lock", "clean keyboard", "clean the keyboard", "clean keyboard mode",
        "锁键盘", "锁住键盘", "锁定键盘", "键盘锁", "擦键盘", "清洁键盘",
        "鎖鍵盤", "鎖住鍵盤", "鎖定鍵盤", "鍵盤鎖", "擦鍵盤", "清潔鍵盤",
    ].map(plain)
    private static let pinyin = ["suojianpan", "suozhujianpan", "suodingjianpan", "jianpansuo", "cajianpan", "qingjiejianpan"]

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
        if isMeant(by: typed, language: input.language) || input.spelled.map({ pinyin.contains(plain($0)) }) == true {
            let spelledOut = input.named.first.map { typed.map(plain).contains($0.name) } ?? false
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

    public static var builtins: [Command] {
        keyboardCanLock ? builtinsOfAllPlatforms : builtinsOfAllPlatforms.filter { $0 != .lockKeyboard }
    }

    private static var keyboardCanLock: Bool {
        #if os(macOS) || os(Linux)
        return Platform.current.terms.device == .mac
        #else
        return false
        #endif
    }

    static var builtinNames: Set<String> { Set(builtins.map(\.name)) }
}

extension InterfaceWords {
    public var lockKeyboard: String { tr("锁住键盘", "Lock Keyboard") }
}
