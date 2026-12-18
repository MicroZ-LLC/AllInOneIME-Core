import Foundation

/// A config file's text with some of its top-level keys rewritten in place (`AIConfig.patchingFile`): the others keep
/// their text byte for byte, formatting and numbers included (a large integer a later version wrote isn't read and
/// written back as a float).
enum JSONFileText {
    /// One `"key" : value` of the top-level object, as byte offsets into the text.
    struct Member {
        var key: String
        var keyStart: Int
        var valueStart: Int
        var valueEnd: Int
    }

    /// The config file's text, to patch and write back as UTF-8. UTF-16, which the config loader reads too (Windows'
    /// Notepad saves it), is told as the loader tells it (`OutsideJSON.utf16Units`: by its byte order mark, or without
    /// one by which of the first two bytes is a NUL). Its mark isn't kept (UTF-8 has no byte order; `Config.write` writes
    /// no mark); nil when it isn't valid UTF-16 (an odd number of bytes, a lone surrogate). UTF-32, which the loader
    /// reads too, is told first, as `OutsideJSON.isShallow` tells it (`utf32Units`: UTF-32 LE without a mark would pass
    /// for UTF-16 LE), and read so; nil for UTF-32 LE with its mark (FF FE 00 00), which the loader's `JSONDecoder`
    /// refuses on every platform, and for UTF-32 that isn't valid. Anything else is UTF-8, a UTF-8 mark kept (`scan`
    /// skips it). Decoded here, not by Foundation, whose decoders differ by platform.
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
        // The mark is two bytes: an odd count is an odd last byte, which `utf16Units` leaves out.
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

    /// `text` with each of `keys` set to its value in `object` (removed where it has none), or nil when the text isn't a
    /// JSON object this can read member by member. A key the object has twice (a line pasted in by hand) is read as its
    /// first (Foundation's readers take the first): set, the first takes the value and the others go; removed, all go.
    static func patched(_ text: String, setting object: [String: AIConfig.JSONValue], keys: Set<String>) -> String? {
        var bytes = Array(text.utf8)
        guard let (open, close, members) = scan(bytes) else { return nil }
        var first: [String: Int] = [:]
        for (index, member) in members.enumerated() where first[member.key] == nil { first[member.key] = index }
        var edits: [(range: Range<Int>, text: [UInt8])] = []
        // Every copy of a key that is removed, and every copy but the first of one that is set, goes.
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
                // After the last member kept: in place of those removed after it, if any.
                let at = members[last].valueEnd
                edits.removeAll { $0.range.lowerBound == at && !$0.range.isEmpty }
                edits.append((at..<(gone.last.map { $0 > last ? members[$0].valueEnd : at } ?? at), Array(("," + added).utf8)))
            } else {
                // Every member removed: the object is the new ones alone.
                edits = [(open + 1..<close, Array((added + "\n").utf8))]
            }
        }
        // Edits that would overlap: not in place (none known).
        let ordered = edits.sorted { ($0.range.lowerBound, $0.range.upperBound) < ($1.range.lowerBound, $1.range.upperBound) }
        for (a, b) in zip(ordered, ordered.dropFirst()) where a.range.upperBound > b.range.lowerBound { return nil }
        for edit in ordered.reversed() {
            bytes.replaceSubrange(edit.range, with: edit.text)
        }
        // Defensive: no known edit leaves the text invalid, but if one ever did, nil leaves the file as it is rather than
        // write text nothing can read back.
        guard (try? OutsideJSON.object(with: Data(bytes))) is [String: Any] else { return nil }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The edits that remove the members at `indices` (ascending): each run of neighbours as one, up to the next member
    /// kept (its comma and the line break before it go with it), or, for a run at the end, from the end of the member
    /// before it (its comma goes); all of them: the object's inside.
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

    /// The top-level object's braces and members, or nil when the text isn't one.
    static func scan(_ bytes: [UInt8]) -> (open: Int, close: Int, members: [Member])? {
        // A byte order mark (Windows' Notepad writes one) is skipped, and kept: the edits are after it.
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
                // A trailing comma (`{"typeOut":false,}`, a hand edit), which Foundation's readers take: the end, the
                // comma kept where it is (an insertion goes before it, after the last member; a removal leaves it).
                skipSpace()
                if i < bytes.count, bytes[i] == UInt8(ascii: "}") { return (open, i, members) }
                continue
            }
            guard bytes[i] == UInt8(ascii: "}") else { return nil }
            return (open, i, members)
        }
        return nil
    }

    /// The end of the JSON value starting at `start` (a string, an object or array, a number or a literal), or nil.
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
            // A number or true / false / null: up to a separator.
            while i < bytes.count, ![UInt8(ascii: ","), UInt8(ascii: "}"), UInt8(ascii: "]"), 0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) {
                i += 1
            }
            return i > start ? i : nil
        }
    }

    /// The spaces before a member's key on its line.
    static func indentation(of member: Member, in bytes: [UInt8]) -> String {
        var start = member.keyStart
        while start > 0, bytes[start - 1] == 0x20 || bytes[start - 1] == 0x09 { start -= 1 }
        return String(decoding: bytes[start..<member.keyStart], as: UTF8.self)
    }

    /// `value` as `Config.write` formats it (pretty, sorted keys), its lines after the first indented by `indent`.
    static func encode(_ value: AIConfig.JSONValue, indent: String) -> String {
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
