import Foundation

extension EnglishWordsEngine {
    static func isPunctuation(_ keycode: Int32) -> Bool {
        guard (0x21...0x7E).contains(keycode), let scalar = Unicode.Scalar(UInt32(keycode)) else { return false }
        let character = Character(scalar)
        return !character.isLetter && !character.isNumber && !"'-=[]`".contains(character)
    }

    static func isBracket(_ keycode: Int32) -> Bool { keycode == 0x5B || keycode == 0x5D }

    static func putsInWhole(_ text: String, before keycode: Int32, mask: Int32, scheme: PinyinScheme) -> Bool {
        mask == 0 && isBracket(keycode) && scheme.isPinyin && !text.containsHan
    }
}
