import Foundation

/// The one way to parse JSON that comes from outside the process: a file (config.json, an extension's or a plugin's
/// manifest, iCloud sync's files), the network (an AI provider's answer, an update's index), a script's output or a
/// header it wrote, the pasteboard, the Wire. Bytes nested deeper than `maximumDepth` are refused as invalid JSON before
/// anything recursive sees them: Foundation's `JSONSerialization` recurses once per level and overflows a worker
/// thread's 512 KB stack near 500 levels of objects (before its own limit), and a recursive `Decodable` (a JSON value
/// kept as it is, `AIConfig.JSONValue`) near 250 levels of arrays; a crash there takes the user's keyboard down. No file
/// the product writes, nor any answer it reads, comes near the limit. A refused text is treated where it is read as
/// any invalid JSON is: unreadable, never written over.
public enum OutsideJSON {
    /// The deepest nesting of objects and arrays taken (a value at the top level is at depth 1).
    public static let maximumDepth = 64

    /// `JSONSerialization.jsonObject(with:options:)`, after `isShallow`: what doesn't pass it throws as invalid JSON does.
    /// `limit` past `maximumDepth` only where the product wraps a value it read at that depth in containers of its own
    /// (iCloud sync's entries, `ICloudSync.RemoteSettings.parse`): never far from it.
    public static func object(with data: Data, options: JSONSerialization.ReadingOptions = [], limit: Int = maximumDepth) throws -> Any {
        guard isShallow(data, limit: limit) else { throw tooDeep }
        return try JSONSerialization.jsonObject(with: data, options: options)
    }

    /// `decoder.decode(type, from: data)`, after `isShallow`: what doesn't pass it throws `DecodingError.dataCorrupted`.
    public static func decode<T: Decodable>(_ type: T.Type, from data: Data, decoder: JSONDecoder = JSONDecoder()) throws -> T {
        guard isShallow(data) else { throw tooDeep }
        return try decoder.decode(type, from: data)
    }

    static var tooDeep: DecodingError {
        DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The JSON is nested deeper than \(maximumDepth) levels."))
    }

    /// Whether `data` nests objects and arrays at most `limit` deep: one pass over its code units (UTF-32's, then
    /// UTF-16's, as the readers tell them, `utf32Units` and `utf16Units`; else the bytes), the brackets inside strings
    /// (and escaped quotes) not counted. Says nothing else of whether it is valid JSON: the parser after it does.
    public static func isShallow(_ data: Data, limit: Int = maximumDepth) -> Bool {
        if let units = utf32Units(of: data) { return isShallow(units, limit: limit) }
        if let units = utf16Units(of: data) { return isShallow(units, limit: limit) }
        return data.withUnsafeBytes { isShallow($0, limit: limit) }
    }

    /// `isShallow` of code units. JSON's syntax is ASCII, one unit in UTF-8, UTF-16 and UTF-32, and no unit of another
    /// character is one of it: a UTF-8 byte of one is 0x80 or more, and a UTF-16 or UTF-32 unit is read whole (丢,
    /// U+4E22, holds a byte 22, a quote, but isn't one).
    static func isShallow<Units: Sequence>(_ units: Units, limit: Int) -> Bool where Units.Element: FixedWidthInteger {
        var depth = 0, inString = false, escaped = false
        for unit in units {
            let byte = UInt8(exactly: unit) ?? .max  // a UTF-16 or UTF-32 unit past ASCII: no syntax
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""): inString = true
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
                if depth > limit { return false }
            case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
            default: continue
            }
        }
        return true
    }

    /// `data`'s UTF-16 code units when it is UTF-16 as the config loader tells it (Windows' Notepad saves it; the config
    /// patcher's `JSONFileText.text` reads it so too): by its byte order mark (FE FF big-endian, FF FE little-endian, but
    /// not FF FE 00 00, UTF-32's), or without one by which of the first two bytes is a NUL (JSON text starts with an ASCII
    /// character). The mark isn't one of them, nor an odd last byte. Nil for anything else (UTF-8). UTF-32 LE without a
    /// mark (xx 00 00 00) it takes for UTF-16 LE: `isShallow` tells UTF-32 first (`utf32Units`).
    package static func utf16Units(of data: Data) -> [UInt16]? {
        let head = Array(data.prefix(4))
        let marked = head.starts(with: [0xFE, 0xFF]) || head.starts(with: [0xFF, 0xFE]) && !head.starts(with: [0xFF, 0xFE, 0, 0])
        guard marked || head.count >= 2 && (head[0] == 0) != (head[1] == 0) else { return nil }
        let bigEndian = marked ? head[0] == 0xFE : head[0] == 0
        let body = Array(data.dropFirst(marked ? 2 : 0))
        return stride(from: 0, to: body.count - 1, by: 2).map { i in
            bigEndian ? UInt16(body[i]) << 8 | UInt16(body[i + 1]) : UInt16(body[i + 1]) << 8 | UInt16(body[i])
        }
    }

    /// `data`'s UTF-32 code units when it is UTF-32 as Foundation's readers tell it: by its byte order mark (00 00 FE FF
    /// big-endian, FF FE 00 00 little-endian: only Linux's `JSONSerialization` reads that one, the others take it for
    /// UTF-16 LE's mark and refuse the text), or without one by the NULs of its first four bytes (00 00 00 xx
    /// big-endian, xx 00 00 00 little-endian: JSON text starts with an ASCII character). The mark isn't one of them, nor
    /// the bytes after the last whole unit. Nil for anything else.
    package static func utf32Units(of data: Data) -> [UInt32]? {
        let head = Array(data.prefix(4))
        guard head.count == 4 else { return nil }
        let marked = head == [0, 0, 0xFE, 0xFF] || head == [0xFF, 0xFE, 0, 0]
        guard marked || head[1] == 0 && head[2] == 0 && (head[0] == 0 || head[3] == 0) else { return nil }
        let bigEndian = head[0] == 0
        let body = Array(data.dropFirst(marked ? 4 : 0))
        return stride(from: 0, to: body.count - 3, by: 4).map { i in
            let unit = body[i..<i + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            return bigEndian ? unit : unit.byteSwapped
        }
    }

    /// The depth of a `Decodable` being decoded (`decoder.codingPath`), checked by a recursive one (a JSON value kept as
    /// it is) before it goes a level deeper: an error past `maximumDepth`, wherever its bytes came from.
    public static func checkDepth(of decoder: Decoder) throws {
        guard decoder.codingPath.count < maximumDepth else { throw tooDeep }
    }
}
