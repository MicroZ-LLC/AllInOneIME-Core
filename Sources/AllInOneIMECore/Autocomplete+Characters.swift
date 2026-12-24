import Foundation

extension Autocomplete {
    static func isBlankToTheLineEnd(_ after: String) -> Bool {
        after.prefix { !$0.isNewline }.allSatisfy { $0.isWhitespace || Composer.zeroWidthFillers.contains($0) }
    }
}

extension Character {
    var isWide: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xAC00...0xD7AF, 0x20000...0x2FA1F,
             0x3000...0x303F, 0xFF01...0xFF60:
            return true
        default:
            return false
        }
    }

    var isWideLetter: Bool { isWide && isLetter }

    var isHangul: Bool { unicodeScalars.first.map { (0xAC00...0xD7AF).contains($0.value) } ?? false }

    var needsNoSpaceBehind: Bool { isWhitespace || isWide && !isHangul }
}
