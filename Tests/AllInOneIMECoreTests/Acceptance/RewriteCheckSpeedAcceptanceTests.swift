import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct RewriteCheckSpeedAcceptanceTests {
    static let length = 5_000
    static let shorter = length / 4
    static let growthAllowed = 8.0
    static let tooQuickToJudge = 0.05
    static let tooSlowToBeLoad = 5.0

    enum Long: String, CaseIterable, Sendable {
        case digits, chineseNumerals, unbrokenToken, dotsAndAtSigns, ordinaryMixedText

        func text(of length: Int) -> String {
            switch self {
            case .digits: return Self.repeating("1234567890", to: length)
            case .chineseNumerals: return Self.repeating("一二三四五六七八九十", to: length)
            case .unbrokenToken: return Self.repeating("abcdefghij", to: length)
            case .dotsAndAtSigns:
                return String(repeating: ".", count: length - length / 10) + String(repeating: "@", count: length / 10)
            case .ordinaryMixedText:
                return Self.repeating("明天下午3点在3楼开会，预算2万5千元。Please send the draft to Alex by Friday, "
                    + "about 40 pages. 地址是 www.example.com，电话 138-0013-8000。", to: length)
            }
        }

        private static func repeating(_ unit: String, to length: Int) -> String {
            String(String(repeating: unit, count: length / unit.count + 1).prefix(length))
        }
    }

    static func seconds(checking text: String) -> Double {
        let rewrite = text + " ok"
        let taken = ContinuousClock().measure { _ = RewriteCheck.compare(original: text, rewrite: rewrite) }
        return Double(taken.components.seconds) + Double(taken.components.attoseconds) / 1e18
    }

    @Test(arguments: Long.allCases)
    func theCheckOfALongTextTakesTimeCloseToItsLength(_ long: Long) {
        let short = long.text(of: Self.shorter), full = long.text(of: Self.length)
        var fastestShort = Double.infinity, fastestFull = Double.infinity
        var allowed: Double { max(fastestShort * Self.growthAllowed, Self.tooQuickToJudge) }
        for _ in 0..<3 {
            fastestShort = min(fastestShort, Self.seconds(checking: short))
            fastestFull = min(fastestFull, Self.seconds(checking: full))
            if fastestFull <= allowed || fastestFull > Self.tooSlowToBeLoad { break }
        }
        #expect(fastestFull <= allowed,
                "\(long): \(Self.shorter) characters took \(fastestShort) s, \(Self.length) took \(fastestFull) s")
    }
}
