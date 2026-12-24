import Foundation

public enum OutsideJSON {
    public static let maximumDepth = 64

    public static func object(with data: Data, options: JSONSerialization.ReadingOptions = [], limit: Int = maximumDepth) throws -> Any {
        guard isShallow(data, limit: limit) else { throw tooDeep }
        return try JSONSerialization.jsonObject(with: data, options: options)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data, decoder: JSONDecoder = JSONDecoder()) throws -> T {
        guard isShallow(data) else { throw tooDeep }
        return try decoder.decode(type, from: data)
    }

    static var tooDeep: DecodingError {
        DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The JSON is nested deeper than \(maximumDepth) levels."))
    }

    public static func isShallow(_ data: Data, limit: Int = maximumDepth) -> Bool {
        if let units = utf32Units(of: data) { return isShallow(units, limit: limit) }
        if let units = utf16Units(of: data) { return isShallow(units, limit: limit) }
        return data.withUnsafeBytes { isShallow($0, limit: limit) }
    }

    static func isShallow<Units: Sequence>(_ units: Units, limit: Int) -> Bool where Units.Element: FixedWidthInteger {
        var depth = 0, inString = false, escaped = false
        for unit in units {
            let byte = UInt8(exactly: unit) ?? .max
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

    public static func checkDepth(of decoder: Decoder) throws {
        guard decoder.codingPath.count < maximumDepth else { throw tooDeep }
    }
}
