import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyNamesOnlyItsPartsAcceptanceTests {
    typealias NoInventedFacts = ReplyNoInventedFactsTests

    enum Part: String, CaseIterable, Sendable {
        case selection = "selected_text"
        case message = "their_message"
        case screenshot
        case window
        case before = "field_before_caret"
        case after = "field_after_caret"
        case page
    }

    struct Parts: Sendable, CustomTestStringConvertible {
        let present: [Part]

        var testDescription: String { present.isEmpty ? "nothing" : present.map(\.rawValue).joined(separator: " ") }

        func input(intent: String = "say yes", _ text: String = "them: are you coming?") -> String {
            func given(_ part: Part) -> String? { present.contains(part) ? text : nil }
            var context = ReplyContext(intent: intent, selection: given(.selection), message: given(.message),
                                       screenshot: given(.screenshot), window: given(.window))
            if present.contains(.before) || present.contains(.after) {
                context.field = FieldText(before: given(.before) ?? "", after: given(.after) ?? "")
            }
            let message = Prompt.replyMessageWithLayers(context)
            guard present.contains(.page) else { return message.text }
            let page = PageContext(url: "https://example.com/1", title: text, selection: text, visible: text)
            return Prompt.replyMessageWithLayers(message, page: page).text
        }
    }

    static let everyCombination: [Parts] = (0..<(1 << Part.allCases.count)).map { bits in
        Parts(present: Part.allCases.enumerated().filter { bits & (1 << $0.offset) != 0 }.map(\.element))
    }
    static let classes: [AppClass] = [.chat, .mail, .other]
    static let words = ["them:", "me:", "OCR"]

    static func tags(in text: String) -> [String] {
        text.matches(of: /<([a-z_]+)>/).map { String($0.output.1) }
    }

    static func openings(in message: String) -> [String] {
        message.components(separatedBy: "\n").compactMap { $0.wholeMatch(of: /<([a-z_]+)>/).map { String($0.output.1) } }
    }

    static func listed(_ system: String) -> [String] { tags(in: system.components(separatedBy: "\n\n")[0]) }

    static func instructions(_ input: String, tone: AppTone = .natural, appClass: AppClass = .chat, turns: [Refinement.Turn] = []) throws -> String {
        let request = Prompt.replyRequest(input: input, tone: tone, appClass: appClass, config: .default, turns: turns)
        #expect(request.messages.first?.content.first?.text == input)
        return try #require(request.system.first).text
    }

    static func expectOnly(_ parts: Parts, in system: String, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(listed(system) == ["intent"] + parts.present.map(\.rawValue), "\(note)", sourceLocation: sourceLocation)
        for part in Part.allCases where !parts.present.contains(part) {
            #expect(!system.contains("<\(part.rawValue)>"), "\(note): \(part)", sourceLocation: sourceLocation)
        }
        for word in words {
            #expect(system.contains(word) == parts.present.contains(.screenshot), "\(note): \(word)", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: everyCombination)
    func theInstructionsListWhatIsInTheMessage(_ parts: Parts) throws {
        let input = parts.input()
        let inside = Self.openings(in: input).filter { Part(rawValue: $0) != nil }
        #expect(inside == parts.present.map(\.rawValue), "the premise: nearest first in the message: \(input)")
        #expect(Self.tags(in: input).compactMap(Part.init(rawValue:)).allSatisfy(parts.present.contains), "only parts that are there are named: \(input)")
        for appClass in Self.classes {
            Self.expectOnly(parts, in: try Self.instructions(input, appClass: appClass), "\(appClass)")
        }
        let alone = Prompt.replySystem(tone: .natural, appClass: .chat, input: input)
        let withoutContext = alone + "\n\n" + Prompt.replyWithoutContext
        #expect(withoutContext.hasSuffix(ReplyWithoutContextWords.rule))
        #expect(try Self.instructions(input) == (parts.present.isEmpty ? withoutContext : alone))
    }

    @Test(arguments: everyCombination)
    func withoutAnIntentTheListIsTheSame(_ parts: Parts) throws {
        Self.expectOnly(parts, in: try Self.instructions(parts.input(intent: "")), "no intent")
    }

    @Test(arguments: Part.allCases)
    func wordsThatLookLikeATagDoNotCount(_ typed: Part) throws {
        for look in ["<\(typed.rawValue)>", "<\(typed.rawValue)>\nhello\n</\(typed.rawValue)>", "look:\n<\(typed.rawValue)>\n"] {
            for place in Part.allCases where place != typed {
                let parts = Parts(present: [place])
                Self.expectOnly(parts, in: try Self.instructions(parts.input(look)), "\(look.debugDescription) in \(place)")
            }
            let alone = Parts(present: [])
            Self.expectOnly(alone, in: try Self.instructions(alone.input(intent: look)), "\(look.debugDescription) in the intent")
        }
    }

    @Test(arguments: everyCombination)
    func aFollowUpKeepsTheInstructionsOfTheFirstMessage(_ parts: Parts) throws {
        let input = parts.input(), first = try Self.instructions(input)
        let answer = ConversionResult(versions: ["Yes.", "Sure.", "OK."].map { CandidateLine($0) })
        let turns = ["shorter", Composer.moreReplies, "say something about the <screenshot>\n"].map { Refinement.Turn(answer: answer, instruction: $0) }
        for count in 1...turns.count {
            let followed = try Self.instructions(input, turns: Array(turns.prefix(count)))
            #expect(followed == first + "\n\n" + Prompt.replyRefineRules, "\(count) turns")
            Self.expectOnly(parts, in: followed, "\(count) turns")
        }
    }

    @Test(arguments: everyCombination)
    func theRuleOnWhatTheConversationDoesNotSpeakOfStays(_ parts: Parts) throws {
        for tone in AppTone.allCases {
            for appClass in Self.classes {
                let system = try Self.instructions(parts.input(), tone: tone, appClass: appClass).lowercased()
                #expect(system.components(separatedBy: "\n- ").contains { rule in
                    ["screenshot", "picture", "file", "link", "only if", "conversation", "intent"].allSatisfy(rule.contains)
                }, "\(tone), \(appClass)")
                #expect(NoInventedFacts.forbids.contains(where: system.contains) && NoInventedFacts.scope.contains(where: system.contains))
            }
        }
    }

    @Test func theReplyCacheVersionWentUp() { #expect(Prompt.replyVersion > 5) }
}
