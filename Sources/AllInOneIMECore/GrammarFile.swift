import AllInOneIMEText
import Foundation

enum GrammarFile {
    static let format = Array("Rime::Grammar/1.0".utf8)
    static let headerSize = 44
    static let mostMatchesOfALookup: UInt8 = 8
    private static let formatSize = 32
    private static let mostPasses = 64

    static func check(_ file: URL) async throws {
        let isCancelled = Locked(initialState: false)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                Thread.detachNewThread {
                    continuation.resume(with: Result { try checkNow(file) { isCancelled.withLock { $0 } } })
                }
            }
        } onCancel: {
            isCancelled.withLock { $0 = true }
        }
    }

    static func checkNow(_ file: URL, isCancelled: () -> Bool = { false }) throws {
        let data = try Data(contentsOf: file, options: .alwaysMapped)
        let count = try unitCount(header: data.prefix(headerSize))
        guard data.count == headerSize + count * 4 else { throw invalid }
        try data.withUnsafeBytes { raw in
            let trie = GrammarTrie(bytes: raw, start: headerSize, count: count)
            guard trie.staysInside else { throw invalid }
            guard try fewMatches(in: trie, isCancelled: isCancelled) else { throw invalid }
        }
    }

    private static let invalid = LanguagePackError.invalidContent("the model's file can't be read")

    private static func unitCount(header: Data) throws -> Int {
        let bytes = [UInt8](header)
        guard bytes.count == headerSize, bytes.starts(with: format), bytes[format.count..<formatSize].allSatisfy({ $0 == 0 })
        else { throw invalid }
        let count = word(bytes, at: 36)
        guard word(bytes, at: 40) == 4, count > 0, count % 256 == 0 else { throw invalid }
        return Int(count)
    }

    private static func word(_ bytes: [UInt8], at index: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(bytes[index + $1]) << (8 * UInt32($1)) }
    }

    private static func fewMatches(in trie: GrammarTrie, isCancelled: () -> Bool) throws -> Bool {
        var reached = [UInt8](repeating: 0, count: trie.count)
        return try reached.withUnsafeMutableBufferPointer { reached in
            reached[trie.children(of: 0)] = 1
            for _ in 0..<mostPasses {
                if isCancelled() { throw LanguagePackError.cancelled }
                switch trie.passMatchesOn(&reached, atMost: mostMatchesOfALookup) {
                case .settled: return true
                case .tooMany: return false
                case .changed: continue
                }
            }
            return false
        }
    }
}

struct GrammarTrie {
    enum Pass { case settled, changed, tooMany }

    let bytes: UnsafeRawBufferPointer
    let start: Int
    let count: Int

    private func unit(_ position: Int) -> UInt32 {
        UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: start + position * 4, as: UInt32.self))
    }

    private func isValue(_ unit: UInt32) -> Bool { unit >> 31 == 1 }

    func children(of position: Int) -> Int { children(of: position, unit(position)) }

    private func children(of position: Int, _ unit: UInt32) -> Int {
        position ^ Int((unit >> 10) << ((unit & (1 << 9)) >> 6))
    }

    var staysInside: Bool {
        for position in 0..<count {
            let unit = unit(position)
            if position != 0, isValue(unit) { continue }
            if children(of: position, unit) | 0xFF >= count { return false }
        }
        return true
    }

    func passMatchesOn(_ reached: inout UnsafeMutableBufferPointer<UInt8>, atMost limit: UInt8) -> Pass {
        var changed = false
        for position in 1..<count {
            let unit = unit(position)
            if isValue(unit) { continue }
            let label = Int(unit & 0xFF)
            let before = reached[position ^ label]
            guard label != 0, before != 0 else { continue }
            let matches = before + UInt8(truncatingIfNeeded: (unit >> 8) & 1)
            if matches > limit + 1 { return .tooMany }
            let next = children(of: position, unit)
            if reached[next] < matches {
                reached[next] = matches
                changed = true
            }
        }
        return changed ? .changed : .settled
    }
}
