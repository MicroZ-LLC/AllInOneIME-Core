import Foundation

enum JSONFileText {
    struct Member {
        var key: String
        var keyStart: Int
        var valueStart: Int
        var valueEnd: Int
    }

    static func text(of data: Data) -> String? {
        if let utf32 = OutsideJSON.utf32Units(of: data) {
            guard !data.starts(with: [0xFF, 0xFE, 0, 0]), data.count.isMultiple(of: 4) else { return nil }
            var text = String.UnicodeScalarView()
            for unit in utf32 {
                guard let scalar = Unicode.Scalar(unit) else { return nil }
                text.append(scalar)
            }
            return String(text)
        }
        guard let utf16 = OutsideJSON.utf16Units(of: data) else { return String(decoding: data, as: UTF8.self) }
        guard data.count.isMultiple(of: 2) else { return nil }
        var units = utf16.makeIterator()
        var codec = UTF16(), text = String.UnicodeScalarView()
        while true {
            switch codec.decode(&units) {
            case let .scalarValue(scalar): text.append(scalar)
            case .emptyInput: return String(text)
            case .error: return nil
            }
        }
    }

    static func patched(_ text: String, setting object: [String: AIConfig.JSONValue], keys: Set<String>) -> String? {
        patched(text, writing: object.mapValues(AIConfig.FileJSON.init), keys: keys)
    }

    static func patched(_ text: String, writing object: [String: AIConfig.FileJSON], keys: Set<String>) -> String? {
        var bytes = Array(text.utf8)
        guard let (open, close, members) = scan(bytes) else { return nil }
        var first: [String: Int] = [:]
        for (index, member) in members.enumerated() where first[member.key] == nil { first[member.key] = index }
        var edits: [(range: Range<Int>, text: [UInt8])] = []
        let gone = members.indices.filter {
            keys.contains(members[$0].key) && (object[members[$0].key] == nil || first[members[$0].key] != $0)
        }
        for key in keys.sorted() {
            guard let index = first[key], let value = object[key] else { continue }
            let member = members[index]
            edits.append((member.valueStart..<member.valueEnd, Array(encode(value, indent: indentation(of: member, in: bytes)).utf8)))
        }
        edits += removals(gone, of: members, open: open, close: close)
        let inserts = keys.sorted().filter { first[$0] == nil }.compactMap { key in object[key].map { (key, $0) } }
        if !inserts.isEmpty {
            let kept = members.indices.filter { !gone.contains($0) }
            let indent = (kept.last ?? members.indices.last).map { indentation(of: members[$0], in: bytes) } ?? "  "
            let added = inserts.map { "\n" + indent + quoted($0.0) + " : " + encode($0.1, indent: indent) }.joined(separator: ",")
            if members.isEmpty {
                edits = [(open + 1..<open + 1, Array((added + "\n").utf8))]
            } else if let last = kept.last {
                let at = members[last].valueEnd
                edits.removeAll { $0.range.lowerBound == at && !$0.range.isEmpty }
                edits.append((at..<(gone.last.map { $0 > last ? members[$0].valueEnd : at } ?? at), Array(("," + added).utf8)))
            } else {
                edits = [(open + 1..<close, Array((added + "\n").utf8))]
            }
        }
        let ordered = edits.sorted { ($0.range.lowerBound, $0.range.upperBound) < ($1.range.lowerBound, $1.range.upperBound) }
        for (a, b) in zip(ordered, ordered.dropFirst()) where a.range.upperBound > b.range.lowerBound { return nil }
        for edit in ordered.reversed() {
            bytes.replaceSubrange(edit.range, with: edit.text)
        }
        guard (try? OutsideJSON.object(with: Data(bytes))) is [String: Any] else { return nil }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func removals(_ indices: [Int], of members: [Member], open: Int, close: Int) -> [(range: Range<Int>, text: [UInt8])] {
        var edits: [(range: Range<Int>, text: [UInt8])] = []
        var i = 0
        while i < indices.count {
            var j = i
            while j + 1 < indices.count, indices[j + 1] == indices[j] + 1 { j += 1 }
            let (a, b) = (indices[i], indices[j])
            if b + 1 < members.count {
                edits.append((members[a].keyStart..<members[b + 1].keyStart, []))
            } else if a > 0 {
                edits.append((members[a - 1].valueEnd..<members[b].valueEnd, []))
            } else {
                edits.append((open + 1..<close, []))
            }
            i = j + 1
        }
        return edits
    }

    static func scan(_ bytes: [UInt8]) -> (open: Int, close: Int, members: [Member])? {
        var i = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        func skipSpace() { while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 } }
        skipSpace()
        guard i < bytes.count, bytes[i] == UInt8(ascii: "{") else { return nil }
        let open = i
        i += 1
        var members: [Member] = []
        skipSpace()
        if i < bytes.count, bytes[i] == UInt8(ascii: "}") { return (open, i, []) }
        while i < bytes.count {
            skipSpace()
            let keyStart = i
            guard let keyEnd = skipValue(bytes, from: i), bytes[keyStart] == UInt8(ascii: "\""),
                let key = (try? OutsideJSON.object(with: Data(bytes[keyStart..<keyEnd]), options: .fragmentsAllowed)) as? String
            else { return nil }
            i = keyEnd
            skipSpace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { return nil }
            i += 1
            skipSpace()
            let valueStart = i
            guard let valueEnd = skipValue(bytes, from: i) else { return nil }
            members.append(Member(key: key, keyStart: keyStart, valueStart: valueStart, valueEnd: valueEnd))
            i = valueEnd
            skipSpace()
            guard i < bytes.count else { return nil }
            if bytes[i] == UInt8(ascii: ",") {
                i += 1
                skipSpace()
                if i < bytes.count, bytes[i] == UInt8(ascii: "}") { return (open, i, members) }
                continue
            }
            guard bytes[i] == UInt8(ascii: "}") else { return nil }
            return (open, i, members)
        }
        return nil
    }

