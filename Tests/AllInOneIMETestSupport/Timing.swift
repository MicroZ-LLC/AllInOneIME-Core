import Foundation
#if canImport(WinSDK)
import WinSDK
#endif

public enum Timing {
    public static let longSleep = 300
    public static let wellBeforeLongSleep: TimeInterval = 150

    public static func cpuTime(_ body: () throws -> Void) rethrows -> Duration {
        let start = threadCPUNanoseconds()
        try body()
        return .nanoseconds(Int64(threadCPUNanoseconds() - start))
    }

    public static func threadCPUNanoseconds() -> UInt64 {
        #if canImport(Darwin)
        return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        #elseif os(Windows)
        var (created, exited, kernel, user) = (FILETIME(), FILETIME(), FILETIME(), FILETIME())
        _ = GetThreadTimes(GetCurrentThread(), &created, &exited, &kernel, &user)
        return [kernel, user].reduce(0) { $0 + (UInt64($1.dwHighDateTime) << 32 | UInt64($1.dwLowDateTime)) * 100 }
        #else
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return UInt64(time.tv_sec) * 1_000_000_000 + UInt64(time.tv_nsec)
        #endif
    }

    public static func threadRunQueueNanoseconds() -> UInt64? {
        #if os(Linux)
        guard let stat = try? String(contentsOfFile: "/proc/thread-self/schedstat", encoding: .utf8) else { return nil }
        let fields = stat.split(separator: " ")
        return fields.count >= 2 ? UInt64(fields[1]) : nil
        #else
        return nil
        #endif
    }

    public static func cpuSeconds<T>(_ body: () throws -> T) rethrows -> (value: T, seconds: Double) {
        var value: T?
        let time = try cpuTime { value = try body() }
        return (value!, Double(time.components.seconds) + Double(time.components.attoseconds) / 1e18)
    }

    public static func eventually(within timeout: TimeInterval = 60, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }
}
