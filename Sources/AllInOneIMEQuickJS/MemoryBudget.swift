import Foundation
internal import CQuickJS

final class MemoryBudget {
    let limit: Int
    private(set) var used = 0
    private var exceeded = false

    static let reserve = 256 << 10
    static let header = 16

    init(limit: Int) {
        self.limit = max(0, limit)
    }

    func newRuntime() -> OpaquePointer? {
        var functions = JSMallocFunctions(
            js_calloc: { opaque, count, size in
                guard count >= 0, size >= 0 else { return nil }
                let (total, overflow) = count.multipliedReportingOverflow(by: size)
                return overflow ? nil : MemoryBudget.of(opaque).allocate(total, zeroed: true)
            },
            js_malloc: { opaque, size in MemoryBudget.of(opaque).allocate(size, zeroed: false) },
            js_free: { opaque, block in
                if let block { MemoryBudget.of(opaque).release(block) }
            },
            js_realloc: { opaque, block, size in
                guard let block else { return MemoryBudget.of(opaque).allocate(size, zeroed: false) }
                return MemoryBudget.of(opaque).reallocate(block, to: size)
            },
            js_malloc_usable_size: { block in block.map(MemoryBudget.size(of:)) ?? 0 }
        )
        return JS_NewRuntime2(&functions, Unmanaged.passUnretained(self).toOpaque())
    }

    func reset() {
        exceeded = false
    }

    private static func of(_ opaque: UnsafeMutableRawPointer?) -> MemoryBudget {
        Unmanaged<MemoryBudget>.fromOpaque(opaque!).takeUnretainedValue()
    }

    private func allows(_ more: Int) -> Bool {
        if more <= 0 || more <= limit - used { return true }
        if exceeded { return more - Self.reserve <= limit - used }
        exceeded = true
        return false
    }

    private static func valid(_ size: Int) -> Bool {
        size >= 0 && size <= Int.max - header
    }

    private func allocate(_ size: Int, zeroed: Bool) -> UnsafeMutableRawPointer? {
        guard Self.valid(size), allows(size),
            let block = zeroed ? calloc(1, size + Self.header) : malloc(size + Self.header)
        else { return nil }
        block.storeBytes(of: size, as: Int.self)
        used += size
        return block + Self.header
    }

    private func reallocate(_ block: UnsafeMutableRawPointer, to size: Int) -> UnsafeMutableRawPointer? {
        let old = Self.size(of: block)
        guard Self.valid(size), allows(size - old),
            let moved = realloc(block - Self.header, size + Self.header)
        else { return nil }
        moved.storeBytes(of: size, as: Int.self)
        used += size - old
        return moved + Self.header
    }

    private func release(_ block: UnsafeMutableRawPointer) {
        used -= Self.size(of: block)
        free(block - Self.header)
    }

    private static func size(of block: UnsafeRawPointer) -> Int {
        (block - header).load(as: Int.self)
    }
}