    static func skipValue(_ bytes: [UInt8], from start: Int) -> Int? {
        guard start < bytes.count else { return nil }
        var i = start
        switch bytes[i] {
        case UInt8(ascii: "\""):
            i += 1
            while i < bytes.count {
                if bytes[i] == UInt8(ascii: "\\") { i += 2; continue }
                if bytes[i] == UInt8(ascii: "\"") { return i + 1 }
                i += 1
            }
            return nil
        case UInt8(ascii: "{"), UInt8(ascii: "["):
            var depth = 0
            while i < bytes.count {
                switch bytes[i] {
                case UInt8(ascii: "\""):
                    guard let end = skipValue(bytes, from: i) else { return nil }
                    i = end
                    continue
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    depth -= 1
                    if depth == 0 { return i + 1 }
                default: break
                }
                i += 1
            }
            return nil
        default:
            while i < bytes.count, ![UInt8(ascii: ","), UInt8(ascii: "}"), UInt8(ascii: "]"), 0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) {
                i += 1
            }
            return i > start ? i : nil
        }
    }

    static func numbers(in text: String) -> [[String]: String]? {
        let bytes = Array(text.utf8)
        var found: [[String]: String] = [:]
        guard skipValue(bytes, from: bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0, at: [], numbers: &found) != nil else { return nil }
        return found
    }

    private static func skipValue(_ bytes: [UInt8], from start: Int, at path: [String], numbers: inout [[String]: String]) -> Int? {
        var i = start
        func skipSpace() { while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 } }
        skipSpace()
        guard i < bytes.count else { return nil }
        let open = bytes[i], object = open == UInt8(ascii: "{")
        guard object || open == UInt8(ascii: "[") else {
            guard let end = skipValue(bytes, from: i) else { return nil }
            if open == UInt8(ascii: "-") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(open) {
                numbers[path] = String(decoding: bytes[i..<end], as: UTF8.self)
            }
            return end
        }
        guard path.count < OutsideJSON.maximumDepth else { return nil }
        i += 1
        skipSpace()
        if i < bytes.count, bytes[i] == (object ? UInt8(ascii: "}") : UInt8(ascii: "]")) { return i + 1 }
        var keys = Set<String>(), index = 0
        while i < bytes.count {
            var key = "[\(index)]"
            if object {
                skipSpace()
                guard let end = skipValue(bytes, from: i), bytes[i] == UInt8(ascii: "\""),
                    let name = (try? OutsideJSON.object(with: Data(bytes[i..<end]), options: .fragmentsAllowed)) as? String
                else { return nil }
                (key, i) = (name, end)
                skipSpace()
                guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { return nil }
                i += 1
            }
            var again: [[String]: String] = [:]
            let first = keys.insert(key).inserted
            guard
                let end = first
                    ? skipValue(bytes, from: i, at: path + [key], numbers: &numbers)
                    : skipValue(bytes, from: i, at: path + [key], numbers: &again)
            else { return nil }
            i = end
            index += 1
            skipSpace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: ",") else {
                return i < bytes.count && bytes[i] == (object ? UInt8(ascii: "}") : UInt8(ascii: "]")) ? i + 1 : nil
            }
            i += 1
        }
        return nil
    }

    static func indentation(of member: Member, in bytes: [UInt8]) -> String {
        var start = member.keyStart
        while start > 0, bytes[start - 1] == 0x20 || bytes[start - 1] == 0x09 { start -= 1 }
        return String(decoding: bytes[start..<member.keyStart], as: UTF8.self)
    }

    static func encode(_ value: AIConfig.FileJSON, indent: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let text = (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
        return text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            .map { $0.offset == 0 || $0.element.isEmpty ? String($0.element) : indent + $0.element }.joined(separator: "\n")
    }

    static func quoted(_ key: String) -> String {
        (try? JSONEncoder().encode(key)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\(key)\""
    }
}
