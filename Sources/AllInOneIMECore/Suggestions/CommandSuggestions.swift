import Foundation

extension CustomCommand {
    public var suggestionSource: Result<CompletionSource, CompletionRefusal>? {
        guard type == .suggestions else { return nil }
        let name = name.lowercased()
        guard let prefix, !prefix.trimmingCharacters(in: .whitespaces).isEmpty else {
            return .failure(CompletionRefusal(name: name, reason: "a suggestions command needs a prefix"))
        }
        typealias JSON = AIConfig.JSONValue
        let summary = (self.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var fields: [String: JSON] = ["name": .string(name), "title": .string(summary.isEmpty ? name : summary),
                                      "prefix": .string(prefix), "list": .bool(true)]
        if let minChars { fields["minChars"] = .number(Double(minChars)) }
        if let compare { fields["compare"] = .string(compare) }
        if let refresh { fields["refresh"] = .string(refresh) }
        if let query { fields["query"] = .bool(query) }
        if let queryMinChars { fields["queryMinChars"] = .number(Double(queryMinChars)) }
        if let insert { fields["insert"] = insert }
        let read = CompletionDeclaration.read(.array([.object(fields)]), type: .script, timeoutSeconds: timeout)
        if let source = read.sources.first { return .success(source) }
        return .failure(read.refused.first ?? CompletionRefusal(name: name, reason: "not a suggestion source"))
    }

    func suggestionProblem(trigger: String?) -> Problem? {
        guard let prefix = prefix.flatMap(CompletionDeclaration.prefix) else { return .badPrefix }
        if let trigger, prefix.first.map(String.init) == trigger { return .prefixIsMagicKey(trigger) }
        if timeout > PluginManifest.maxTimeout { return .timeoutTooLong }
        if case .failure = CompletionDeclaration.insert(insert) { return .badTemplate }
        if case let .failure(refusal)? = suggestionSource { return .suggestions(refusal.reason) }
        return nil
    }

    public var queryTimeout: Double { min(timeout, 3) }

    public func suggestionArguments(query text: String?) -> [String] {
        guard let argv, let program = argv.first else { return [] }
        let arguments = argv.dropFirst()
        guard let text else {
            return [program] + arguments.filter { $0 != Self.placeholder }.map { $0.replacingOccurrences(of: Self.placeholder, with: "") }
        }
        guard arguments.contains(where: { $0.contains(Self.placeholder) }) else { return argv + [text] }
        return [program] + arguments.map { $0.replacingOccurrences(of: Self.placeholder, with: text) }
    }

    public enum InsertPreset: String, CaseIterable, Sendable {
        case match
        case title
        case titleAndLink

        public var insert: AIConfig.JSONValue? {
            typealias JSON = AIConfig.JSONValue
            let titled: JSON = .array([.string("{arg} {title}"), .string("{arg}")])
            switch self {
            case .match: return nil
            case .title: return .object(["default": titled])
            case .titleAndLink:
                return .object(["default": titled,
                                "chat": .array([.string("{arg} {title} {url}"), .string("{arg} {title}"), .string("{arg}")])])
            }
        }

        public init?(_ insert: AIConfig.JSONValue?) {
            guard let read = Self.rows(insert), let preset = Self.allCases.first(where: { Self.rows($0.insert) == read }) else {
                return nil
            }
            self = preset
        }

        private static func rows(_ insert: AIConfig.JSONValue?) -> [CompletionInsert.Templates]? {
            guard case let .success(read) = CompletionDeclaration.insert(insert) else { return nil }
            let terminal = (read.terminal ?? read.default) == .off ? .off : read.terminal ?? .templates(["{match}"])
            return [read.default, read.chat ?? read.default, terminal]
        }
    }
}

public struct CommandCompletionRunner: CommandCompletionRuntime {
    public var environment: [String: String]?

    public init(environment: [String: String]? = nil) { self.environment = environment }

    static let maxOutput = PluginCompletionRuntime.maxOutput

    public func list(_ command: CustomCommand) async throws -> Data {
        try await run(command.suggestionArguments(query: nil), timeout: command.timeout)
    }

    public func query(_ text: String, _ command: CustomCommand) async throws -> Data {
        try await run(command.suggestionArguments(query: text), timeout: command.queryTimeout)
    }

    private func run(_ argv: [String], timeout: Double) async throws -> Data {
        guard !argv.isEmpty else { throw CommandRunner.RunError.notFound("") }
        let output = try await CommandRunner.output(argv, stdin: nil, timeout: timeout, maxOutput: Self.maxOutput,
                                                    environment: environment)
        return Data(output.utf8)
    }
}
