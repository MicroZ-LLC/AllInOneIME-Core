import Foundation

extension ICloudSync {
    private static let runReads = RunReads()

    private final class RunReads: @unchecked Sendable {
        let lock = NSLock()
        var files: [String: SystemFileOps.LinkTarget] = [:]
    }

    static func whileWriting<T>(_ url: URL, readFrom file: SystemFileOps.LinkTarget?, _ write: () throws -> T) rethrows -> T {
        guard let file else { return try write() }
        runReads.lock.withLock { runReads.files[url.path] = file }
        defer { runReads.lock.withLock { runReads.files[url.path] = nil } }
        return try write()
    }

    static func runRead(of url: URL) -> SystemFileOps.LinkTarget? {
        runReads.lock.withLock { runReads.files[url.path] }
    }
}
