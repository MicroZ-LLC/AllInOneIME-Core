import Foundation

extension Composer {
    func sending(_ texts: [String], to sink: Egress.Sink) -> Egress.Verdict {
        Egress.check(texts, to: sink, settings: redaction(), secret: secureInputActive())
    }

    func sending(to sink: Egress.Sink, composing compose: (_ hide: (String) -> String) -> String) -> Egress.Verdict {
        Egress.check(to: sink, settings: redaction(), secret: secureInputActive(), composing: compose)
    }

    func told(_ notice: String?, _ verdict: Egress.Verdict) -> String? {
        Egress.told(notice, hidden: verdict.hiddenCount, language: messages.language)
    }

    func refusal(_ verdict: Egress.Verdict, secure: String) -> String {
        if case .unreadable = verdict { return Egress.unreadable(language: messages.language) }
        return secure
    }

    func startInTerminal(_ command: Command, input: String) -> Response {
        guard !secureInputActive() else {
            return .consumed([
                .updateMarkedText, .notice(command.custom == nil ? messages.secureInputTerminal : messages.secureInputCommand),
            ])
        }
        if case .unreadable = sending([], to: .handOff) {
            return .consumed([.updateMarkedText, .notice(Egress.unreadable(language: messages.language))])
        }
        let usage = used(command)
        if let custom = command.custom {
            if let launch = launchesChecked {
                let finished = finish(committing: "")
                launch(custom, input)
                return .consumed(finished + [usage])
            }
            let text = custom.substituted(input)
            let verdict = sending([text], to: .handOff)
            guard let sent = verdict.sent([text])?.first else {
                return .consumed([.updateMarkedText, .notice(refusal(verdict, secure: messages.secureInputCommand))])
            }
            return .consumed(
                finish(committing: "") + [
                    .launchInTerminal(argv: custom.arguments(for: sent)),
                    .notice(told(messages.ranInTerminal, verdict) ?? ""), usage,
                ])
        }
        if command == .agent, claudeInBackground {
            return .consumed(finish(committing: "") + [.notice(messages.startedInBackground), .startBackgroundAgent(prompt: input), usage])
        }
        return .consumed(finish(committing: "") + [.notice(messages.openedTerminal), .runInTerminal(prompt: input), usage])
    }

    public static func actsInTerminal(_ text: String) -> Bool {
        text.unicodeScalars.contains { [.control, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) }
    }
}

extension CustomCommand {
    func substituted(_ input: String) -> String {
        typesLatin ? Self.halfWidth(input) : input
    }
}
