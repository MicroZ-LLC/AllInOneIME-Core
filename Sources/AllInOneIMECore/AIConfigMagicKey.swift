import Foundation

extension AIConfig {
    static func checkCommandTrigger(_ value: JSONValue, in config: Config, text: Text) -> Row? {
        let (path, label) = (Setting.commandTrigger.path, text.label(.commandTrigger))
        func refused(_ problem: Config.CommandTriggerProblem) -> Row {
            Row(key: path, label: label, status: .refused(problem.message(language: text.language)))
        }
        guard case let .string(symbol) = value else { return refused(.notASymbol) }
        if let problem = Config.offeredCommandTriggerProblem(symbol) { return refused(problem) }
        guard symbol != config.commandTrigger || !config.commandTriggerOn else { return nil }
        let old = config.commandTriggerOn ? config.commandTrigger : text.onOff(false)
        return Row(key: path, label: label, old: old, new: symbol, status: .change, edit: .commandTrigger(symbol))
    }
}

extension AIConfigPrompt {
    static func magicKeyLine(_ config: Config, compact: Bool) -> (part: Part, text: String) {
        let symbols = Config.commandTriggers.map { AIConfig.JSONValue.string($0).json }.joined(separator: ", ")
        return (.magicKey, "commandTrigger: the magic key, one symbol: typed at the start of a line, it opens the command list"
                    + "; a key combination (magicChord, such as ⌥Space) is set in Settings only"
                    + (compact ? "" : " — one of \(symbols)") + " — now \(AIConfig.JSONValue.string(config.commandTrigger).json)"
                    + (config.commandTriggerOn ? "" : " (off: only the key combination opens the commands)"))
    }
}

extension AIConfigFit {
    static let magicKeyNames = [
        "magic key", "command trigger", "魔法键", "魔法鍵", "マジックキー", "매직 키", "magische taste", "magischen taste",
        "touche magique", "tecla mágica", "tecla magica",
    ]

    static func magicKeyNamed(_ text: String) -> (named: Bool, rest: String) {
        var rest = text
        for name in magicKeyNames {
            let phrase = name.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"\s*"#)
            let pattern = name.unicodeScalars.contains { $0.value >= 0x2E80 } ? phrase : #"(?<![\p{L}\p{N}])"# + phrase + #"s?(?![\p{L}\p{N}])"#
            rest = rest.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        return (rest != text, rest)
    }
}
