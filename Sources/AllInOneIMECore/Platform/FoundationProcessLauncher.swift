#if os(macOS) || os(Linux) || os(Windows)
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct FoundationProcessLauncher: ProcessLauncher {
    public init() {}

    public var canLaunch: Bool { true }
    public var environment: [String: String] { ProcessInfo.processInfo.environment }
    public var loginEnvironment: [String: String] { ProcessInfo.processInfo.environment }
    public func isRunnable(_ program: URL) -> Bool { true }

    public func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
        #if canImport(Glibc) || canImport(Musl)
        for _ in 0..<4 {
            if let started = try? Self.unblocked({ try start(spec) }) { return started }
            guard FileManager.default.isExecutableFile(atPath: spec.executable.path) else { break }
            Thread.sleep(forTimeInterval: 0.005)
        }
        return try Self.unblocked { try start(spec) }
        #else
        return try start(spec)
        #endif
    }

    #if canImport(Glibc) || canImport(Musl)
    private static func unblocked<T: Sendable>(_ body: @escaping () throws -> T) throws -> T {
        nonisolated(unsafe) let body = body
        let outcome = Locked<Result<T, Error>>(initialState: .failure(CocoaError(.fileNoSuchFile)))
        let finished = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            var none = sigset_t()
            sigemptyset(&none)
            pthread_sigmask(SIG_SETMASK, &none, nil)
            outcome.withLock { $0 = Result { try body() } }
            finished.signal()
        }
        // swiftlint:disable:next blocking_call - the thread that starts the program, never main
        finished.wait()
        return try outcome.withLock { $0 }.get()
    }
    #endif

    private func start(_ spec: LaunchSpec) throws -> FoundationProcess {
        let process = Process()
        process.executableURL = spec.executable
        process.arguments = spec.arguments
        if let environment = spec.environment { process.environment = environment }
        if let directory = spec.directory { process.currentDirectoryURL = directory }
        if let io = Self.handle(spec.standardInput) { process.standardInput = io }
        #if canImport(Darwin)
        if case let .pipe(pipe) = spec.standardInput { _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) }
        #elseif canImport(Glibc) || canImport(Musl)
        if case .pipe = spec.standardInput { _ = Self.ignoresSIGPIPE }
        #endif
        if let io = Self.handle(spec.standardOutput) { process.standardOutput = io }
        if let io = Self.handle(spec.standardError) { process.standardError = io }
        #if canImport(Glibc) || canImport(Musl)
        let child = FoundationProcess(process, onExit: spec.onExit)
        try child.start()
        if case let .pipe(pipe) = spec.standardInput { try? pipe.fileHandleForReading.close() }
        if case let .pipe(pipe) = spec.standardOutput { try? pipe.fileHandleForWriting.close() }
        if case let .pipe(pipe) = spec.standardError { try? pipe.fileHandleForWriting.close() }
        #else
        let child = FoundationProcess(process)
        if let onExit = spec.onExit { process.terminationHandler = { _ in onExit(child) } }
        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            throw error
        }
        #endif
        return child
    }

    #if canImport(Glibc) || canImport(Musl)
    private static let ignoresSIGPIPE: Void = { _ = signal(SIGPIPE, SIG_IGN) }()
    #endif

    private static func handle(_ io: ProcessIO) -> Any? {
        switch io {
        case .inherit: return nil
        case .null: return FileHandle.nullDevice
        case let .pipe(pipe): return pipe
        case let .file(handle): return handle
        }
    }
}

final class FoundationProcess: LaunchedProcess, @unchecked Sendable {
    let process: Process

    #if canImport(Glibc) || canImport(Musl)
    private let onExit: Locked<((any LaunchedProcess) -> Void)?>

    init(_ process: Process, onExit: ((any LaunchedProcess) -> Void)? = nil) {
        self.process = process
        self.onExit = Locked(initialState: onExit)
        ending.enter()
    }
    #else
    init(_ process: Process) { self.process = process }
    #endif

    var processIdentifier: Int32 { process.processIdentifier }
    #if canImport(Glibc) || canImport(Musl)
    var isRunning: Bool { status.withLock { $0 == nil } && process.isRunning }
    var terminationStatus: Int32 { status.withLock { $0 } ?? process.terminationStatus }
    // swiftlint:disable:next blocking_call - the caller's own thread waits, as with Process.waitUntilExit (never main)
    func waitUntilExit() { ending.wait() }

    private let status = Locked<Int32?>(initialState: nil)
    private let ending = DispatchGroup()

    private static let watched = Locked(initialState: [Int32: ObjectIdentifier]())
    private static let pidfdOpen: (@convention(c) (pid_t, UInt32) -> Int32)? = dlsym(nil, "pidfd_open").map {
        unsafeBitCast($0, to: (@convention(c) (pid_t, UInt32) -> Int32).self)
    }
    #if canImport(Glibc)
    private static let pidfdType = idtype_t(rawValue: 3)
    #else
    private static let pidfdType = idtype_t(3)
    #endif
    private var exitHandle: Int32 = -1

