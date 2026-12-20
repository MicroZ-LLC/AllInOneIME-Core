import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public final class ConversationLock: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptor: Int32

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    public static func take(_ url: URL) -> ConversationLock? {
        #if canImport(Darwin) || canImport(Glibc)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return ConversationLock(descriptor: -1) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
        return ConversationLock(descriptor: descriptor)
        #else
        return ConversationLock(descriptor: -1)
        #endif
    }

    public func release() {
        lock.withLock {
            guard descriptor >= 0 else { return }
            #if canImport(Darwin) || canImport(Glibc)
            close(descriptor)
            #endif
            descriptor = -1
        }
    }

    deinit { release() }

    static func prune(_ folder: URL, keeping: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "lock" && file.lastPathComponent != keeping.lastPathComponent {
            guard let held = take(file) else { continue }
            try? FileManager.default.removeItem(at: file)
            held.release()
        }
    }
}

final class ConversationLocks: @unchecked Sendable {
    private struct Entry {
        var lock: ConversationLock?
        var holders: Int
    }

    private let entries = Locked<[URL: Entry]>(initialState: [:])

    func hold(_ file: URL) -> Hold {
        entries.withLock { entries in
            if var entry = entries[file] {
                entry.holders += 1
                entries[file] = entry
            } else {
                entries[file] = Entry(lock: ConversationLock.take(file), holders: 1)
            }
        }
        return Hold { [weak self] in self?.end(file) }
    }

    private func end(_ file: URL) {
        let released = entries.withLock { entries -> ConversationLock? in
            guard var entry = entries[file] else { return nil }
            entry.holders -= 1
            guard entry.holders <= 0 else {
                entries[file] = entry
                return nil
            }
            entries[file] = nil
            return entry.lock
        }
        released?.release()
    }
}

final class Hold: @unchecked Sendable {
    private let ended = Locked(initialState: false)
    private let onEnd: @Sendable () -> Void

    init(_ onEnd: @escaping @Sendable () -> Void) {
        self.onEnd = onEnd
    }

    func end() {
        let first = ended.withLock { ended -> Bool in
            defer { ended = true }
            return !ended
        }
        if first { onEnd() }
    }
}

final class HeldLock: @unchecked Sendable {
    private let held = Locked<Hold?>(initialState: nil)

    func hold(_ hold: Hold?) {
        let before = held.withLock { held -> Hold? in
            defer { held = hold }
            return held
        }
        before?.end()
    }

    func release() { hold(nil) }
}
