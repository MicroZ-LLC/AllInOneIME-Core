import AllInOneIMECore
import Testing

struct WebAddressInASummaryAcceptanceTests {
    static let addresses = ["https://example.social/@user", "https://example.com/package/@scope/name"]
    static let prefixes = ["~", "#", ""]

    @Test(arguments: addresses, prefixes)
    func aWebAddressInAPluginsSummaryStaysWhole(_ address: String, _ prefix: String) {
        let shown = PanelPresenter.withTrigger("like @define, see \(address)", prefix)
        #expect(shown == "like \(prefix)define, see \(address)")
    }

    @Test(arguments: prefixes)
    func namesWithASlashBetweenThemAreAllCommands(_ prefix: String) {
        #expect(PanelPresenter.withTrigger("after @reply/@improve", prefix) == "after \(prefix)reply/\(prefix)improve")
    }
}
