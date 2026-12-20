import Foundation

final class InputFeeder: @unchecked Sendable {
    private static let chunk = 4096
    private let lock = NSLock()
    private let handle: FileHandle
    private var data: Data
    private var offset = 0
    private var done = false
    private let argv: [String]

    private static let registry = RunRegistry()
    static func live(argvContaining token: String) -> Int { registry.count(argvContaining: token) }

    init(_ handle: FileHandle, text: String?, argv: [String] = []) {
        self.handle = handle
        self.argv = argv
        data = Data((text ?? "").utf8)
        Self.registry.add(self, argv: argv)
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
        Self.registry.remove(self)
        handle.writeabilityHandler = nil
        data = Data()
        let handle = handle
        DispatchQueue.global().async { try? handle.close() }
    }
}

final class RunRegistry: @unchecked Sendable {
    private let runs = Locked(initialState: [ObjectIdentifier: [String]]())

    func add(_ run: AnyObject, argv: [String]) {
        runs.withLock { $0[ObjectIdentifier(run)] = argv }
    }

    func remove(_ run: AnyObject) {
        runs.withLock { $0[ObjectIdentifier(run)] = nil }
    }

    func count(argvContaining token: String) -> Int {
        runs.withLock { $0.values.filter { $0.contains { $0.contains(token) } }.count }
    }
}

extension FileHandle {
    func drainAndDrop() {
        readabilityHandler = { [self] handle in
            repeat {
                if handle.availableData.isEmpty {
                    readabilityHandler = nil
                    DispatchQueue.global().async { try? handle.close() }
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
