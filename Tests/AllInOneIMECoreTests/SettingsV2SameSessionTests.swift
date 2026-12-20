import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SettingsV2SameSessionTests {
    @Test func aSwitchBackToTheAppsOwnInputInTheSameSessionTeachesNothing() async throws {
        try await withInterfaceLanguage("en") {
            let world = SettingsV2World()
            let app = SettingsV2Apps.notes
            let field = world.field(app)
            field.correct()
            for _ in 0..<2 {
                field.host.send(.blur)
                field.host.focus()
                if field.host.composer.input != .language(.chinese) { field.correct() }
                else { field.type("ok ") }
            }
            #expect(world.learnedInput(app) != .language(.chinese), "\(world.items().map(\.text))")
            #expect(!SettingsV2World.said(field).contains { $0.contains("from now on") }, "\(SettingsV2World.said(field))")
        }
    }
}
