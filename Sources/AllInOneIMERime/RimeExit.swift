import AllInOneIMECore
import Foundation
#if os(Windows)
import WinSDK
#endif

extension RimeService {
    static let endsAtExit: Void = { _ = atexit { RimeService.endAtExit() } }()

    public static var exitWaitLimit: TimeInterval? {
        get { exitWaitLock.withLock { exitWait } }
        set { exitWaitLock.withLock { exitWait = newValue } }
    }
    private static let exitWaitLock = NSLock()
    private nonisolated(unsafe) static var exitWait: TimeInterval?

    private enum ExitState { case running, ending, ended, timedOut }
    private static let exitState = Locked(initialState: ExitState.running)

    private static let deploymentThreadKey = "AllInOneIME.rimeDeploymentThread"

    static func markDeploymentThread() {
        Thread.current.threadDictionary[deploymentThreadKey] = true
    }

    public static func shutDownBeforeExit() {
        shutDown(exitOnTimeout: false)
    }

    public static var endedBeforeExit: Bool { exitState.withLock { $0 == .ended } }

    private static func endAtExit() {
        guard !otherThreadsAreGone else {
            switch exitState.withLockIfFree({ $0 }) {
            case .running?, .ended?: return
            case .ending?, .timedOut?, nil: _exit(0)
            }
        }
        switch exitState.withLock({ $0 }) {
        case .ended: return
        case .timedOut, .ending: _exit(0)
        case .running: shutDown(exitOnTimeout: true)
        }
    }

    private static var otherThreadsAreGone: Bool {
        #if os(Windows)
        guard let system = "ntdll.dll".withCString(encodedAs: UTF16.self, { GetModuleHandleW($0) }),
            let found = GetProcAddress(system, "RtlDllShutdownInProgress")
        else { return false }
        typealias Question = @convention(c) () -> UInt8
        return unsafeBitCast(found, to: Question.self)() != 0
        #else
        return false
        #endif
    }

    private static func shutDown(exitOnTimeout: Bool) {
        let claimed = exitState.withLock { state -> Bool in
            guard state == .running else { return false }
            state = .ending
            return true
        }
        guard claimed else { return }
        let service = shared
        guard Thread.current.threadDictionary[deploymentThreadKey] == nil else {
            exitState.withLock { $0 = .ended }
            return log.error("exit called on librime's deployment thread: librime not ended first")
        }
        service.beginShutdown()
        let began = Date()
        let deadline = exitWaitLimit.map { began.addingTimeInterval($0) }
        if let deadline {
            guard service.startLock.lock(before: deadline) else {
                return finishTimedOut("a start under way", since: began, exitOnTimeout: exitOnTimeout)
            }
        } else {
            service.startLock.lock()
        }
        defer { service.startLock.unlock() }
        guard service.isStarted else {
            exitState.withLock { $0 = .ended }
            return
        }
        while service.isSyncing {
            if let deadline, Date() >= deadline {
                return finishTimedOut("the learned words' sync", since: began, exitOnTimeout: exitOnTimeout)
            }
            Thread.sleep(forTimeInterval: 0.01)  // swiftlint:disable:this blocking_call (quit worker or non-app exit)
        }
        while service.sessionCalls > 0 {
            if let deadline, Date() >= deadline {
                return finishTimedOut("a session's call", since: began, exitOnTimeout: exitOnTimeout)
            }
            Thread.sleep(forTimeInterval: 0.001)  // swiftlint:disable:this blocking_call (quit worker or non-app exit)
        }
        if let deadline {
            let ended = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                finalize(since: began)
                ended.signal()
            }
            // swiftlint:disable:next blocking_call (quit worker or non-app exit; until the deadline)
            guard ended.wait(timeout: .now() + max(0, deadline.timeIntervalSinceNow)) == .success else {
                return finishTimedOut("librime shutdown", since: began, exitOnTimeout: exitOnTimeout)
            }
        } else {
            finalize(since: began)
        }
        exitState.withLock { $0 = .ended }
    }

    private static func finalize(since began: Date) {
        shared.waitForSessionCreation()
        trail.step("exit: join deployment, finalize")
        let api = shared.api
        api.pointee.join_maintenance_thread()
        api.pointee.finalize()
        log.notice(String(format: "librime ended at exit after waiting %.2f s for its deployment", Date().timeIntervalSince(began)))
        trail.step("ended at exit")
        trail.flush()
    }

    private static func finishTimedOut(_ waitedFor: String, since began: Date, exitOnTimeout: Bool) {
        exitState.withLock { $0 = .timedOut }
        log.error(
            String(
                format: "exit: %@ still running after %.2f s: ended without librime ended first", waitedFor,
                Date().timeIntervalSince(began)))
        if exitOnTimeout { _exit(0) }
    }
}
