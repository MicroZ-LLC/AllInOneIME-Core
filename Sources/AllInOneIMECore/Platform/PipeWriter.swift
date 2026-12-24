import Foundation
#if os(Windows)
import WinSDK
#endif

final class PipeWriter: @unchecked Sendable {
    static let maxWaiting = 256

    private struct State {
        var closed = false
        var broken = false
        var waiting = 0
    }

    private let queue = DispatchQueue(label: "com.allinoneime.pipe-writer")
    private let channel: PipeChannel
    private let state = Locked(initialState: State())

    init(_ handle: FileHandle) {
        channel = PipeChannel(handle, queue: queue)
    }

    @discardableResult
    func write(_ data: Data, failed: @escaping @Sendable () -> Void = {}) -> Bool {
        state.withLock { state in
            guard !state.closed else { return false }
            guard !state.broken else { return true }
            guard state.waiting < Self.maxWaiting else {
                state.broken = true
                channel.stop()
                queue.async(execute: failed)
                return true
            }
            state.waiting += 1
            channel.write(data) { [self] succeeded in
                let failing = self.state.withLock { state -> Bool in
                    state.waiting -= 1
                    guard !succeeded, !state.broken else { return false }
                    state.broken = true
                    return true
                }
                guard failing else { return }
                channel.stop()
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
        channel.stop()
    }
}

#if os(Windows)
private final class PipeChannel: @unchecked Sendable {
    private struct State {
        var stopped = false
        var closed = false
    }

    private let handle: FileHandle
    private let queue: DispatchQueue
    private let blockingWrites = DispatchQueue(label: "com.allinoneime.pipe-writer.blocking-writes")
    private let state = Locked(initialState: State())

    init(_ handle: FileHandle, queue: DispatchQueue) {
        self.handle = handle
        self.queue = queue
    }

    func write(_ data: Data, completed: @escaping @Sendable (_ succeeded: Bool) -> Void) {
        blockingWrites.async { [self] in
            let succeeded = writeUnlessStopped(data)
            queue.async { completed(succeeded) }
        }
    }

    func close() {
        blockingWrites.async { [self] in
            state.withLock { state in
                guard !state.closed else { return }
                state.closed = true
                try? handle.close()
            }
        }
    }

    func stop() {
        state.withLock { state in
            state.stopped = true
            if !state.closed { CancelIoEx(handle._handle, nil) }
        }
        close()
    }

    private func writeUnlessStopped(_ data: Data) -> Bool {
        guard !state.withLock({ $0.stopped || $0.closed }) else { return false }
        do {
            try handle.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }
}
#else
private final class PipeChannel: @unchecked Sendable {
    private let channel: DispatchIO
    private let queue: DispatchQueue

    init(_ handle: FileHandle, queue: DispatchQueue) {
        self.queue = queue
        channel = DispatchIO(type: .stream, fileDescriptor: handle.fileDescriptor, queue: queue,
                             cleanupHandler: { _ in try? handle.close() })
    }

    func write(_ data: Data, completed: @escaping @Sendable (_ succeeded: Bool) -> Void) {
        let bytes = data.withUnsafeBytes { DispatchData(bytes: $0) }
        channel.write(offset: 0, data: bytes, queue: queue) { done, _, error in
            if done { completed(error == 0) }
        }
    }

    func close() {
        channel.close()
    }

    func stop() {
        channel.close(flags: .stop)
    }
}
#endif
