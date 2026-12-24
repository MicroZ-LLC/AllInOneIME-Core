import Foundation

extension PasteCleaning {
    private static let trackedNames: Set<String> = [
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "ttclid", "igshid", "mc_cid", "mc_eid",
        "_hsenc", "_hsmi", "mkt_tok", "spm", "vd_source",
    ]

    static func isTracking(_ parameter: Substring) -> Bool {
        parameter.hasPrefix("utm_") || trackedNames.contains(String(parameter))
    }

    static func address(in bytes: [UInt8], colon: Int, limit: Int) -> Range<Int>? {
        guard colon + 2 < limit, bytes[colon + 1] == 0x2F, bytes[colon + 2] == 0x2F else { return nil }
        var start = colon
        while start > 0, isASCIIWord(bytes[start - 1]) || "+-.".utf8.contains(bytes[start - 1]) { start -= 1 }
        while start < colon, !isASCIILetter(bytes[start]) { start += 1 }
        guard start < colon else { return nil }
        var end = colon + 3
        while end < limit, !endsAddress(bytes, at: end) { end += 1 }
        return start..<trimmed(bytes, start: start, end: end, least: colon + 3)
    }

    private static func endsAddress(_ bytes: [UInt8], at index: Int) -> Bool {
        let byte = bytes[index]
        if byte <= 0x20 || "<>\"`|".utf8.contains(byte) { return true }
        guard byte >= 0xC0, let value = Neighbour(scalarAt: index, in: bytes).scalar?.value else { return false }
        return (0x2018...0x201F).contains(value) || (0x3000...0x303F).contains(value)
            || (0xFF00...0xFF0F).contains(value) || (0xFF1A...0xFF20).contains(value) || (0xFF3B...0xFF40).contains(value)
            || (0xFF5B...0xFF65).contains(value)
    }

    private static func trimmed(_ bytes: [UInt8], start: Int, end: Int, least: Int) -> Int {
        var wrapping: [UInt8] = []
        var before = start - 1
        while before >= 0, "*_~".utf8.contains(bytes[before]) {
            wrapping.append(bytes[before])
            before -= 1
        }
        var surplus: [UInt8: Int] = [:]
        for byte in bytes[start..<end] {
            switch byte {
            case 0x28: surplus[0x29, default: 0] -= 1
            case 0x5B: surplus[0x5D, default: 0] -= 1
            case 0x7B: surplus[0x7D, default: 0] -= 1
            case 0x29, 0x5D, 0x7D: surplus[byte, default: 0] += 1
            default: break
            }
        }
        var end = end
        while end > least {
            let last = bytes[end - 1]
            if ".,;:!?'".utf8.contains(last) {
                end -= 1
            } else if let extra = surplus[last], extra > 0 {
                surplus[last] = extra - 1
                end -= 1
            } else if let index = wrapping.firstIndex(of: last) {
                wrapping.remove(at: index)
                end -= 1
            } else {
                break
            }
        }
        return end
    }

    private static func isPlain(_ parameter: ArraySlice<UInt8>) -> Bool {
        parameter.split(separator: 0x3D, maxSplits: 1, omittingEmptySubsequences: false)
            .allSatisfy { $0.allSatisfy { isASCIIWord($0) || "-._~%+".utf8.contains($0) } }
    }

    static func withoutTrackedParameters(_ address: ArraySlice<UInt8>) -> [UInt8] {
        let whole = Array(address)
        guard address.starts(with: "http://".utf8) || address.starts(with: "https://".utf8) else { return whole }
        let fragment = address.firstIndex(of: 0x23) ?? address.endIndex
        guard let mark = address[..<fragment].firstIndex(of: 0x3F) else { return whole }
        var kept: [ArraySlice<UInt8>] = []
        var dropped = false
        for part in address[mark + 1..<fragment].split(separator: 0x26, omittingEmptySubsequences: false) {
            let name = String(decoding: part.prefix(while: { $0 != 0x3D }), as: UTF8.self)
            guard isTracking(name[...]) else {
                kept.append(part)
                continue
            }
            if !isPlain(part) { return whole }
            dropped = true
        }
        guard dropped else { return whole }
        var result = Array(address[..<mark])
        if !kept.isEmpty { result += [0x3F] + Array(kept.joined(separator: [0x26])) }
        return result + Array(address[fragment...])
    }
}
