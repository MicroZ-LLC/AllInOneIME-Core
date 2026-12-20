import Foundation

extension KeySync {
    final class ChangedHere: @unchecked Sendable {
        enum Written: Equatable { case skipped, written, madeAgain }

        private let condition = NSCondition()
        private var count = 0
        private var changed: [String: Int] = [:]
        private var inFlight: [String: Int] = [:]
        private var writing: Set<String> = []
        private var redo: [String: [@Sendable () -> Void]] = [:]

        func now() -> Int { locked { count } }

        func change<Result>(_ account: String, made: (Result) -> Bool, _ change: @escaping @Sendable () -> Result) -> Result {
            locked {
                count += 1
                changed[account] = count
                inFlight[account, default: 0] += 1
            }
            let result = change()
            locked {
                count += 1
                changed[account] = count
                inFlight[account] = inFlight[account].flatMap { $0 > 1 ? $0 - 1 : nil }
                if writing.contains(account), made(result) { redo[account, default: []].append { _ = change() } }
                condition.broadcast()
            }
            return result
        }

        func write(_ account: String, since: Int, unless stop: () -> Bool, _ writes: () throws -> Void) throws -> Written {
            guard !stop() else { return .skipped }
            let held = locked { () -> Bool in
                guard inFlight[account] == nil, !writing.contains(account), changed[account].map({ $0 <= since }) ?? true else {
                    return false
                }
                writing.insert(account)
                return true
            }
            guard held else { return .skipped }
            do {
                try writes()
            } catch {
                _ = letGo(account)
                throw error
            }
            return letGo(account) ? .madeAgain : .written
        }

        private func letGo(_ account: String) -> Bool {
            var madeAgain = false
            while true {
                condition.lock()
                // swiftlint:disable:next blocking_call - the thread that moves keys (the sync queue; the self-test's), never one that saves
                while inFlight[account] != nil { condition.wait() }
                guard let changes = redo.removeValue(forKey: account), !changes.isEmpty else {
                    writing.remove(account)
                    condition.unlock()
                    return madeAgain
                }
                condition.unlock()
                for change in changes { change() }
                madeAgain = true
            }
        }

        private func locked<R>(_ body: () throws -> R) rethrows -> R {
            condition.lock()
            defer { condition.unlock() }
            return try body()
        }
    }
}
