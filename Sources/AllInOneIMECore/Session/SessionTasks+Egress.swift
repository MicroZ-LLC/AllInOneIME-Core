import Foundation

// MARK: - What leaves for an agent or a program

extension SessionTasks {
    /// `texts` checked as they leave for `sink` (`Egress.check`) off the session's thread, on a queue of their own rather
    /// than the pool (`offThePool`): the hidden words and the key detectors over a long text, and `settings`, the user's
    /// hiding as it is read there (nil: the settings can't be read; a shell's loader may read the file). The answer:
    /// `TaskUpdate.checked`; the id, what it answers.
    func check(_ texts: [String], to sink: Egress.Sink, settings: @escaping @Sendable () -> RedactionSettings?) -> TaskID {
        start(nil) { post in
            post(.checked(await Self.offThePool { Egress.check(texts, to: sink, settings: settings()) }))
        }
    }

    /// A follow-up into the input method's own `session` in Terminal (`Composer.Effect.continueClaudeSession`), all off
    /// the session's thread: `followUp` hidden by the session's own hiding (`Egress.check(_:settings:secret:session:)`: its
    /// placeholders go on from the rounds before), `opened` said with how many were hidden (`Egress.told`), then `handOff`
    /// (it waits for our process to end on the task, holding no thread). Nothing goes while the settings can't be read
    /// (the composer refused it before; this is the backstop). A failure says why (`SessionHandOffError`).
    func resume(_ followUp: String, in session: ClaudeSessionManager?, settings: @escaping @Sendable () -> RedactionSettings?,
                opened: String, language: String, with handOff: SessionSendableBox<(String) async throws -> Void>) {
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

    /// `@agent` in the background (`SessionServices.startAgent`); `page`: the page it took along, said once it started.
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
