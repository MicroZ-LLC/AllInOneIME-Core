import Foundation

extension InlineAnswer {
    enum Wording: Sendable {
        case english
        case simplified
        case traditional

        init(line: String, answering length: Int, interfaceLanguage: String) {
            let interfaceIsChinese = InterfaceLanguage.isChinese(interfaceLanguage)
            let hasOtherWords = line.dropLast(length).contains(where: \.isLetter)
            guard TextLanguage.hasOwnRules(line), line.containsHan || interfaceIsChinese && !hasOtherWords else {
                self = .english
                return
            }
            self = interfaceIsChinese && !InterfaceLanguage.isSimplifiedChinese(interfaceLanguage) ? .traditional : .simplified
        }

        var isChinese: Bool { self != .english }

        func written(_ alone: String) -> Written {
            Written(added: isChinese ? "（\(alone)）" : " (\(alone))", alone: alone)
        }
    }

    struct Words: Sendable {
        var english: String
        var simplified: String
        var traditional: String

        init(_ english: String, _ simplified: String, _ traditional: String? = nil) {
            self.english = english
            self.simplified = simplified
            self.traditional = traditional ?? simplified
        }

        subscript(wording: Wording) -> String {
            switch wording {
            case .english: return english
            case .simplified: return simplified
            case .traditional: return traditional
            }
        }
    }
}
