import Foundation

/// What the composer sends out of the core to a coding agent or a program in Terminal, and with a conversation handed
/// on, checked as it goes (`Egress`): what hiding sensitive information hides goes as placeholders, which stay there;
/// nothing goes during secure input, nor while the settings can't be read.
extension Composer {
    /// `texts` as they may go to `sink` (`Egress.check`): with the user's hiding (`redaction`; nil: the settings can't be
    /// read), nothing during secure input or in a password field (`secureInputActive`).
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

    /// Why `verdict` let nothing go: the settings can't be read (`Egress.unreadable`), else `secure` (secure input, a
    /// password field).
    func refusal(_ verdict: Egress.Verdict, secure: String) -> String {
        if case .unreadable = verdict { return Egress.unreadable(language: messages.language) }
        return secure
    }

    /// A terminal command on `input`: `@agent` (in Terminal, or in the background with `claudeInBackground`) or a custom
    /// one (its program in Terminal, `input` in its arguments). During secure input nothing starts and the draft stays.
    /// What either sends is checked off the key's thread where the session is (the hidden words and the key detectors
    /// over a long text): the agent's prompt where it leaves, with the page it may take along (`InputSession.runAgent`),
    /// its notice first so that what was hidden is said after it; a custom command's text as its arguments get it
    /// (`CustomCommand.substituted`), never its own arguments (the user's, which its program needs as written), by
    /// `launchesChecked`. Without one (the composer alone) that text is checked here.
    func startInTerminal(_ command: Command, input: String) -> Response {
        guard !secureInputActive() else {
            return .consumed([.updateMarkedText, .notice(command.custom == nil ? messages.secureInputTerminal : messages.secureInputCommand)])
        }
        // Settings that can't be read refuse every launch (`Egress.check`): said here, before the draft is cleared, so the
        // user can mend the file and press again. Read again where it leaves, the backstop if it breaks in between.
        if case .unreadable = sending([], to: .handOff) {
            return .consumed([.updateMarkedText, .notice(Egress.unreadable(language: messages.language))])
        }
        // The session runs in its own window: nothing to wait for or insert here.
        let usage = used(command)
        if let custom = command.custom {
            if let launch = launchesChecked {
                launch(custom, input)
                return .consumed(finish(committing: "") + [usage])
            }
            let text = custom.substituted(input)
            let verdict = sending([text], to: .handOff)
            guard let sent = verdict.sent([text])?.first else {
                return .consumed([.updateMarkedText, .notice(refusal(verdict, secure: messages.secureInputCommand))])
            }
            return .consumed(finish(committing: "") + [.launchInTerminal(argv: custom.arguments(for: sent)),
                                                       .notice(told(messages.ranInTerminal, verdict) ?? ""), usage])
        }
        if command == .agent, claudeInBackground {
            return .consumed(finish(committing: "") + [.notice(messages.startedInBackground), .startBackgroundAgent(prompt: input), usage])
        }
        return .consumed(finish(committing: "") + [.notice(messages.openedTerminal), .runInTerminal(prompt: input), usage])
    }

    /// Whether `text` typed into a terminal would do something there besides go in: a line break is Return (the shell
    /// runs the line), a tab completion, another control character a key of its own (ESC, ^C, ^D: an empty shell
    /// closes). What `oneLine` takes out.
    public static func actsInTerminal(_ text: String) -> Bool {
        text.unicodeScalars.contains { [.control, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) }
    }
}

extension CustomCommand {
    /// `input` as `arguments(for:)` puts it in the arguments and `standardInput(for:)` in what its program reads: its
    /// full-width punctuation as ASCII where it types Latin (`halfWidth`). What is checked as it leaves (`Egress`), so
    /// that a hidden phrase written with straight quotes and typed with curly ones (or "。" for ".") is found as its
    /// program gets it.
    func substituted(_ input: String) -> String {
        typesLatin ? Self.halfWidth(input) : input
    }
}
