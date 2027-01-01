import AllInOneIMECore
import Foundation

extension ComposerSession {
    func intoField(_ text: String) -> String {
        guard Composer.actsInTerminal(text), host.runsWhatIsTyped(self) else { return text }
        return host.pastesLines(in: self) ? Self.pastedLines(text) : Composer.oneLine(text)
    }

    func put(_ text: String, afterKey: Bool = false) -> [Output] {
        guard Composer.actsInTerminal(text), host.runsWhatIsTyped(self) else { return [.commit(text: text, afterKey: afterKey)] }
        let lines = Self.pastedLines(text)
        guard !afterKey, Composer.actsInTerminal(lines), host.pastesLines(in: self) else {
            return [.commit(text: Composer.oneLine(text), afterKey: afterKey)]
        }
        host.pasteLines(lines, in: self)
        return []
    }

    func caretSteps(_ back: Int, after effects: [Composer.Effect]) -> Int? {
        let texts = effects.compactMap { effect -> String? in
            switch effect {
            case let .commit(text), let .commitAfterKey(text), let .replaceSelection(text, _), let .typeOut(text): text
            default: nil
            }
        }
        guard let text = texts.last else { return back }
        guard !Composer.actsInTerminal(text) || !host.runsWhatIsTyped(self) else { return nil }
        return String(decoding: text.utf16.suffix(back), as: UTF16.self).count
    }

    static func pastedLines(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let shown = lines.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || $0.properties.generalCategory != .control }
        return String(String.UnicodeScalarView(shown)).trimmingCharacters(in: .newlines)
    }
}
