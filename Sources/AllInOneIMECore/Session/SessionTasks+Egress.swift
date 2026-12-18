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
