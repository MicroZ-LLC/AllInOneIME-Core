import Foundation

extension ScriptMaker {
    static let maxTokens = 2000
    static let shortestTimeout: TimeInterval = 180
    static let longestAnswer: TimeInterval = 300

    public static func live(
        config: Config, client: ChatClient = patientClient(),
        loadCredentials: @escaping ChatClient.CredentialLoader = { try await AWSCredentialResolver.shared.resolve(profile: $0) },
        loadKey: @escaping ChatClient.KeyLoader = { try APIKeys.load($0, for: $1) },
        executable: String = Bundle.main.executablePath ?? CommandLine.arguments[0]
    ) -> ScriptMaker {
        let config = patient(config)
        return ScriptMaker(
            ask: { messages in
                guard config.provider != .apple else { throw Failure.onDeviceOnly }
                let (request, redaction) = request(messages, config: config)
                let stream = client.stream(request, config: config, loadCredentials: loadCredentials, loadKey: loadKey)
                let answer = try await collect(stream)
                return restored(answer, redaction)
            },
            run: { try await trial($0, input: $1, executable: executable) },
            clip: { ScriptPrompt.clipped($0, to: $1, hiding: hiding(config)) })
    }

    public static func patientClient() -> ChatClient { ChatClient(bedrock: .patient(longest: longestAnswer)) }

    static func patient(_ config: Config) -> Config {
        var config = config
        config.timeoutSeconds = max(config.timeoutSeconds, shortestTimeout)
        return config
    }

    static func hiding(_ config: Config) -> RedactionSettings {
        guard config.redaction.enabled else { return AIConfig.keysOnly }
        var settings = config.redaction
        settings.keys = true
        return settings
    }

    static func restored(_ answer: String, _ redaction: Redaction?) -> String {
        (redaction?.hidden ?? []).reduce(answer) { $0.replacingOccurrences(of: $1.placeholder, with: $1.value) }
    }

    static func request(_ messages: [ConverseRequest.Message], config: Config) -> (ConverseRequest, Redaction?) {
        var system = ScriptPrompt.system
        var messages = messages
        var redaction = Redaction(hiding(config))
        let texts = messages.map { PromptText($0.content.map(\.text).joined(separator: "\n")) }
        if let hidden = redaction?.hide(texts) {
            for (index, text) in hidden.enumerated() { messages[index].content = [.init(text)] }
            if redaction?.count ?? 0 > 0 { system += "\n\n" + Redaction.note }
        }
        let tokens = config.provider == .hosted ? maxTokens : max(config.maxTokens, 2 * maxTokens)
        return (
            ConverseRequest(system: [.init(system)], messages: messages, inferenceConfig: .init(maxTokens: tokens, temperature: nil)),
            redaction
        )
    }

    private static func collect(_ stream: AsyncThrowingStream<BedrockStreamEvent, Error>) async throws -> String {
        var text = ""
        for try await event in stream {
            _ = event.apply(to: &text)
            if text.utf8.count > PluginManifest.maxScriptBytes { break }
        }
        try Task.checkCancellation()
        return text
    }

    static func trial(_ draft: ScriptDraft, input: String, executable: String) async throws -> String {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("allinoneime-script-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try draft.write(to: folder)
        let plugin = InstalledPlugin(manifest: draft.manifest, directory: folder, isLocal: true)
        let language: Language = UIText.language.hasPrefix("zh") ? .chinese : .english
        let command = PluginRunner.command(for: plugin, executable: executable, language: language)
        let typed = draft.manifest.narrowsInput ? CustomCommand.halfWidth(input) : input
        let values = PluginPreference.values(for: plugin, set: [:])
        return try await CommandRunner.output(
            command.arguments(for: typed),
            stdin: draft.manifest.preferences.isEmpty ? typed : PluginRunner.standardInput(typed, preferences: values),
            timeout: command.timeout, maxOutput: CommandRunner.maxOutputBytes, failureLimit: PluginManifest.maxScriptBytes)
    }
}
