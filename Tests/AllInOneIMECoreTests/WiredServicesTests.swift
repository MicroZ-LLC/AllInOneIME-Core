import Foundation
import Testing

@testable import AllInOneIMECore

struct WiredServicesTests {
    @Test func aServiceTheSystemNeverGaveIsNamed() {
        let services = SessionServices()
        #expect(services.unwired.isSuperset(of: ["errorKind", "recordOpen", "suggestions.codingPacks", "clipboardHistory.items"]))
        #expect(!services.unwired.contains("loadSettings"))
    }

    @Test func aServiceGivenIsNot() {
        var services = SessionServices()
        services.errorKind = { _ in "" }
        services.suggestions.codingPacks = { [] }
        #expect(services.unwired.isDisjoint(with: ["errorKind", "suggestions.codingPacks"]))
        #expect(services.unwired.contains("recordOpen"))
    }
}
