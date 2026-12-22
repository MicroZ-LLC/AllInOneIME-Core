import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct NamedGlyphsTests {
    static let many = (0..<9).map { String(UnicodeScalar(0x1F600 + $0)!) }.joined(separator: " ")

    @Test func oneOfOurOwnKeepsAWideKeywordsOthersAndSeveralReplaceThem() {
        let table = "heart\t\(Self.many)\nfaces\t\(Self.many)"
        let glyphs = NamedGlyphs(table: table, own: "heart ❤️\nfaces ❤️ ⭐")
        #expect(glyphs.find("heart").count == 10 && glyphs.find("heart").map(\.strong).filter { $0 }.count == 1)
        #expect(glyphs.find("faces").map(\.glyph) == ["❤️", "⭐"])
    }

    @Test func aNameOnlyALaterLanguageHasForAKnownWordIsWeak() {
        let glyphs = NamedGlyphs(table: "#zh\n你好\t👋\n#zh_Hant\n你好\t=🖖", own: "")
        #expect(glyphs.find("你好").map(\.glyph) == ["👋", "🖖"])
        #expect(glyphs.find("你好").allSatisfy { !$0.strong })
    }

    @Test func aTabInOurOwnListLetsATermHoldASpace() {
        let glyphs = NamedGlyphs(table: "", own: "thumbs up\t👍")
        #expect(glyphs.find("Thumbs Up").map(\.glyph) == ["👍"])
    }
}
