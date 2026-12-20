import Foundation

final class SignInCheck: @unchecked Sendable {
    private struct State {
        var continuation: CheckedContinuation<ClaudeSession.Availability, Never>?
        var process: (any ClaudeSessionProcess)?
        var output = Data()
        var timer: Task<Void, Never>?
    }

    private let backend: any SessionBackend
    private let state: Locked<State>

    init(backend: any SessionBackend, continuation: CheckedContinuation<ClaudeSession.Availability, Never>) {
        self.backend = backend
        state = Locked(initialState: State(continuation: continuation))
    }

    func started(_ process: any ClaudeSessionProcess) {
        let said = state.withLock { state -> Bool in
            if state.continuation != nil { state.process = process }
            return state.continuation == nil
        }
        if said { process.terminate() }
    }

    func timeout(_ timer: Task<Void, Never>) {
        let said = state.withLock { state -> Bool in
            state.timer = timer
            return state.continuation == nil
        }
        if said { timer.cancel() }
    }

    func line(_ line: Data) {
        if let signedIn = backend.signedIn(line: line) { return finish(signedIn ? .ready : .signedOut) }
        state.withLock { state in
            state.output.append(line)
            state.output.append(0x0A)
        }
    }

    func exited(_ status: Int32) {
        let output = state.withLock { $0.output }
        finish(backend.signedIn(status: status, output: output) == true ? .ready : .signedOut)
    }

    func end() -> (any ClaudeSessionProcess)? {
        let process = state.withLock { $0.process }
        finish(.unknown)
        return process
    }

    func finish(_ availability: ClaudeSession.Availability) {
        let said = state.withLock { state -> State in
            let said = state
            (state.continuation, state.process, state.timer) = (nil, nil, nil)
            return said
        }
        guard let continuation = said.continuation else { return }
        said.timer?.cancel()
        if let process = said.process { process.terminate() }
        continuation.resume(returning: availability)
    }
}
