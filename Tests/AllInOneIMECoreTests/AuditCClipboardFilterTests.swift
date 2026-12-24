import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AuditCClipboardFilterTests {
    static let rows: [ClipboardHistoryField.Row] = [
        .text("memo 1", copiedAt: nil), .text("你好世界", copiedAt: nil), .text("memo 2", copiedAt: nil),
        .text("git status", copiedAt: nil), .permission,
    ]

    final class Hog: @unchecked Sendable {
        private let gate = DispatchSemaphore(value: 0)
        private let started = Locked(initialState: 0)
        let count: Int

        init() {
            count = 2 * ProcessInfo.processInfo.activeProcessorCount + 8
        }

        @discardableResult
        func occupy() -> Int {
            for index in 0..<count {
                let priority: TaskPriority = index < count - 4 ? .userInitiated : (index % 2 == 0 ? .medium : .utility)
                Task.detached(priority: priority) { [self] in
                    started.withLock { $0 += 1 }
                    Self.block(gate)
                }
            }
            var running = 0, steady = 0
            let deadline = Date().addingTimeInterval(3)
            while Date() < deadline, steady < 20 {
                Thread.sleep(forTimeInterval: 0.01)
                let now = started.withLock { $0 }
                steady = now == running && now > 0 ? steady + 1 : 0
                running = now
            }
            return running
        }

        func release() {
            for _ in 0..<count { gate.signal() }
        }

        private static func block(_ gate: DispatchSemaphore) {
            _ = gate.wait(timeout: .now() + 30)
        }
    }

    static func onThread(_ body: @escaping @Sendable () -> Void) -> DispatchSemaphore {
        let done = DispatchSemaphore(value: 0)
        Thread {
            body()
            done.signal()
        }.start()
        return done
    }

    static func eventually(_ index: ClipboardFilter.Index, _ filter: String, finds expected: [Int]) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        repeat {
            if index.rowsNow(filter) == expected { return true }
            Thread.sleep(forTimeInterval: 0.05)
        } while Date() < deadline
        return false
    }

    @Test func rowsNowFindsTheRowsAFilterKeeps() async throws {
        let index = ClipboardFilter.Index(Self.rows, language: "en")
        #expect(await index.rows("memo") == [0, 2])
        #expect(index.rowsNow("memo") == [0, 2])
        #expect(index.rowsNow("nihao") == [1])
        #expect(index.rowsNow("nhsj") == [1])
        #expect(index.rowsNow("STATUS") == [3])
        #expect(index.rowsNow("zz") == [])
    }

    @Test func rowsNowComesBackWhenEveryCooperativeThreadIsTaken() throws {
        let index = ClipboardFilter.Index(Self.rows, language: "en")
        #expect(Self.eventually(index, "memo", finds: [0, 2]))
        let hog = Hog()
        let running = hog.occupy()
        let found = Locked<[Int]?>(initialState: nil)
        let done = Self.onThread {
            let rows = index.rowsNow("memo")
            found.withLock { $0 = rows }
        }
        let cameBack = done.wait(timeout: .now() + 2) == .success
        hog.release()
        #expect(cameBack, "rowsNow waited more than 2 s with the cooperative threads taken (\(running) of \(hog.count) hogs running)")
        if cameBack, let rows = found.withLock({ $0 }) {
            #expect(Set(rows).isSubset(of: [0, 2]), "\(rows)")
        }
        #expect(cameBack || done.wait(timeout: .now() + 10) == .success)
        #expect(Self.eventually(index, "memo", finds: [0, 2]))
    }

    @Test func rowsNowComesBackWhenTheKeysCantBeWorkedOut() throws {
        let hog = Hog()
        let running = hog.occupy()
        let index = ClipboardFilter.Index(Self.rows, language: "en")
        let found = Locked<[Int]?>(initialState: nil)
        let done = Self.onThread {
            let rows = index.rowsNow("memo")
            found.withLock { $0 = rows }
        }
        let cameBack = done.wait(timeout: .now() + 2) == .success
        hog.release()
        #expect(cameBack, "rowsNow waited more than 2 s for keys never worked out (\(running) of \(hog.count) hogs running)")
        if cameBack, let rows = found.withLock({ $0 }) {
            #expect(Set(rows).isSubset(of: [0, 2]), "\(rows)")
        }
        #expect(cameBack || done.wait(timeout: .now() + 10) == .success)
        #expect(Self.eventually(index, "memo", finds: [0, 2]))
    }
}
