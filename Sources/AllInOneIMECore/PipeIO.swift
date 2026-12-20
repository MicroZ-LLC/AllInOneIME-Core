import Foundation

final class InputFeeder: @unchecked Sendable {
    private static let chunk = 4096
    private let lock = NSLock()
    private let handle: FileHandle
    private var data: Data
    private var offset = 0
    private var done = false

    init(_ handle: FileHandle, text: String?) {
        self.handle = handle
        data = Data((text ?? "").utf8)
        if data.isEmpty {
            close()
        } else {
            handle.writeabilityHandler = { [self] _ in feed() }
        }
    }

    func cancel() {
        lock.lock()
        close()
        lock.unlock()
    }

    private func feed() {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return }
        let end = min(offset + Self.chunk, data.count)
        do {
            try handle.write(contentsOf: data[offset..<end])
        } catch {
            return close()
        }
        offset = end
        if offset >= data.count { close() }
    }

    private func close() {
        guard !done else { return }
        done = true
        handle.writeabilityHandler = nil
        data = Data()
        try? handle.close()
    }
}

extension FileHandle {
    func drainAndDrop() {
        readabilityHandler = { [self] handle in
            repeat {
                if handle.availableData.isEmpty {
                    readabilityHandler = nil
                    try? close()
                    return
                }
            } while handle.hasMoreToRead
        }
    }

    var hasMoreToRead: Bool {
        #if canImport(Glibc) || canImport(Musl)
        var pipe = pollfd(fd: fileDescriptor, events: Int16(POLLIN), revents: 0)
        return poll(&pipe, 1, 0) > 0
        #else
        return false
        #endif
    }
}
