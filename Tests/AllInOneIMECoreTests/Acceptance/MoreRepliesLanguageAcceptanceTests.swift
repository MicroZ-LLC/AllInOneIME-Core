import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct MoreRepliesLanguageAcceptanceTests {
    typealias Rig = TagOnlyAnswerAcceptanceTests.Rig
    typealias Backend = TagOnlyAnswerAcceptanceTests.Backend
    typealias Three = ReplyThreeMoreAcceptanceTests

    struct Words: Sendable, CustomTestStringConvertible {
        var language: String
        var refined: String
        var threeMore: String
        var testDescription: String { language }
    }

    static let english = Words(language: "en", refined: "Refined: ", threeMore: "three more")
    static let chinese = Words(language: "zh-Hans", refined: "已修改：", threeMore: "再写三条")
    static let sentToTheModel = "Write three different replies."
    static let requestBegins = "Write three different"

    static func replied(_ words: Words, _ answers: [String], _ backend: Backend = .onDevice) throws -> Rig {
        let rig = Rig(backend) { $0.uiLanguage = words.language }
        for answer in answers { rig.script(Three.answer(answer)) }
        rig.host.clipboard = .text(Three.message)
        rig.pick("reply")
        rig.host.press(FakeHost.controlV)
        try #require(rig.settle { rig.host.composer.attachment == .copiedText(Three.message) },
                     "the premise: the message attached: \(rig.panelText)")
        rig.host.press(FakeHost.enter)
        Three.expect(rig, shows: answers[0], requests: 1, "the first replies")
        try #require(line(rig, words) == nil, "the premise: nothing asked for yet: \(rig.panelText)")
        return rig
    }

    static func line(_ rig: Rig, _ words: Words) -> String? {
        rig.host.panel?.header.first { $0.hasPrefix(words.refined) }
    }

    static func times(_ text: String, in line: String?) -> Int {
        (line ?? "").components(separatedBy: text).count - 1
    }

    static func expectTheRequestIsNotShown(_ rig: Rig, sourceLocation: SourceLocation = #_sourceLocation) {
        let shown = rig.host.outputs.compactMap { output -> String? in
            guard case let .panel(model?) = output else { return nil }
            return String(describing: model)
        }
        #expect(!shown.isEmpty && !shown.contains { $0.contains(requestBegins) },
                "the English request to the model is shown: \(rig.panelsShown.filter { $0.contains(requestBegins) })",
                sourceLocation: sourceLocation)
    }

    static func expectThreeMoreNamed(_ words: Words, _ backend: Backend = .onDevice,
                                     sourceLocation: SourceLocation = #_sourceLocation) throws {
        let rig = try replied(words, ["First", "Second"], backend)
        rig.host.press(Three.commandR)
        Three.expect(rig, shows: "Second", requests: 2, "three more", sourceLocation: sourceLocation)
        #expect(line(rig, words) == words.refined + words.threeMore, "\(words.language): \(rig.host.panel?.header ?? [])",
                sourceLocation: sourceLocation)
        expectTheRequestIsNotShown(rig, sourceLocation: sourceLocation)
        if backend == .onDevice {
            #expect(rig.model.requests.last.map { String(describing: $0).contains(sentToTheModel) } == true,
                    "the model isn't asked in English any more", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: [english, chinese], Backend.allCases)
    func threeMoreIsNamedInTheLanguageOfTheInterface(_ words: Words, _ backend: Backend) async throws {
        try await withInterfaceLanguage(words.language) { try Self.expectThreeMoreNamed(words, backend) }
    }

    @Test(arguments: StringCatalogCheck.languages)
    func everyInterfaceLanguageHasTheText(_ language: String) async throws {
        let table = try #require(CatalogLookupForTests.tables[language])
        let refined = try #require(table["Refined: "]), threeMore = try #require(table["three more"])
        #expect(!refined.isEmpty && !threeMore.isEmpty && refined != Self.english.refined && threeMore != Self.english.threeMore)
        CatalogLookupForTests.serve(["Refined: ", "three more"], in: [language])
        try await withInterfaceLanguage(language) {
            try UIText.$scopedLanguage.withValue(language) {
                try Self.expectThreeMoreNamed(Words(language: language, refined: refined, threeMore: threeMore))
            }
        }
    }

    @Test(arguments: [english, chinese], [2, 3])
    func askedForAgainItIsNotSaidTwice(_ words: Words, _ presses: Int) async throws {
        try await withInterfaceLanguage(words.language) {
            let answers = Array(["First", "Second", "Third", "Fourth"].prefix(presses + 1))
            let rig = try Self.replied(words, answers)
            for (round, answer) in answers.enumerated().dropFirst() {
                rig.host.press(Three.commandR)
                Three.expect(rig, shows: answer, requests: round + 1, "three more, \(round)")
            }
            let line = Self.line(rig, words)
            #expect(Self.times(words.threeMore, in: line) == 1, "after \(presses) times: \(rig.host.panel?.header ?? [])")
            #expect(rig.host.panel?.header.filter { $0.contains(words.threeMore) }.count == 1, "\(rig.host.panel?.header ?? [])")
            Self.expectTheRequestIsNotShown(rig)
        }
    }

    @Test(arguments: [english, chinese], ["shorter", "短一点", "Write three different replies about lunch"])
    func aWishThePersonTypedIsShownAsTyped(_ words: Words, _ wish: String) async throws {
        try await withInterfaceLanguage(words.language) {
            let rig = try Self.replied(words, ["First", "Second"])
            rig.host.type(wish)
            rig.host.press(acceptanceShiftReturn)
            Three.expect(rig, shows: "Second", requests: 2, wish)
            let line = try #require(Self.line(rig, words), "\(rig.host.panel?.header ?? [])")
            let shown = line.dropFirst(words.refined.count)
            #expect(shown == wish || shown.hasSuffix("…") && wish.hasPrefix(shown.dropLast()) && shown.count > 20, "\(line)")
        }
    }

    @Test(arguments: [english, chinese])
    func aWishAndThreeMoreStandInTheLineOnceEachInTheirOrder(_ words: Words) async throws {
        try await withInterfaceLanguage(words.language) {
            let rig = try Self.replied(words, ["First", "Second", "Third"])
            rig.host.type("shorter")
            rig.host.press(acceptanceShiftReturn)
            Three.expect(rig, shows: "Second", requests: 2, "shorter")
            rig.host.press(Three.commandR)
            Three.expect(rig, shows: "Third", requests: 3, "three more")
            let line = try #require(Self.line(rig, words), "\(rig.host.panel?.header ?? [])")
            #expect(Self.times("shorter", in: line) == 1 && Self.times(words.threeMore, in: line) == 1, "\(line)")
            let wish = try #require(line.range(of: "shorter")), more = try #require(line.range(of: words.threeMore))
            #expect(wish.upperBound < more.lowerBound, "\(line)")
            Self.expectTheRequestIsNotShown(rig)
        }
    }
}
