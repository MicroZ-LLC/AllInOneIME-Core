extension Character {
    var columns: Int {
        guard let scalar = unicodeScalars.first, !isASCII else { return 1 }
        switch scalar.value {
        case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F, 0xFF00...0xFF60, 0xFFE0...0xFFE6,
            0x20000...0x3FFFD:
            return 2
        default: return scalar.properties.isEmojiPresentation || unicodeScalars.contains { $0.value == 0xFE0F } ? 2 : 1
        }
    }
}
