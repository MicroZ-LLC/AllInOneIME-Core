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
    public static func object(with data: Data, options: JSONSerialization.ReadingOptions = []) throws -> Any {
        guard isShallow(data) else { throw tooDeep }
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

    /// Whether `data` nests objects and arrays at most `limit` deep: one pass over the bytes, the brackets inside strings
    /// (and escaped quotes) not counted. Says nothing else of whether it is valid JSON: the parser after it does.
    public static func isShallow(_ data: Data, limit: Int = maximumDepth) -> Bool {
        data.withUnsafeBytes { bytes in
            var depth = 0, inString = false, escaped = false
            for byte in bytes {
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
    }

    /// The depth of a `Decodable` being decoded (`decoder.codingPath`), checked by a recursive one (a JSON value kept as
    /// it is) before it goes a level deeper: an error past `maximumDepth`, wherever its bytes came from.
    public static func checkDepth(of decoder: Decoder) throws {
        guard decoder.codingPath.count < maximumDepth else { throw tooDeep }
    }
}
