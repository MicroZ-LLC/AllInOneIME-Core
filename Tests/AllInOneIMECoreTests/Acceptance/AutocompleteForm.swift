import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum AutocompleteForm {
    static let opening = "<continuation>", closing = "</continuation>"
    static let before = "Can we push the deadline to"
    static let sentence = " next Wednesday?", words = " next Wednesday"
    static let sizes = [1, 4, 11, 1000]

    static func marked(_ words: String) -> String { opening + words + closing }

    static func pieces(of text: String, _ size: Int) -> [String] {
        let scalars = text.unicodeScalars
        return stride(from: 0, to: scalars.count, by: size).map { String(scalars.dropFirst($0).prefix(size)) }
    }

    private static func event(_ object: [String: Any]) throws -> Data {
        Data("data: ".utf8) + (try JSONSerialization.data(withJSONObject: object)) + Data("\n\n".utf8)
    }

    static func offered(_ pieces: [String], before: String = AutocompleteForm.before, stop: String = "end_turn") async throws -> String? {
        let chunks = try pieces.map { try event(["text": $0]) } + [event(["stop": stop])]
        let stub = StubHTTP(), model = ContinuingModel(), config = AutocompleteTests.configOn()
        stub.register(host: CloudAutocomplete.host, .init(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: chunks))
        let converter = CloudAutocomplete.converter(stub, key: CloudAutocomplete.session, model: model) { config }
        return try await converter.autocomplete(Autocomplete.Context(before: before), app: nil).text
    }

    static func expect(_ answer: String, _ shown: String?, before: String = AutocompleteForm.before,
                       sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let whole = Autocomplete.trimmed(answer, before: before)
        #expect(whole == shown, "\(answer.debugDescription)", sourceLocation: sourceLocation)
        for size in sizes {
            let read = try await offered(pieces(of: answer, size), before: before)
            #expect(read == shown, "\(answer.debugDescription) in pieces of \(size)", sourceLocation: sourceLocation)
        }
    }

    static func expectWithTheMarksAndWithout(_ answer: String, _ shown: String?, before: String = AutocompleteForm.before,
                                             sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for form in [answer, marked(answer)] { try await expect(form, shown, before: before, sourceLocation: sourceLocation) }
    }

    static func expectHoweverItComes(_ answer: String, _ shown: String?, before: String = AutocompleteForm.before,
                                     sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await expectWithTheMarksAndWithout(answer, shown, before: before, sourceLocation: sourceLocation)
        try await expectWhereverAPieceEnds(answer, shown, before: before, sourceLocation: sourceLocation)
        let tokens = AutocompleteFullStopAcceptanceTests.tokens(of: answer)
        let read = try await offered([opening] + tokens + [closing], before: before)
        let plain = try await offered(tokens, before: before)
        #expect(read == shown && plain == shown, "\(answer.debugDescription) token by token", sourceLocation: sourceLocation)
    }

    static func expectWhereverAPieceEnds(_ answer: String, _ shown: String?, before: String = AutocompleteForm.before,
                                         sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for end in answer.indices.dropFirst() {
            let (begun, rest) = (String(answer[..<end]), String(answer[end...]))
            let read = try await offered([opening + begun, rest + closing], before: before)
            let plain = try await offered([begun, rest], before: before)
            #expect(read == shown && plain == shown, "\(answer.debugDescription) with a piece that ends behind \(begun.debugDescription)",
                    sourceLocation: sourceLocation)
        }
    }

    static func expectInAField(_ answer: String, _ shown: String, before: String = AutocompleteForm.before,
                               sourceLocation: SourceLocation = #_sourceLocation) {
        let rig = ESRig(answer: answer, autocomplete: true, app: "com.apple.mail")
        rig.host.document = String(before.dropLast())
        rig.wait(0.2)
        rig.host.type(String(before.suffix(1)))
        rig.pauseEnds()
        #expect(rig.host.ghost == shown && rig.host.document == before, "\(answer.debugDescription)", sourceLocation: sourceLocation)
        rig.clock.advance(0.5)
        #expect(rig.host.press(FakeHost.tab), "\(answer.debugDescription)", sourceLocation: sourceLocation)
        #expect(rig.host.document == before + shown && rig.providerRequests.count == 1, "\(rig.host.document)", sourceLocation: sourceLocation)
    }
}

struct AutocompleteFormWalk: Equatable {
    struct Look: Equatable {
        let ghost: String?
        let field: String
        let requests: Int
        let kept: Bool
    }

    private(set) var looks: [Look] = []
    private(set) var tabTaken = false
    private(set) var notice: String?
    private(set) var asked = 0, shown = 0, failed = 0

    init(answer: String, before: String, next: String, app: String = "com.apple.mail") {
        let rig = ESRig(answer: answer, autocomplete: true, app: app)
        look(rig, app)
        rig.host.document = String(before.dropLast())
        rig.wait(0.2)
        rig.host.type(String(before.suffix(1)))
        rig.pauseEnds()
        look(rig, app)
        rig.host.type(next)
        look(rig, app)
        rig.pauseEnds()
        look(rig, app)
        rig.clock.advance(0.5)
        tabTaken = rig.host.press(FakeHost.tab)
        look(rig, app)
        notice = rig.host.noticeAlone
        let metrics = rig.host.session.services.autocomplete.metrics
        (asked, shown, failed) = (metrics.asked, metrics.shown, metrics.failed)
    }

    private mutating func look(_ rig: ESRig, _ app: String) {
        let field = rig.host.document
        let kept = rig.host.session.services.autocomplete.kept(for: Autocomplete.Context(before: field), in: app) != nil
        looks.append(Look(ghost: rig.host.ghost, field: field, requests: rig.providerRequests.count, kept: kept))
    }
}
