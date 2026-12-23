import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum AutocompleteForm {
    static let opening = "<continuation>", closing = "</continuation>"
    static let before = "Can we push the deadline to"
    static let sentence = " next Wednesday?", words = " next Wednesday"

    static func marked(_ words: String) -> String { opening + words + closing }

    static func pieces(of text: String, _ size: Int) -> [String] {
        stride(from: 0, to: text.count, by: size).map { String(text.dropFirst($0).prefix(size)) }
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
