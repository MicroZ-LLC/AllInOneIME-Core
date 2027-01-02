import AllInOneIMECore
import Foundation

extension ComposerSession {
    func put(_ text: String, afterKey: Bool = false) -> [Output] {
        guard Composer.actsInTerminal(text), host.runsWhatIsTyped(self) else { return [.commit(text: text, afterKey: afterKey)] }
        guard !afterKey, let lines = linesToPaste(text) else {
            return [.commit(text: Composer.oneLine(text), afterKey: afterKey)]
        }
        host.pasteLines(lines, in: self)
        return []
    }

    private func linesToPaste(_ text: String) -> String? {
        let lines = Self.pastedLines(text)
        return !pasting.keysFollow && Composer.actsInTerminal(lines) && host.pastesLines(in: self) ? lines : nil
    }

    func caretSteps(_ back: Int, after text: String?) -> Int? {
        guard let text else { return back }
        let afterCaret = String(decoding: text.utf16.suffix(back), as: UTF16.self)
        guard Composer.actsInTerminal(text), host.runsWhatIsTyped(self) else { return afterCaret.count }
        return linesToPaste(text) == nil ? Composer.oneLine("|" + afterCaret).count - 1 : nil
    }

    static func pastedLines(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let shown = lines.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || $0.properties.generalCategory != .control }
        return String(String.UnicodeScalarView(shown)).trimmingCharacters(in: .newlines)
    }
}
