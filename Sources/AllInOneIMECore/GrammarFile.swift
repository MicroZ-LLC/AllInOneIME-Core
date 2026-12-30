import Foundation

enum GrammarFile {
    static let format = Array("Rime::Grammar/1.0".utf8)
    static let headerSize = 44
    private static let formatSize = 32
    private static let unitsPerRead = 1 << 20

    static func check(_ file: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Thread.detachNewThread { continuation.resume(with: Result { try checkNow(file) }) }
        }
    }

    static func checkNow(_ file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let units = try unitCount(header: try handle.read(upToCount: headerSize) ?? Data())
        guard RecordedSize.of(file) == Int64(headerSize) + Int64(units) * 4 else { throw invalid }
        var position: UInt32 = 0
        while position < units {
            let wanted = min(Int(units - position), unitsPerRead) * 4
            guard let block = try handle.read(upToCount: wanted), block.count == wanted else { throw invalid }
            guard staysInside(block, from: position, units: units) else { throw invalid }
            position += UInt32(wanted / 4)
        }
    }

    private static let invalid = LanguagePackError.invalidContent("the model's file can't be read")

    private static func unitCount(header: Data) throws -> UInt32 {
        let bytes = [UInt8](header)
        guard bytes.count == headerSize, bytes.starts(with: format), bytes[format.count..<formatSize].allSatisfy({ $0 == 0 })
        else { throw invalid }
        let count = word(bytes, at: 36)
        guard word(bytes, at: 40) == 4, count > 0, count % 256 == 0 else { throw invalid }
        return count
    }

    private static func word(_ bytes: [UInt8], at index: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(bytes[index + $1]) << (8 * UInt32($1)) }
    }

    private static func staysInside(_ block: Data, from start: UInt32, units: UInt32) -> Bool {
        block.withUnsafeBytes { raw in
            for index in 0..<(raw.count / 4) {
                let unit = UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self))
                let position = start + UInt32(index)
                let isValue = unit >> 31 == 1
                if isValue && position != 0 { continue }
                let offset = (unit >> 10) << ((unit & (1 << 9)) >> 6)
                if (position ^ offset) | 0xFF >= units { return false }
            }
            return true
        }
    }
}
