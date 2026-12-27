import Foundation

extension ICloudSync {
    static func joinedJargon(_ theirs: Data, _ mine: Data) -> Data {
        guard let their = String(data: theirs, encoding: .utf8), let my = String(data: mine, encoding: .utf8) else {
            return jargonMerged(file: theirs, old: Data(), new: mine)
        }
        return Data(mergedJargon(their, my).utf8)
    }

    static func jargonMerged(file: Data, old: Data, new: Data) -> Data {
        if new == old { return file }
        if file == old { return new }
        let here = JargonLine.lines(of: file), before = JargonLine.byID(old), there = JargonLine.lines(of: new)
        let theirs = JargonLine.byID(new)
        var known = Set(here.map(\.id)).union(before.keys)
        let kept = here.filter { $0.isBlank || before[$0.id] == nil || theirs[$0.id] != nil }.map { line in
            before[line.id]?.bytes == line.bytes ? theirs[line.id] ?? line : line
        }
        let added = there.filter { !$0.isBlank && known.insert($0.id).inserted }
        return JargonLine.joined(kept, adding: added, lineEnd: JargonLine.lineEnd(of: file))
    }

    static func sameJargonLines(_ a: Data, _ b: Data) -> Bool {
        func ids(_ data: Data) -> [String] { JargonLine.lines(of: data).filter { !$0.isBlank }.map(\.id).sorted() }
        return ids(a) == ids(b)
    }
}

private struct JargonLine {
    let bytes: Data
    let id: String

    var isBlank: Bool { id.isEmpty }

    private static let byteOrderMark = Data([0xEF, 0xBB, 0xBF])
    private static let ends = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))

    init(_ bytes: Data) {
        self.bytes = bytes
        id =
            String(data: bytes, encoding: .utf8).map { Data($0.trimmingCharacters(in: Self.ends).utf8).base64EncodedString() }
            ?? "bytes " + bytes.base64EncodedString()
    }

    static func lines(of data: Data) -> [JargonLine] {
        var lines: [JargonLine] = []
        var start = data.startIndex
        while start < data.endIndex {
            let end = data[start...].firstIndex(of: 0x0A).map { $0 + 1 } ?? data.endIndex
            lines.append(JargonLine(Data(data[start..<end])))
            start = end
        }
        return lines
    }

    static func byID(_ data: Data) -> [String: JargonLine] {
        Dictionary(lines(of: data).map { ($0.id, $0) }) { first, _ in first }
    }

    static func lineEnd(of data: Data) -> Data {
        Data((data.range(of: Data("\r\n".utf8)) == nil ? "\n" : "\r\n").utf8)
    }

    static func joined(_ kept: [JargonLine], adding added: [JargonLine], lineEnd: Data) -> Data {
        var out = Data()
        func append(_ line: Data) {
            if let last = out.last, last != 0x0A { out.append(lineEnd) }
            out.append(line)
        }
        for line in kept { append(line.bytes) }
        for line in added {
            append(!out.isEmpty && line.bytes.starts(with: byteOrderMark) ? line.bytes.dropFirst(byteOrderMark.count) : line.bytes)
        }
        return out
    }
}
