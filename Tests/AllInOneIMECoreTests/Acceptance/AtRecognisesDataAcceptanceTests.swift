import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct AtRecognisesDataAcceptanceTests {
    private func table() throws -> NamedGlyphs {
        NamedGlyphs.load()
        return try #require(NamedGlyphs.loaded, "both files are in the built package")
    }

    @Test func ourArrowsAndTheNamesInThreeLanguages() throws {
        let table = try table()
        #expect(table.find("箭头").map(\.glyph) == ["→", "←", "↑", "↓"])
        #expect(table.find("arrow").map(\.glyph).prefix(4) == ["→", "←", "↑", "↓"])
        #expect(table.find("rocket").first == NamedGlyphs.Found(glyph: "🚀", name: "rocket", strong: true))
        #expect(table.find("火箭").first?.glyph == "🚀" && table.find("火箭").first?.strong == true)
        #expect(table.find("爱心").first?.glyph == "❤️", "with its colour selector")
        #expect(table.find("copyright").first?.glyph == "©", "without one")
        #expect(table.find("派對").contains { $0.glyph == "🎉" || $0.glyph == "🥳" }, "Traditional Chinese")
    }

    @Test func nothingNewerThanEmoji15NoVariantsAndNoBareCharacters() throws {
        let table = try table()
        #expect(!table.find("thumbs up").isEmpty)
        for later in ["fingerprint", "harp", "face with bags under eyes", "phoenix"] {
            #expect(table.find(later).isEmpty, "\(later) came after Emoji 15.0")
        }
        for term in ["thumbs up", "点赞", "person", "hand", "woman", "man"] {
            for found in table.find(term) {
                #expect(!found.glyph.unicodeScalars.contains { (0x1F3FB...0x1F3FF).contains($0.value) }, "\(term): \(found.glyph)")
            }
        }
        for term in ["1", "100", "a", "x", "#"] { #expect(table.find(term).isEmpty, "\(term)") }
    }
}
