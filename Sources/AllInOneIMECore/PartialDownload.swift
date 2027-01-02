import Crypto
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct PartialDownload {
    static let overlap: Int64 = 64 * 1024

    private let reader: FileHandle, writer: FileHandle
    private let size: Int64
    private var hasher = SHA256()
    private(set) var kept: Int64
    private(set) var start: Int64
    private(set) var position: Int64

    init(reader: FileHandle, writer: FileHandle, size: Int64, continues: Bool) throws {
        (self.reader, self.writer, self.size) = (reader, writer, size)
        kept = Int64(try writer.seekToEnd())
        start = continues ? max(0, kept - Self.overlap) : 0
        position = 0
        while position < start {
            let count = try Self.releasingEachPiece { [reader] in
                let piece = try reader.read(upToCount: Int(min(start - position, 1 << 20))) ?? Data()
                hasher.update(data: piece)
                return piece.count
            }
            guard count > 0 else { throw Self.unwritable }
            position += Int64(count)
        }
    }

    private static func releasingEachPiece(_ read: () throws -> Int) rethrows -> Int {
        #if canImport(Darwin)
        try autoreleasepool(invoking: read)
        #else
        try read()
        #endif
    }

    static var unwritable: LanguagePackError { .unpack("can't write the download") }

    static func canContinue(_ file: URL) -> Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber
        return (size?.int64Value ?? 0) > overlap
    }

    var received: Int64 { position - start }
    var isWhole: Bool { position == size }
    var share: Double { Double(max(position, kept)) / Double(size) }
    var sha256: String { hasher.finalize().map { String(format: "%02x", $0) }.joined() }

    func ask(_ request: inout URLRequest) {
        guard start > 0 else { return }
        request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    }

    mutating func accept(_ response: HTTPURLResponse?, named name: String) throws {
        let status = response?.statusCode ?? 0
        switch status {
        case 200: if start > 0 { try startOver() }
        case 206 where start > 0:
            guard response?.value(forHTTPHeaderField: "Content-Range") == "bytes \(start)-\(size - 1)/\(size)" else {
                throw DownloadNotContinued()
            }
        default:
            let refused = LanguagePackError.http(status: status, file: name)
            throw start > 0 ? DownloadNotContinued(cause: refused) : refused
        }
    }

    mutating func add(_ data: Data, named name: String) throws {
        guard position + Int64(data.count) <= size else { throw LanguagePackError.tooLarge(name) }
        let known = Int(max(0, min(kept - position, Int64(data.count))))
        if known == 0 {
            try write(data)
        } else if try reader.read(upToCount: known) == data.prefix(known) {
            try write(data.dropFirst(known))
        } else if start > 0 {
            throw DownloadNotContinued()
        } else {
            try writer.truncate(atOffset: UInt64(position))
            kept = position
            try write(data)
        }
        hasher.update(data: data)
        position += Int64(data.count)
    }

    func close() {
        try? reader.close()
        try? writer.close()
    }

    private func write(_ data: Data) throws {
        guard !data.isEmpty else { return }
        do { try writer.write(contentsOf: data) } catch { throw Self.unwritable }
    }

    private mutating func startOver() throws {
        try reader.seek(toOffset: 0)
        (hasher, start, position) = (SHA256(), 0, 0)
    }
}
