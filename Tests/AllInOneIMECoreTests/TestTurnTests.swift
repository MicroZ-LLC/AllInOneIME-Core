import Foundation
import Testing
import AllInOneIMECore
import AllInOneIMETestSupport

struct TestTurnTests {
    @Test func waitingForTheTurnHoldsNoThread() async {
        let turn = TestTurn()
        let tests = ProcessInfo.processInfo.activeProcessorCount * 4
        let state = Locked(initialState: (inside: 0, most: 0, done: 0, stuck: false))
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<tests {
                group.addTask {
                    await turn.run {
                        let stuck = state.withLock { state in
                            state.inside += 1
                            state.most = max(state.most, state.inside)
                            return state.stuck
                        }
                        defer { state.withLock { $0.inside -= 1; $0.done += 1 } }
                        guard !stuck else { return }
                        let ran = DispatchSemaphore(value: 0)
                        Task { ran.signal() }
                        if ran.wait(timeout: .now() + 20) == .timedOut {
                            state.withLock { $0.stuck = true }
                            Issue.record("the work on the pool got no thread")
                        }
                    }
                }
            }
        }
        #expect(state.withLock { $0.done } == tests)
        #expect(state.withLock { $0.most } == 1)
    }

    @Test func heldInItsBodyOnly() async {
        let turn = TestTurn()
        #expect(!turn.isHeld)
        #expect(await turn.run { turn.isHeld })
        #expect(!turn.isHeld)
        #expect(await TestTurn().run { !turn.isHeld }, "another turn's")
    }
}
