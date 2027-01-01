import AllInOneIMECore

extension ComposerSession {
    public var agentResultShown: Bool { suggesting.line?.agentResultShown ?? false }

    private var isIdle: Bool {
        isFocused && !field.keepsNothing && !textStaysHere && !field.readOnly && keptDraft == nil && !composing
            && !composer.wantsPanel && !clipboardShown && composer.codeWord == nil
            && typingOut == nil && typingUnsure == nil
    }

    public func showAgentResult(_ result: AgentResult, shown: @escaping @Sendable (Bool) -> Void = { _ in }) {
        enqueue { [self] in
            guard alive, isIdle, let line = suggesting.line else { return shown(false) }
            send(autocompleteActions(line.showAgentResult(result)))
            shown(line.agentResultShown)
        }
    }

    public func hideAgentResult() {
        whenAlive { [self] in
            guard let line = suggesting.line, line.agentResultShown else { return }
            send(autocompleteActions(line.hideAgentResult()))
        }
    }

    public func putIn(_ text: String, done: @escaping @Sendable (Bool) -> Void) {
        enqueue { [self] in
            guard alive, isIdle, !rowsShown else { return done(false) }
            lastPush = nil
            send(autocompleteLeft() + put(text))
            guard let push = lastPush else { return done(false) }
            puttingIn[push] = done
        }
    }

    func putInFails() {
        let unanswered = puttingIn.values
        puttingIn = [:]
        for done in unanswered { done(false) }
    }

    func agentResultBeforeKey(_ event: KeyEvent) -> (handled: Bool, outputs: [Output]) {
        guard let (handled, actions) = suggesting.line?.agentResultTakesKey(event) else { return (false, []) }
        return (handled, autocompleteActions(actions))
    }
}