    func start() throws {
        process.terminationHandler = { [self] process in
            ended(nil)
            process.terminationHandler = nil
            // swiftlint:disable:next blocking_call - a thread of its own, never main; returns at once (above)
            Thread.detachNewThread { process.waitUntilExit() }
        }
        do {
            try Self.watched.withLock { watched in
                try process.run()
                watched[process.processIdentifier] = ObjectIdentifier(self)
                exitHandle = Self.pidfdOpen?(process.processIdentifier, 0) ?? -1
            }
        } catch {
            process.terminationHandler = nil
            ending.leave()
            throw error
        }
        watchExit()
    }

    private func watchExit() {
        let pid = process.processIdentifier
        let id = id_t(pid)
        let handle = exitHandle
        Thread.detachNewThread { [self] in
            var all = sigset_t()
            sigfillset(&all)
            pthread_sigmask(SIG_SETMASK, &all, nil)
            defer { if handle >= 0 { close(handle) } }
            guard Self.watched.withLock({ $0[pid] == ObjectIdentifier(self) }) else { return }
            var info = siginfo_t()
            var result: Int32
            repeat {
                result =
                    handle >= 0
                    ? waitid(Self.pidfdType, id_t(handle), &info, WEXITED | WNOWAIT)
                    : waitid(P_PID, id, &info, WEXITED | WNOWAIT)
            } while result == -1 && errno == EINTR
            let own = Self.watched.withLock { watched -> Bool in
                guard watched[pid] == ObjectIdentifier(self) else { return false }
                watched[pid] = nil
                return true
            }
            if result == 0, own { ended(childStatus(info)) }
        }
    }

    func ended(_ told: Int32?) {
        let first = status.withLock { stored -> Bool in
            guard stored == nil else { return false }
            stored = told ?? process.terminationStatus
            return true
        }
        guard first else { return }
        ending.leave()
        let notify = onExit.withLock { handler -> ((any LaunchedProcess) -> Void)? in
            defer { handler = nil }
            return handler
        }
        notify?(self)
    }
    #else
    var isRunning: Bool { process.isRunning }
    var terminationStatus: Int32 { process.terminationStatus }
    func waitUntilExit() { process.waitUntilExit() }
    #endif

    #if os(Windows)
    var treeIsRunning: Bool { process.isRunning }
    func terminate() -> Bool { end() }
    func kill() -> Bool { end() }

    private func end() -> Bool {
        guard process.isRunning else { return false }
        process.terminate()
        return true
    }
    #else
    var treeIsRunning: Bool { groupIsRunning(process.processIdentifier) }
    func terminate() -> Bool { signalTree(process.processIdentifier, SIGTERM) }
    func kill() -> Bool { signalTree(process.processIdentifier, SIGKILL) }
    #endif
}

#if !os(Windows)
private func groupIsRunning(_ pid: Int32) -> Bool {
    guard pid > 0, kill(-pid, 0) == 0 else { return false }
    #if canImport(Glibc) || canImport(Musl)
    return groupHasLiving(pid)
    #else
    return true
    #endif
}

#if canImport(Glibc) || canImport(Musl)
private func childStatus(_ info: siginfo_t) -> Int32 {
    #if canImport(Glibc)
    return info._sifields._sigchld.si_status
    #else
    let offset = MemoryLayout<Int>.size == 8 ? 24 : 20
    return withUnsafeBytes(of: info) { $0.loadUnaligned(fromByteOffset: offset, as: Int32.self) }
    #endif
}

private func stateAndGroup(_ pid: Int32) -> (state: Substring, group: Int32)? {
    let file = open("/proc/\(pid)/stat", O_RDONLY | O_CLOEXEC)
    guard file >= 0 else { return nil }
    defer { close(file) }
    var bytes = [UInt8](repeating: 0, count: 512)
    let count = read(file, &bytes, bytes.count)
    guard count > 0 else { return nil }
    let text = String(decoding: bytes[..<count], as: UTF8.self)
    guard let name = text.lastIndex(of: ")") else { return nil }
    let fields = text[text.index(after: name)...].split(separator: " ")
    guard fields.count >= 3, let group = Int32(fields[2]) else { return nil }
    return (fields[0], group)
}

private func groupHasLiving(_ group: Int32) -> Bool {
    func lives(_ pid: Int32) -> Bool {
        guard let process = stateAndGroup(pid) else { return false }
        return process.group == group && process.state != "Z" && process.state != "X"
    }
    if lives(group) { return true }
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: "/proc") else { return true }
    return names.contains { name in Int32(name).map(lives) ?? false }
}
#endif

private func signalTree(_ pid: Int32, _ number: Int32) -> Bool {
    guard pid > 0 else { return false }
    let group = kill(-pid, number) == 0
    let own = getpgid(pid)
    return (own >= 0 && own != pid && kill(pid, number) == 0) || group
}
#endif
#endif
