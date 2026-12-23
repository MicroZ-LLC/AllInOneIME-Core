import Testing
@testable import AllInOneIMECore

@Suite struct JSONAmongWordsAcceptanceTests {
    static let settings = #"{"changes": [{"key": "candidateLayout", "value": "vertical"}], "note": "Set { and } aside."}"#
    static let doctor = #"{"explanation": "The pack is missing {zh}.", "fixes": ["F1"]}"#

    static func around(_ json: String) -> [String] {
        [
            "Here is the change:\n\(json)",
            "\(json)\nLet me know.",
            "You can use {x} here.\n\(json)\nOr use {y}.",
            "Sure:\n```json\n\(json)\n```\nDone.",
            "```json\n\(json)",
            "```\n\(json)\n```\nThat is all.",
            "\(json)\n```",
        ]
    }

    var findings: [Doctor.Finding] {
        Doctor.findings(DoctorTests().facts { $0.packs = [.chinese: .missing] }, chinese: false)
    }

    @Test(arguments: around(settings))
    func theSettingsAreTakenFromAmongWordsAndFences(_ answer: String) throws {
        let expected = try AIConfig.parse(Self.settings)
        #expect(try AIConfig.parse(answer) == expected)
        #expect(try AIConfig.parse(AIConfigPrompt.canonical(answer)) == expected)
    }

    @Test func twoSettingsObjectsAreNeverGuessedBetween() {
        let none = #"{"changes": []}"#
        let two = "\(Self.settings)\nor\n\(none)"
        #expect(throws: AIConfig.ParseError.unreadable) { try AIConfig.parse(two) }
        #expect(throws: AIConfig.ParseError.unreadable) { try AIConfig.parse(AIConfigPrompt.canonical(two)) }
    }

    @Test(arguments: around(doctor))
    func theDiagnosisIsTakenFromAmongWordsAndFences(_ answer: String) {
        let parsed = DoctorService.parse(answer, findings: findings)
        #expect(parsed.explanation == "The pack is missing {zh}.")
        #expect(parsed.fixes == [0])
    }

    @Test func twoDiagnosisObjectsAreShownWhole() {
        let fine = #"{"explanation": "It is fine."}"#
        let two = "\(Self.doctor)\nor\n\(fine)"
        #expect(DoctorService.parse(two, findings: findings) == DoctorService.Answer(explanation: two, fixes: [], onDevice: false))
    }
}
