import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct OwnTermsWithACapitalAcceptanceTests {
    typealias Rig = EngineRestartRig

    static let names = ["Dropbox", "Figma", "Jira", "Figma File", "John Smith", "Klaviyo", "Nguyen Tranh"]
    static let secrets = ["sk-ant-api03-abcdefghijklmnopqrstuvwx", "Xk29fQ", "aB3dE5", "xJkQpL", "Bcdfghjo", "Qwrtzpsa",
                          "Zorbnicatevlimpado", "zorbnicateVlimpado"]

    private static func field(typing scheme: PinyinScheme, ownTerms: [String]) -> FakeHost {
        let rig = Rig(start: .chinese, languages: [.chinese], englishWords: ["see"])
        rig.world.config.pinyinScheme = scheme.setting
        rig.world.ownTerms = ownTerms
        return rig.field()
    }

    @Test(arguments: names, [PinyinScheme.full, .xiaohe])
    func aNameIsOfferedAndTypedAsTheUserWroteIt(_ name: String, _ scheme: PinyinScheme) async throws {
        try await withInterfaceLanguage("en") {
            let field = Self.field(typing: scheme, ownTerms: Self.names)
            let letters = String(EnglishWords.key(name).dropLast())
            Rig.type(letters, in: field)
            let rows = field.panel?.rows.map(\.text) ?? []
            let place = try #require(rows.firstIndex(of: name), "\(letters): \(rows)")
            Rig.type("\(place + 1)", in: field)
            #expect(field.document == name, "\(field.document)")
        }
    }

    @Test(arguments: secrets)
    func whatLooksLikeAKeyOrAPasswordIsNotOffered(_ secret: String) async {
        await withInterfaceLanguage("en") {
            let offered = EnglishWords.offered(.default, jargon: [JargonEntry(term: secret)])
            #expect(!offered.contains(secret))
            let field = Self.field(typing: .full, ownTerms: [secret, "Jira"])
            Rig.type(String(EnglishWords.key(secret).prefix { $0.isLetter }.prefix(4)), in: field)
            #expect(field.panel?.rows.map(\.text).contains(secret) == false, "\(field.panel?.rows.map(\.text) ?? [])")
        }
    }

    @Test func aTypedWordIsLearnedAsStrictlyAsBefore() {
        func learnable(_ typed: String) -> Bool {
            EnglishWords.learnable(typed, known: [], dictionary: EnglishDictionary(["see"]), hidden: [])
        }
        for name in ["Dropbox", "Figma", "Jira", "Trello", "Grafana"] { #expect(!learnable(name), "\(name)") }
        for word in ["dropbox", "figma", "Bedrock", "Kubernetes", "frobnicate"] { #expect(learnable(word), "\(word)") }
        for secret in Self.secrets { #expect(!learnable(secret), "\(secret)") }
    }
}
