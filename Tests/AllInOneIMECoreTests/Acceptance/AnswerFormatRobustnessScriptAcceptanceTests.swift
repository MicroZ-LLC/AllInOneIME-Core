import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct AnswerFormatRobustnessScriptAcceptanceTests {
    struct Written: Sendable, CustomTestStringConvertible {
        var name: String
        var answer: String
        var testDescription: String { name }
    }

    static let json = AnswerFormat.scriptJSON
    static let code = AnswerFormat.scriptCode
    static let block = "```js\n" + code + "\n```"
    static let wrongJSON = json.replacingOccurrences(of: "\"rate\"", with: "\"rates\"")
    static let wrongBlock = block.replacingOccurrences(of: "toFixed(2)", with: "toFixed(0)")

    static let harmless = [
        Written(name: "JSON in a json block", answer: "```json\n\(json)\n```\n\(block)"),
        Written(name: "JSON in a plain block", answer: "```\n\(json)\n```\n\n\(block)"),
        Written(name: "a sentence before each block", answer: "The command:\n```json\n\(json)\n```\nThe script:\n\(block)"),
        Written(name: "a heading between", answer: "\(json)\n\n**Script**\n\n\(block)"),
        Written(name: "the whole word javascript", answer: json + "\n```javascript\n\(code)\n```"),
        Written(name: "JS in capitals", answer: json + "\n```JS\n\(code)\n```"),
        Written(name: "an example block after", answer: "\(json)\n\(block)\nTry it:\n```\n@rate 100 usd cny\n```"),
    ]

    static let unclear = [
        Written(name: "a script block with no language", answer: json + "\n```\n\(code)\n```"),
        Written(name: "a script block of another language", answer: json + "\n```typescript\n\(code)\n```"),
        Written(name: "a space before js", answer: json + "\n``` js\n\(code)\n```"),
        Written(name: "tildes for the fence", answer: json + "\n~~~js\n\(code)\n~~~"),
        Written(name: "the closing fence on the last line", answer: json + "\n```js\n\(code)```"),
        Written(name: "words after the closing fence", answer: "\(json)\n\(block) That's it."),
        Written(name: "the script before the JSON", answer: "\(block)\n\(json)"),
        Written(name: "braces in the sentence before", answer: "For {amount} {from} {to}:\n\(json)\n\(block)"),
    ]

    static let corrected = [
        Written(name: "a corrected script after the first", answer: "\(json)\n\(wrongBlock)\nThat rounds too much. Corrected:\n\(block)"),
        Written(name: "a corrected answer after the first",
                answer: "\(wrongJSON)\n\(wrongBlock)\nThat rounds too much. Corrected:\n\(json)\n\(block)"),
    ]

    static func texts(_ answer: String) -> [String] { AnswerReaders.script(answer, final: true).rows.map(\.text) }

    @Test(arguments: harmless)
    func aHarmlessFormIsReadIntact(_ written: Written) {
        #expect(Self.texts(written.answer) == AnswerFormat.scriptValues, "\(written.answer.debugDescription)")
    }

    @Test(arguments: unclear + corrected)
    func anUnclearFormIsReadIntactOrRefused(_ written: Written) {
        let texts = Self.texts(written.answer)
        #expect(texts.isEmpty || texts == AnswerFormat.scriptValues, "\(written.answer.debugDescription)")
    }

    @Test(arguments: harmless + unclear)
    func anAnswerCutAnywhereIsReadIntactOrRefused(_ written: Written) {
        let scalars = written.answer.unicodeScalars
        for count in 0..<scalars.count {
            let cut = String(String.UnicodeScalarView(scalars.prefix(count)))
            let texts = Self.texts(cut)
            guard !texts.isEmpty, texts != AnswerFormat.scriptValues else { continue }
            Issue.record("read as \(texts) for \(cut.debugDescription)")
            return
        }
    }

    @Test(arguments: [
        #"{"keep": true}"#, "{\n  \"keep\": true\n}", "```json\n{\"keep\": true}\n```", "The script is right.\n{\"keep\": true}",
        "\r\n{\"keep\": true}\r\n",
    ])
    func keepingTheScriptIsRead(_ answer: String) {
        #expect(Self.texts(answer) == ["keep"], "\(answer.debugDescription)")
    }
}
