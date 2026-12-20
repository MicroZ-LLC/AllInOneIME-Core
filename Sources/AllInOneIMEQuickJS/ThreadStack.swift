#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif os(Windows)
import WinSDK
#endif
#if !canImport(Darwin) && !os(Windows)
internal import CQuickJS
#endif

struct ThreadStack {
    let left: Int?
    let floor: UInt

    static let margin = 64 << 10

    static func current() -> ThreadStack {
        let here = here()
        guard let bottom = bottom(), here > bottom else { return ThreadStack(left: nil, floor: 0) }
        return ThreadStack(left: Int(here - bottom), floor: bottom + UInt(margin))
    }

    var scriptLimit: Int {
        guard let left else { return 256 << 10 }
        return max(16 << 10, min(1 << 20, left / 2))
    }

    @inline(never)
    static func here() -> UInt {
        var marker: UInt8 = 0
        return withUnsafeMutablePointer(to: &marker) { UInt(bitPattern: $0) }
    }

    private static func bottom() -> UInt? {
        #if canImport(Darwin)
        let thread = pthread_self()
        return UInt(bitPattern: pthread_get_stackaddr_np(thread)) - UInt(pthread_get_stacksize_np(thread))
        #elseif os(Windows)
        var low: ULONG_PTR = 0, high: ULONG_PTR = 0
        GetCurrentThreadStackLimits(&low, &high)
        return UInt(low)
        #elseif canImport(Glibc) || canImport(Musl) || canImport(Android)
        var address: UnsafeMutableRawPointer?
        var size = 0
        guard QJS_ThreadStack(&address, &size) == 0, let address else { return nil }
        return UInt(bitPattern: address)
        #else
        return nil
        #endif
    }
}
