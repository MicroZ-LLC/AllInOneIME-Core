import Foundation
@testable import AllInOneIMECore
import AllInOneIMETestSupport

extension FakeHost {
    var inputLine: String? {
        guard let input = panel?.input, !input.text.isEmpty else { return nil }
        let characters = Array(input.prompt + input.text)
        var line = ""
        for (index, character) in characters.enumerated() {
            if character == " ", index > 0, index + 1 < characters.count,
               characters[index - 1].isASCII && characters[index - 1].isLetter,
               characters[index + 1].isASCII && characters[index + 1].isLetter { continue }
            line.append(character)
        }
        return line
    }

    func composes(_ text: String) -> Bool { marked.isEmpty && inputLine == text }

    var composing: String { "marked \(marked.debugDescription), input line \(inputLine.debugDescription)" }
}
