@testable import AllInOneIMECore
import AllInOneIMETestSupport
import Foundation
import Testing

struct CommandIconSettingsTests {
    private func icon(_ glyph: CommandGlyph?) throws -> [SettingsSchema.Field] {
        let fields = SettingsSchema.commandSchema(glyph == nil ? .mac : .windows, glyph: glyph)
        return [try #require(fields.first { $0.id == "icon" }), try #require(fields.first { $0.id == "color" })]
    }

    @Test func theMacNamesItsSymbols() async throws {
        try await withInterfaceLanguage("en") {
            let fields = try icon(nil)
            #expect(fields.map(\.platforms) == [[.mac], [.mac]])
            #expect(fields[0].choices?.allSatisfy { $0.note == nil } == true)
            #expect(fields[0].help?.contains("SF Symbols") == true)
        }
    }

    @Test func whereTheyAreDrawnEachIsItsPictureOnce() async throws {
        try await withInterfaceLanguage("en") {
            let fields = try icon { $0 == "terminal" ? "T" : $0.hasPrefix("globe") ? "G" : nil }
            #expect(fields.map(\.platforms) == [nil, nil])
            let choices = try #require(fields[0].choices)
            #expect(choices.compactMap(\.note).sorted() == ["G", "T"])
            #expect(choices.first?.value == .null)
            #expect(fields[0].help == nil && fields[0].placeholder == "or one emoji")
        }
    }
}
