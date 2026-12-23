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
        let host = "form-\(UUID().uuidString.lowercased()).example"
        let chunks = try pieces.map {
            try event(["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": $0]])
        } + [event(["type": "message_delta", "delta": ["stop_reason": stop]])]
        StubURLProtocol.register(host: host, .init(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: chunks))
        var config = Config.default
        config.provider = .anthropic
        config.anthropic = ProviderSettings(model: "claude-haiku-5-5", baseURL: "https://\(host)")
        let converter = AutocompleteTests.stubbed(config, model: ContinuingModel())
        return try await converter.autocomplete(Autocomplete.Context(before: before), app: nil).text
    }

    static func offeredOnDevice(_ answer: String, before: String) async throws -> String? {
        let scalars = answer.unicodeScalars
        return try await offeredOnDevice(scalars.indices.map { String(scalars[...$0]) }, before: before)
    }

    static func offeredOnDevice(_ soFar: [String], before: String) async throws -> String? {
        var config = Config.default
        config.provider = .apple
        let own = config, model = StubAppleModel(answer: soFar)
        return try await Converter(loadConfig: { own }, appleModel: model).autocomplete(Autocomplete.Context(before: before), app: nil).text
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

    static func expectOnDeviceToo(_ answer: String, _ shown: String?, before: String = AutocompleteForm.before,
                                  sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for form in [answer, marked(answer)] { try await expect(form, shown, before: before, sourceLocation: sourceLocation) }
        let whole = try await offeredOnDevice([answer], before: before)
        let read = try await offeredOnDevice(answer, before: before)
        #expect(whole == shown && read == shown, "\(answer.debugDescription) on the device", sourceLocation: sourceLocation)
    }

    static func expectHoweverItComes(_ answer: String, _ shown: String?, before: String = AutocompleteForm.before,
                                     sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await expectOnDeviceToo(answer, shown, before: before, sourceLocation: sourceLocation)
        try await expectWhereverAPieceEnds(answer, shown, before: before, sourceLocation: sourceLocation)
        let tokens = AutocompleteFullStopAcceptanceTests.tokens(of: answer)
        let read = try await offered([opening] + tokens + [closing], before: before)
        let onDevice = try await offeredOnDevice(tokens.indices.map { tokens[...$0].joined() }, before: before)
        #expect(read == shown && onDevice == shown, "\(answer.debugDescription) token by token", sourceLocation: sourceLocation)
    }

    static func expectWhereverAPieceEnds(_ answer: String, _ shown: String?, before: String = AutocompleteForm.before,
                                         sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for end in answer.indices.dropFirst() {
            let (begun, rest) = (String(answer[..<end]), String(answer[end...]))
            let read = try await offered([opening + begun, rest + closing], before: before)
            let onDevice = try await offeredOnDevice([begun, answer], before: before)
            #expect(read == shown && onDevice == shown, "\(answer.debugDescription) with a piece that ends behind \(begun.debugDescription)",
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
