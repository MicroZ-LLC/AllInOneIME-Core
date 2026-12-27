import Foundation

extension SessionTasks {
    func check(_ texts: [String], to sink: Egress.Sink, settings: @escaping @Sendable () -> RedactionSettings?) -> TaskID {
        start(nil) { post in
            post(.checked(await Self.offThePool { Egress.check(texts, to: sink, settings: settings()) }))
        }
    }

    func resume(
        _ followUp: String, in session: ClaudeSessionManager?, settings: @escaping @Sendable () -> RedactionSettings?,
        opened: String, language: String, with handOff: SessionSendableBox<(String) async throws -> Void>
    ) {
        start(nil) { post in
            let verdict = await Self.offThePool {
                guard let session else { return Egress.check([followUp], to: .handOff, settings: settings()) }
                return Egress.check([followUp], settings: settings(), session: session)
            }
            guard let sent = verdict.sent([followUp])?.first else {
                Self.log.notice("resume: nothing sent: the settings can't be read")
                return post(.notice(Egress.unreadableFollowUp(language: language)))
            }
            post(.notice(Egress.told(opened, hidden: verdict.hiddenCount, language: language) ?? ""))
            do {
                try await handOff.value(sent)
            } catch {
                Self.log.error("@question: could not open the Claude session: \(type(of: error)), \(private: String(describing: error))")
                post(.notice(UIText.describe(error)))
            }
        }
    }

    public func startAgent(_ prompt: String, page: String?, with start: @escaping @Sendable (String) async throws -> String) {
        self.start(nil) { post in
            do {
                _ = try await start(prompt)
                if let page { post(.agentStarted(page: page)) }
            } catch {
                Self.log.error("@agent in the background failed: \(type(of: error)), \(private: String(describing: error))")
                post(.agentFailed(UIText.describe(error)))
            }
        }
    }
}
