import Foundation

extension PasteCleaning {
    struct Lines {
        enum Role { case text, fence, code }

        struct Line {
            var bytes: ArraySlice<UInt8>
            var role: Role
        }

        var all: [Line] = []

        init(_ bytes: [UInt8]) {
            let parts = bytes.split(separator: 0x0A, omittingEmptySubsequences: false)
            var open: (mark: UInt8, length: Int, line: Int)?
            for part in parts {
                let fence = Self.fence(part)
                if let opened = open {
                    let closes = fence.map { $0.mark == opened.mark && $0.length >= opened.length && $0.bare } == true
                    all.append(Line(bytes: part, role: closes ? .fence : .code))
                    if closes { open = nil }
                } else if let fence {
                    open = (fence.mark, fence.length, all.count)
                    all.append(Line(bytes: part, role: .fence))
                } else {
                    all.append(Line(bytes: part, role: .text))
                }
            }
            if let open { all[open.line].role = .code }
        }

        private static func fence(_ line: ArraySlice<UInt8>) -> (mark: UInt8, length: Int, bare: Bool)? {
            let trimmed = line.drop(while: { $0 == 0x20 || $0 == 0x09 })
            guard let mark = trimmed.first, mark == 0x60 || mark == 0x7E else { return nil }
            let length = trimmed.prefix(while: { $0 == mark }).count
            let rest = trimmed.dropFirst(length)
            guard length >= 3, mark == 0x7E || !rest.contains(0x60) else { return nil }
            return (mark, length, rest.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0D })
        }

        func blank(after index: Int) -> Bool {
            guard index + 1 < all.count else { return true }
            return all[index + 1].bytes.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }
        }
    }

    static func isCode(_ lines: Lines) -> Bool {
        if let first = lines.all.first?.bytes, first.starts(with: Array("#!".utf8)) { return true }
        var written = 0, code = 0
        for line in lines.all where line.role == .text {
            var bytes = line.bytes
            while let last = bytes.last, last == 0x20 || last == 0x09 || last == 0x0D { bytes.removeLast() }
            let body = bytes.drop(while: { $0 == 0x20 || $0 == 0x09 })
            guard !body.isEmpty else { continue }
            written += 1
            if looksLikeCode(body, indented: body.startIndex > bytes.startIndex) { code += 1 }
        }
        return code > 0 && code * 3 >= written
    }

    private static let codeStarts = ["def ", "class ", "func ", "function ", "import ", "#include"].map { Array($0.utf8) }
    private static let declarations = ["const ", "let ", "var ", "export "].map { Array($0.utf8) }

    private static func looksLikeCode(_ body: ArraySlice<UInt8>, indented: Bool) -> Bool {
        if let last = body.last, last == 0x3B || last == 0x7B || last == 0x7D { return true }
        if indented, body.elementsEqual("return".utf8) || body.starts(with: "return ".utf8) { return true }
        if codeStarts.contains(where: { body.starts(with: $0) }) { return true }
        let declared = declarations.first { body.starts(with: $0) }
        return isAssignment(body.dropFirst(declared?.count ?? 0))
    }

    private static func isAssignment(_ body: ArraySlice<UInt8>) -> Bool {
        func isName(_ byte: UInt8) -> Bool { isASCIIWord(byte) || byte == 0x5F || byte == 0x2E || byte == 0x5B || byte == 0x5D }
        guard let first = body.first, isASCIILetter(first) || first == 0x5F else { return false }
        var rest = body.drop(while: isName).drop(while: { $0 == 0x20 })
        if let sign = rest.first, "+-*/".utf8.contains(sign) { rest = rest.dropFirst() }
        guard rest.first == 0x3D else { return false }
        let value = rest.dropFirst()
        return value.first != 0x3D && value.contains { $0 != 0x20 }
    }

    static func isASCIILetter(_ byte: UInt8) -> Bool { (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) }

    static func isASCIIWord(_ byte: UInt8) -> Bool { isASCIILetter(byte) || (0x30...0x39).contains(byte) }
}
