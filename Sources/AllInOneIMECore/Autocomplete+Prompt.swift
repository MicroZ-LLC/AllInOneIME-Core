import Foundation

extension Prompt {
    public static let autocompleteVersion = 5

    public static let autocompleteConversationNote =
        "The text between <conversation> and </conversation> is the end of the "
        + "chat the user is writing in, the newest message last. A message between <me> and </me> is the user's own; one "
        + "between <them> and </them> is another person's. Else a line may start with its sender's name, and a line with no "
        + "name is from the one above. If no line is marked as the user's, any of the names can be the user's, also the "
        + "newest one. " + frontContextRule + " What the user types is their next message in that chat. Let it fit: take the "
        + "names, dates, places and what was asked from the conversation. If you can't tell whether the user answers the "
        + "newest line or goes on from their own, take only names, dates and places from the conversation. Write only what "
        + "the user would say, never what another person would say next, and never repeat a message. Don't invent facts, and "
        + "don't agree, promise or refuse unless the user's text already does. Write in the language of the text in "
        + "<before>, whatever language the conversation is in."

    static func autocompleteSystem(app: String?, spaced: Bool = true, onDevice: Bool = false) -> String {
        let place: String
        switch AppClass(app: app) {
        case .chat: place = "a chat message"
        case .mail: place = "an email"
        case .other: place = "a document or a text field"
        }
        let start =
            spaced
            ? "If the text stops inside a word, first finish that word, with no space before it; otherwise start with a "
                + "space before the next word (none in Chinese or Japanese)."
            : "If the text stops inside a word, first finish that word. Never start with a space: one is put in where a "
                + "new word starts."
        let form =
            onDevice
            ? "Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations."
            : "Answer in this form, with nothing before or after it: "
                + "\(Autocomplete.opening)\(Autocomplete.wordsToGive)\(Autocomplete.closing). Plain text inside: no other tags, no quotes, no explanations."
        let nothing =
            onDevice
            ? "If you can't tell how it goes on, answer with nothing at all."
            : "If you can't tell how it goes on, or it needs a fact you don't know (a number, a code, a time), answer with only "
                + "\(Autocomplete.opening)\(Autocomplete.closing). Never explain."
        let length =
            onDevice
            ? "At most one sentence, ending where that sentence ends; at most \(Autocomplete.maxWords) words "
                + "(\(Autocomplete.maxWideCharacters) characters in Chinese or Japanese)."
            : "Finish the whole sentence, not just the next word: usually 5 to \(Autocomplete.maxWords) words (8 to "
                + "\(Autocomplete.maxWideCharacters) characters in Chinese or Japanese), never more, ending where that sentence "
                + "ends. Write what people really say there, not empty phrases, but never make up a name, a time, a place, a "
                + "number or a result. If the text already is a complete sentence, write only its missing punctuation mark, or "
                + "one short next sentence by the same person."
        return """
            You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray \
            after the caret. The text is \(place). The text before the caret is between <before> and </before>. The text \
            between <after> and </after>, if any, is already in the field after the caret: never write it.

            Rules:
            - \(form)
            - Write as the user, going on with their own text: never reply to it, answer it or greet them.
            - \(start)
            - Never repeat the text before the caret.
            - Use the same language, tone and style as the text.
            - \(length)
            - \(nothing)
            """
    }

    typealias AutocompleteExample = (context: Autocomplete.Context, answer: String)

    static let autocompleteEnglishExamples: [AutocompleteExample] = [
        (.init(before: "Can we push the deadline to"), " next Wednesday?"),
        (.init(before: "Hi Mark,\nJust a quick reminder about", after: "\nCheers,"), " the budget review on Friday."),
        (.init(before: "Thank you for the invitation."), " I would be happy to join."),
        (.init(before: "Please review the attached docu"), "ment before our call."),
    ]
    static let autocompleteChineseExamples: [AutocompleteExample] = [
        (.init(before: "这周五晚上我们"), "一起去吃火锅吧？"),
        (.init(before: "下班后我打算", after: "\n别忘了带钥匙"), "去超市买点水果。"),
        (.init(before: "感谢大家的支持，"), "我们下周会公布最终结果。"),
    ]

    static func autocompleteExamples(
        for before: String, spaced: Bool = true,
        chinese: ChineseCharacters = .simplified
    ) -> [AutocompleteExample] {
        let text = Autocomplete.languageText(before)
        if text.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }) {
            return []
        }
        if text.contains(where: \.isWideLetter) {
            let written = chinese.language.written
            return autocompleteChineseExamples.map { example in
                (.init(before: written(example.context.before), after: written(example.context.after)), written(example.answer))
            }
        }
        guard AppleModel.mostlyLatin(text) else { return [] }
        return spaced ? autocompleteEnglishExamples : autocompleteEnglishExamples.map { ($0.context, String($0.answer.drop { $0 == " " })) }
    }

    public static func autocompleteRequest(
        _ context: Autocomplete.Context, app: String?, onDevice: Bool = false,
        chinese: ChineseCharacters = .simplified
    ) -> ConverseRequest {
        let text = Autocomplete.languageText(context.before)
        let english = AppleModel.mostlyLatin(text) && !text.contains(where: \.isWideLetter) && Autocomplete.looksEnglish(text)
        let spaced = !onDevice || !english
        let examples =
            onDevice
            ? autocompleteExamples(for: context.before, spaced: spaced, chinese: chinese).flatMap { example in
                [
                    ConverseRequest.Message(role: "user", text: autocompleteMessage(example.context)),
                    ConverseRequest.Message(role: "assistant", text: example.answer),
                ]
            } : []
        let fixes = context.takesFixes && !onDevice
        let note = (fixes ? typingFixRules : "") + (context.messages.isEmpty ? "" : "\n\n" + autocompleteConversationNote)
        return ConverseRequest(
            system: [.init(autocompleteSystem(app: app, spaced: spaced, onDevice: onDevice) + note)],
            messages: examples + [.init(role: "user", text: autocompleteMessage(context))],
            inferenceConfig: .init(maxTokens: fixes ? Autocomplete.maxTokensWithFixes : Autocomplete.maxTokens, temperature: 0.2))
    }

    static func autocompleteMessage(_ context: Autocomplete.Context) -> String {
        autocompleteConversation(context.messages) + "<before>\(Autocomplete.sent(context.before))</before>"
            + (context.after.isEmpty ? "" : "\n<after>\(context.after)</after>")
    }

    private static func autocompleteConversation(_ messages: [ChatTranscript.Message]) -> String {
        guard !messages.isEmpty else { return "" }
        let lines = messages.map { message in
            let text = Redaction.xmlEscaped(message.text)
            switch message.speaker {
            case .me: return "<me>\(text)</me>"
            case .them: return "<them>\(text)</them>"
            case .unknown: return text
            }
        }
        return "<conversation>\n" + lines.joined(separator: "\n") + "\n</conversation>\n"
    }
}
