import Foundation

/// What the composer sends out of the core to a coding agent or a program in Terminal, and with a conversation handed
/// on, checked as it goes (`Egress`): what hiding sensitive information hides goes as placeholders, which stay there;
/// nothing goes during secure input.
extension Composer {
    /// `texts` as they may go to `sink` (`Egress.check`): with the user's hiding (`redaction`), nothing during secure
    /// input or in a password field (`secureInputActive`).
    func sending(_ texts: [String], to sink: Egress.Sink) -> Egress.Verdict {
        Egress.check(texts, to: sink, settings: redaction(), secret: secureInputActive())
    }

    /// The same of the text `compose` puts together of parts hidden first (`Egress.check(to:settings:secret:composing:)`).
    func sending(to sink: Egress.Sink, composing compose: (_ hide: (String) -> String) -> String) -> Egress.Verdict {
        Egress.check(to: sink, settings: redaction(), secret: secureInputActive(), composing: compose)
    }

    /// `notice` with what `verdict` hid said after it (`Egress.told`), in the interface language.
    func told(_ notice: String?, _ verdict: Egress.Verdict) -> String? {
        Egress.told(notice, hidden: verdict.hiddenCount, language: messages.language)
    }

    /// A terminal command on `input`: `@agent` (in Terminal, or in the background with `claudeInBackground`) or a custom
    /// one (its program in Terminal, `input` in its arguments). During secure input nothing starts and the draft stays.
    /// A custom command's text is hidden here, never its own arguments (the user's, which its program needs as written);
    /// the agent's prompt is hidden where it leaves, with the page it may take along (`InputSession.runAgent`): its
    /// notice comes first, so that what was hidden is said after it.
    func startInTerminal(_ command: Command, input: String) -> Response {
        let verdict = sending([input], to: .handOff)
        guard let sent = verdict.sent([input])?.first else {
            return .consumed([.updateMarkedText, .notice(command.custom == nil ? messages.secureInputTerminal : messages.secureInputCommand)])
        }
        // The session runs in its own window: nothing to wait for or insert here.
        let usage = used(command)
        if let custom = command.custom {
            return .consumed(finish(committing: "") + [.launchInTerminal(argv: custom.arguments(for: sent)),
                                                       .notice(told(messages.ranInTerminal, verdict) ?? ""), usage])
        }
        if command == .agent, claudeInBackground {
            return .consumed(finish(committing: "") + [.notice(messages.startedInBackground), .startBackgroundAgent(prompt: input), usage])
        }
        return .consumed(finish(committing: "") + [.notice(messages.openedTerminal), .runInTerminal(prompt: input), usage])
    }
}
