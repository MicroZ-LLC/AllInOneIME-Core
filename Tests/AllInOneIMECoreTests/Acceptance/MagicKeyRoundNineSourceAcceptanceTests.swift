import Foundation
import Testing

struct MagicKeyRoundNineSourceAcceptanceTests {
    static let sources = CatalogLookupForTests.core.appendingPathComponent("Sources/AllInOneIMECore")

    static func text(_ name: String) throws -> String {
        try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
    }

    @Test func magicKeyTextHasNoSavedGuidanceAndNoHotkeyPathsAndHasTheNewTexts() throws {
        let source = try Self.text("MagicKeyText.swift")
        for gone in ["savedGuidance", "hotkeyPaths", "modifier:", "Saved, but"] {
            #expect(!source.contains(gone), "MagicKeyText.swift still has \"\(gone)\"")
        }
        for present in ["func nothingArrived(language: String) -> String", "func turnOffFailed(chord: KeyShortcut, names: String, language: String)"] {
            #expect(source.contains(present), "MagicKeyText.swift lacks \"\(present)\"")
        }
        #expect(source.contains("takenReason(chord: KeyShortcut, takers: [MagicChordTaker], language: String)"), "takenReason still takes a modifier")
    }

    @Test func aTakerReasonTakesANonOptionalChordAndNoModifier() throws {
        let source = try Self.text("MagicChordCheck.swift")
        #expect(source.contains("func reason(_ chord: KeyShortcut, language: String) -> String"), "the signature of MagicChordTaker.reason")
        #expect(!source.contains("modifier:"), "MagicChordCheck.swift still names a modifier")
        #expect(!source.contains("Nothing arrived"), "the old nothing-arrived text is still in MagicChordCheck.swift")
    }

    @Test func aProblemMessageHasNoSuggestingVariant() throws {
        let source = try Self.text("MagicChordProblem.swift")
        #expect(!source.contains("suggesting"), "MagicChordProblem.swift still has a suggesting variant")
        #expect(!source.contains("试试") && !source.contains("Try "), "MagicChordProblem.swift still has the Try text")
        #expect(source.contains("func message(_ chord: KeyShortcut, language: String) -> String"), "the plain message is gone")
    }
}
