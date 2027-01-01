import AllInOneIMECore

extension ComposerSession {
    private var isIdle: Bool {
        isFocused && !textStaysHere && !field.readOnly && !input.keepsDraft && input.shownPanel() == nil && composer.codeWord == nil
            && !composer.isComposing && typingOut == nil && typingUnsure == nil
    }

    public func showAgentResult(_ result: AgentResult, shown: @escaping @Sendable (Bool) -> Void = { _ in }) {
        enqueue { [self] in
            guard alive, isIdle else { return shown(false) }
            act(from: .async) { input.showAgentResult(result) }
            shown(input.agentResultShown)
        }
    }

    public func hideAgentResult() {
        whenAlive { [self] in
            guard input.agentResultShown else { return }
            act(from: .async) { input.hideAgentResult() }
        }
    }

    public func putIn(_ text: String, done: @escaping @Sendable (Bool) -> Void) {
        enqueue { [self] in
            guard alive, isIdle else { return done(false) }
            lastPush = nil
            act(from: .async) { input.caretLeft() + [.commit(text)] + input.handle(.textPutInWithoutKey).outputs }
            guard let push = lastPush else { return done(false) }
            puttingIn[push] = done
        }
    }

    func putInFails() {
        let unanswered = puttingIn.values
        puttingIn = [:]
        for done in unanswered { done(false) }
    }
}
