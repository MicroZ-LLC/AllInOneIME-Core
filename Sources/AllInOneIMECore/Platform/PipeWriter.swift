import Foundation

final class PipeWriter: @unchecked Sendable {
    static let maxWaiting = 256

    private struct State {
        var closed = false
        var broken = false
        var waiting = 0
    }

    private let queue = DispatchQueue(label: "com.allinoneime.pipe-writer")
    private let channel: DispatchIO
    private let state = Locked(initialState: State())

    init(_ handle: FileHandle) {
        channel = DispatchIO(type: .stream, fileDescriptor: handle.fileDescriptor, queue: queue,
                             cleanupHandler: { _ in try? handle.close() })
    }

    @discardableResult
    func write(_ data: Data, failed: @escaping @Sendable () -> Void = {}) -> Bool {
        state.withLock { state in
            guard !state.closed else { return false }
            guard !state.broken else { return true }
            guard state.waiting < Self.maxWaiting else {
                state.broken = true
                channel.close(flags: .stop)
                queue.async(execute: failed)
                return true
            }
            state.waiting += 1
            let bytes = data.withUnsafeBytes { DispatchData(bytes: $0) }
            channel.write(offset: 0, data: bytes, queue: queue) { [self] done, _, error in
                guard done else { return }
                let failing = self.state.withLock { state -> Bool in
                    state.waiting -= 1
                    guard error != 0, !state.broken else { return false }
                    state.broken = true
                    return true
                }
                guard failing else { return }
                channel.close(flags: .stop)
                failed()
            }
            return true
        }
    }

    func close() {
        let first = state.withLock { state in
            defer { state.closed = true }
            return !state.closed
        }
        if first { channel.close() }
    }

    func stop() {
        state.withLock { ($0.closed, $0.broken) = (true, true) }
        channel.close(flags: .stop)
    }
}
