import Foundation
#if canImport(Glibc)
import Glibc
#endif

public enum TestScratch {
    public static func temporary(_ name: String) -> URL {
        remember(FileManager.default.temporaryDirectory.appendingPathComponent(name))
    }

    public static func temporary(_ name: String, isDirectory: Bool) -> URL {
        remember(FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: isDirectory))
    }

    private static func remember(_ url: URL) -> URL {
        let top = url.pathComponents.dropFirst(FileManager.default.temporaryDirectory.pathComponents.count).first
        Registry.shared.add(top.map { FileManager.default.temporaryDirectory.appendingPathComponent($0) } ?? url)
        return url
    }

    private final class Registry: @unchecked Sendable {
        static let shared = Registry()
        private let lock = NSLock()
        private var paths: [String] = []
        private var registered = false

        func add(_ url: URL) {
            lock.lock()
            defer { lock.unlock() }
            paths.append(url.path)
            if !registered {
                registered = true
                atexit { Registry.shared.removeAll() }
            }
        }

        private func removeAll() {
            lock.lock()
            let all = paths
            lock.unlock()
            for path in all { try? FileManager.default.removeItem(atPath: path) }
        }
    }
}
