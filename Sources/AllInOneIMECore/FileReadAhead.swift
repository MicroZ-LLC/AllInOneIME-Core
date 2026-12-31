import Foundation

public final class FileReadAhead: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "file-read-ahead", qos: .utility)
    private let chunkBytes: Int
    private let onChunk: @Sendable (Int) -> Void
    private var wanted: URL?
    private var run = 0

    public init(chunkBytes: Int = 1 << 20, onChunk: @escaping @Sendable (Int) -> Void = { _ in }) {
        self.chunkBytes = chunkBytes
        self.onChunk = onChunk
    }

    public func follow(_ file: URL?) {
        lock.lock()
        defer { lock.unlock() }
        guard file != wanted else { return }
        wanted = file
        run += 1
        guard let file else { return }
        let this = run
        queue.async { self.read(file, run: this) }
    }

    func waitUntilIdle(_ done: @escaping @Sendable () -> Void) {
        queue.async(execute: done)
    }

    private func isCurrent(_ this: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return this == run
    }

    private func read(_ file: URL, run this: Int) {
        guard let stream = InputStream(url: file) else { return }
        stream.open()
        defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: chunkBytes)
        while isCurrent(this), FileManager.default.fileExists(atPath: file.path) {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return }
            onChunk(count)
        }
    }
}
