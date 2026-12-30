import Foundation

extension SessionTasks {
    public func autocomplete(
        _ context: Autocomplete.Context, app: String?, id: Int, converter: Converter,
        messages: Autocomplete.MessagesReader? = nil
    ) {
        start(.autocomplete) { post in
            let account = HostedAccount.signedInWith()
            do {
                var context = context, asked: Config?
                if let messages {
                    asked = try converter.autocompleteSettings(app: app).config
                    context.messages = try await Self.lastMessages(messages, id: id)
                }
                let answer = try await converter.autocomplete(context, app: app, asked: asked)
                post(.suggested(.answered(.success(answer), request: id)))
            } catch {
                var error = error
                if case ProviderError.signedOut = error, !HostedAccount.refusedAsSignedOut(signedInWith: account) {
                    error = CancellationError()
                }
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                post(.suggested(.answered(.failure(error), request: id)))
            }
        }
    }

    private static func lastMessages(_ read: @escaping Autocomplete.MessagesReader, id: Int) async throws -> [ChatTranscript.Message] {
        let started = ProcessInfo.processInfo.systemUptime
        let stop = Locked(initialState: false)
        let stopped: @Sendable () -> Bool = { stop.withLock { $0 } }
        let found = await withTaskCancellationHandler {
            try? await ScreenText.firstOf(seconds: Autocomplete.messagesWait) {
                await offThePool { stopped() ? [] : read(stopped) }
            }
        } onCancel: {
            stop.withLock { $0 = true }
        }
        stop.withLock { $0 = true }
        try Task.checkCancellation()
        let messages = found ?? []
        let characters = messages.reduce(0) { $0 + $1.text.count }
        let seconds = String(format: "%.2f", ProcessInfo.processInfo.systemUptime - started)
        Self.log.notice("autocomplete \(id): \(messages.count) messages (\(characters) characters) read in \(seconds)s")
        return messages
    }
}
