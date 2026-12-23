enum TextLanguage {
    static func hasOwnRules(_ line: String) -> Bool { !line.unicodeScalars.contains(where: isKanaOrHangul) }

    private static func isKanaOrHangul(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3041...0x30FA, 0x30FC...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F, 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: true
        default: false
        }
    }
}
