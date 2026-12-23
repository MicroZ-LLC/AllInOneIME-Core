import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct TwoCommandsLabelsAcceptanceTests {
    typealias Rig = TwoCommandsRig

    static let texts = [(text: Rig.text, language: OutputLanguage.english), ("明天下午三点在车站见", .chinese)]

    static let languages = texts.map(\.language.promptName)

    static func sentences(_ instructions: String) -> [String] {
        instructions.split(separator: "\n").flatMap { $0.components(separatedBy: ". ") }
    }

    static func labelsATranslationWithItsLanguage(_ instructions: String) -> Bool {
        sentences(instructions).contains { sentence in
            ["translation", "label", "name of the language"].allSatisfy { sentence.lowercased().contains($0) }
        }
    }

    static func keepsTheOtherVersionsInTheTextsLanguage(_ instructions: String) -> [String] {
        sentences(instructions).filter { sentence in
            ["own language", "never translated"].allSatisfy { sentence.lowercased().contains($0) }
        }
    }

    static func ways(_ pair: TwoCommands) -> [Bool] { pair.names == .standard ? [false, true] : [false] }

    static func system(_ pair: TwoCommands, _ names: String, _ text: String, selected: Bool) throws -> String {
        let rig = Rig(pair)
        if selected { rig.select(text) }
        try rig.ask(names + (selected ? "" : text))
        return try rig.sent().system
    }

    @Test(arguments: TwoCommands.some)
    func withBothCommandsTheInstructionsSayWhatEachLabelIsAndWhichVersionsAreNotTranslated(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for selected in Self.ways(pair) {
                for (text, language) in Self.texts {
                    let system = try Self.system(pair, pair.written + " ", text, selected: selected)
                    #expect(Self.labelsATranslationWithItsLanguage(system), "\(text), selected \(selected): \(system)")
                    let others = Self.keepsTheOtherVersionsInTheTextsLanguage(system)
                    let kept = Self.languages.filter { (others.first?.components(separatedBy: "own language").first ?? "").contains($0) }
                    #expect(others.count == 1 && kept == [language.promptName], "\(text), selected \(selected), \(kept): \(system)")
                }
            }
        }
    }

    @Test(arguments: TwoCommands.some)
    func oneCommandAloneIsNotToldAboutTheOthersVersions(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            for selected in Self.ways(pair) {
                for (text, _) in Self.texts {
                    let system = try Self.system(pair, pair.opening, text, selected: selected)
                    #expect(!Self.labelsATranslationWithItsLanguage(system), "\(text), selected \(selected): \(system)")
                    #expect(Self.keepsTheOtherVersionsInTheTextsLanguage(system).isEmpty, "\(text), selected \(selected): \(system)")
                }
            }
        }
    }
}
