import Foundation

public enum CommandTrial {
    public struct Refusal: Error, Equatable, InterfaceDescribedError {
        public var message: String
        public var interfaceDescription: String? { message }

        public init(_ message: String) { self.message = message }
    }

    public typealias Asker = @Sendable (CustomCommand, String) async throws -> String

    public static func offered(_ type: CustomCommand.CommandType) -> Bool { type != .suggestions }

    public static func asks(_ type: CustomCommand.CommandType) -> Bool { type == .prompt }

    public static func confirmation(_ config: Config) -> String {
        let provider = UIText.name(config.provider)
        return tr("这会把样例发给\(provider)", "This sends the sample to \(provider)", key: "commandTrial.sends")
    }

    public static func run(_ command: CustomCommand, sample: String, ask: Asker) async throws -> String {
        try Task.checkCancellation()
        let messages = Composer.Messages.make(language: UIText.language)
        switch command.problem(among: []) {
        case nil, .emptyName?, .nameNotLetters?, .nameTaken?: break
        case let problem?: throw Refusal(UIText.describe(problem))
        }
        if command.type == .snippet { return try snippet(command, sample: sample, messages: messages) }
        guard !sample.isEmpty else { throw Refusal(messages.typeAfterCommand) }
        let output: String
        switch command.type {
        case .prompt:
            output = try await ask(command, sample)
        case .run:
            output = try await finalOutput(CommandRunner.run(command, input: sample))
        case .terminal:
            output = try await CommandRunner.output(command.arguments(for: sample), stdin: nil, timeout: CustomCommand.defaultTimeout,
                                                    maxOutput: CommandRunner.maxOutputBytes)
        case .link:
            guard sample.count <= LinkTemplate.maxInputLength else { throw Refusal(messages.linkTooLong) }
            guard let url = LinkTemplate.url(command.url ?? "", input: sample) else { throw Refusal(messages.noResult) }
            output = url.absoluteString
        case .snippet, .suggestions:
            throw Refusal(messages.noResult)
        }
        try Task.checkCancellation()
        guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Refusal(messages.noResult) }
        return output
    }

    public static func ask(_ command: CustomCommand, sample: String, config: Config) async throws -> String {
        let converter = Converter(loadConfig: { config })
        let name = command.name.isEmpty ? "test" : command.name.lowercased()
        var answer = ""
        for try await update in converter.generate(Command(name: name, kind: .generate, custom: command), input: sample, fresh: true)
        where update.isFinal {
            answer = update.result.versions.map(\.text).joined(separator: "\n")
        }
        return answer
    }

    private static func finalOutput(_ updates: AsyncThrowingStream<ConversionUpdate, Error>) async throws -> String {
        var output = ""
        for try await update in updates where update.isFinal { output = update.rawText }
        return output
    }

    private static func snippet(_ command: CustomCommand, sample: String, messages: Composer.Messages) throws -> String {
        let text = command.text ?? ""
        guard text.count <= Composer.maxNoteLength else { throw Refusal(messages.snippetTooLong) }
        let template = SnippetTemplate.parse(text)
        let selected = !template.needsTyping && template.needs.contains(.selection)
        let typed = selected ? "" : sample
        var fields: [String] = []
        if !template.fieldLabels.isEmpty {
            fields = ScriptCommand.split(typed, into: template.fieldLabels.count)
            let missing = zip(template.fieldLabels, fields).filter { $0.1.isEmpty }.map(\.0)
            guard missing.isEmpty else { throw Refusal(messages.scriptNeeds + missing.joined(separator: ", ")) }
        } else if template.needs.contains(.input), typed.isEmpty {
            throw Refusal(messages.typeAfterCommand)
        }
        let values = SnippetValues(input: typed, fields: fields, clipboard: "‹clipboard›", selection: selected ? sample : "‹selection›",
                                   timeZone: .current, locale: Locale(identifier: UIText.language))
        var rendered = template.render(values)
        if !template.needsTyping, !typed.isEmpty {
            rendered.text += " " + typed
            rendered.caretBack = rendered.caretBack.map { $0 + 1 + typed.utf16.count }
        }
        guard rendered.text.count <= Composer.maxNoteLength else { throw Refusal(messages.snippetTooLong) }
        guard let back = rendered.caretBack else { return rendered.text }
        let units = Array(rendered.text.utf16)
        let at = max(units.count - back, 0)
        return String(decoding: units[..<at], as: UTF16.self) + "▏" + String(decoding: units[at...], as: UTF16.self)
    }
}
