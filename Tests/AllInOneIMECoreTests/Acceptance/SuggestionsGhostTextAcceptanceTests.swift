import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsGhostTextAcceptanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    final class Uptime: @unchecked Sendable {
        private let value = Locked<TimeInterval>(initialState: 1000)
        var now: TimeInterval { value.withLock { $0 } }
        func advance(_ seconds: TimeInterval) { value.withLock { $0 += seconds } }
    }

    func field(_ world: SuggestionsWorld, model: CloudModel, uptime: Uptime, app: String = SuggestionsApps.editor,
               code: Bool = false) -> SuggestionsField {
        world.config.autocompleteOnHere()
        world.config.provider = .apple
        let adjust = { (services: inout SessionServices) in
            services.converter = model.converter { world.config }
            services.uptime = { uptime.now }
            services.autocomplete = AutocompleteStore()
        }
        let field = code ? world.codeField(app: app, adjust) : world.field(app: app, adjust)
        field.host.waitsForTheCloud()
        field.host.cloudLookedUp()
        return field
    }

    func pauseEnds(_ field: SuggestionsField, _ uptime: Uptime, ghost: Bool = true) {
        uptime.advance(0.6)
        field.host.fireTimers()
        field.settle(timeout: ghost ? FakeHost.patience : 5) { field.host.ghost != nil }
    }

    @Test func rowsTakeTheGhostTextsPlace() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.aws()
            let (model, uptime) = (CloudModel { _ in "2 is the prod account." }, Uptime())
            let field = field(world, model: model, uptime: uptime)
            field.type("Account 12345678901")
            pauseEnds(field, uptime)
            #expect(field.host.ghost != nil, "autocomplete works here: \(String(describing: field.host.ghost))")
            field.type("2")
            #expect(field.settle { field.shown(["123456789012"]) == ["123456789012"] }, "\(field.rows.map(\.text))")
            #expect(field.host.ghost == nil, "rows win: \(String(describing: field.host.ghost))")
            uptime.advance(1)
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "Account 123456789012 (prod)", "Tab is the rows': \(field.document)")
        }
    }

    @Test func noGhostTextWhileRowsShow() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let (model, uptime) = (CloudModel { _ in "001 is the crash." }, Uptime())
            let field = field(world, model: model, uptime: uptime)
            field.type("See #7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            pauseEnds(field, uptime, ghost: false)
            #expect(field.host.ghost == nil, "\(String(describing: field.host.ghost))")
            uptime.advance(1)
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "See #7001", "\(field.document)")
        }
    }

    @Test func noAIContinuationInCode() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            world.addCode("python", packs: [try SuggestionsCodingAcceptanceTests.pack("python")])
            let (model, uptime) = (CloudModel { _ in "ld, how are you?" }, Uptime())
            let field = field(world, model: model, uptime: uptime, code: true)
            #expect(field.host.composer.input == .code)
            field.type("Hello wor")
            pauseEnds(field, uptime, ghost: false)
            #expect(field.host.ghost == nil && model.requests.isEmpty, "\(model.requests.count) requests")

            let prose = self.field(world, model: model, uptime: uptime, app: "com.apple.TextEdit")
            #expect(prose.host.composer.input == .language(.english))
            prose.type("Hello wor")
            pauseEnds(prose, uptime)
            #expect(prose.host.ghost != nil, "in English: autocomplete as before")
        }
    }
}
