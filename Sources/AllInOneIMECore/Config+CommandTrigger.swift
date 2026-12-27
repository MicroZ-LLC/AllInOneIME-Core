import Foundation

extension Config {
    public static func validCommandTrigger(_ value: String) -> Bool { commandTriggerProblem(value) == nil }

    public static func commandTriggerProblem(_ value: String) -> CommandTriggerProblem? {
        guard value.unicodeScalars.count == 1, let scalar = value.unicodeScalars.first, (33...126).contains(scalar.value),
            !CharacterSet.alphanumerics.contains(scalar)
        else { return .notASymbol }
        return typingSymbols.contains(Character(value)) ? .typingSymbol(value) : nil
    }

    public static let typingSymbols: Set<Character> = [
        "'", "`", "-", "=", "[", "]", ",", ".", ":", ";", "/", "\\", "?", "\"", "(", ")", "<", ">", "{", "}", "_",
    ]

    public static let punctuationTriggers: Set<Character> = ["!", "$", "^"]

    public static let commandTriggers = ["~", "!", "@", "#", "$", "%", "^", "&", "*", "+"]

    public static func offeredCommandTriggerProblem(_ value: String) -> CommandTriggerProblem? {
        if let problem = commandTriggerProblem(value) { return problem }
        return commandTriggers.contains(value) ? nil : .notOffered(value)
    }

    public enum CommandTriggerProblem: Error, Equatable, LocalizedError {
        case notASymbol
        case typingSymbol(String)
        case notOffered(String)

        public var errorDescription: String? { message(language: UIText.language) }

        public func message(typed: String, language: String) -> String {
            let t = InterfaceWords(language: language)
            let first = Config.commandTriggers.prefix(3).map { String($0) }
            guard first.count == 3 else { return "" }
            let examples = t.tr("\(first[0])、\(first[1]) 或 \(first[2])", "\(first[0]), \(first[1]) or \(first[2])")
            switch self {
            case .notASymbol:
                return t.tr(
                    "「\(typed)」不能用。请输入符号，如 \(examples)。",
                    "“\(typed)” can't be used. Type a symbol, for example \(examples).")
            case .typingSymbol:
                return t.tr(
                    "「\(typed)」打字时要用。请输入别的符号，如 \(examples)。",
                    "“\(typed)” is needed for typing. Type another symbol, for example \(examples).")
            case .notOffered:
                return t.tr(
                    "「\(typed)」不能再用了。请输入别的符号，如 \(examples)。",
                    "“\(typed)” can't be used any more. Type another symbol, for example \(examples).")
            }
        }

        public func message(language: String) -> String {
            let t = InterfaceWords(language: language), these = Config.commandTriggers.joined(separator: " ")
            switch self {
            case .notASymbol:
                return t.tr(
                    "魔法键的字符只能是一个符号，不能是字母、数字或空格。可以用：\(these)",
                    "The magic key's character must be one symbol, not a letter, digit or space. These work: \(these)")
            case let .typingSymbol(symbol):
                return t.tr(
                    "\(symbol) 打字时要用（拼音或中文标点），不能用来打开命令。可以用：\(these)",
                    "\(symbol) is needed for typing (pinyin or Chinese punctuation), so it can't open commands. These work: \(these)")
            case let .notOffered(symbol):
                return t.tr(
                    "\(symbol) 不能再选作魔法键了。可以用：\(these)",
                    "\(symbol) can't be chosen as the magic key any more. These work: \(these)")
            }
        }
    }
}
