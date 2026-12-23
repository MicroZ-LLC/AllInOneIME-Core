import Foundation
import Testing
@testable import AllInOneIMECore

private func item(_ shelf: PluginShelf) -> [PluginShelf.Item] {
    (shelf.installed + shelf.available).filter { $0.id == "imessage" }
}

@Suite("Addon079: @imessage in the Plugins tab")
struct Addon079ShelfAcceptanceTests {
    @Test("not installed, it is offered as available, offline, made by AllInOneIME, with no version")
    func available() throws {
        let shelf = Addon079.shelf(installed: false)
        let found = try #require(shelf.available.first { $0.id == "imessage" })
        #expect(found.state == .available)
        #expect(found.author == "AllInOneIME")
        #expect(found.version.isEmpty)
        #expect(!found.title.isEmpty && !found.summary.isEmpty)
        #expect(item(shelf).count == 1)
    }

    @Test("installed, it is under Installed with no update")
    func installed() throws {
        let shelf = Addon079.shelf(installed: true)
        let found = try #require(shelf.installed.first { $0.id == "imessage" })
        #expect(found.state == .installed)
        #expect(item(shelf).count == 1)
        #expect(item(Addon079.shelf(installed: true, installedOnly: true)).count == 1)
        #expect(item(Addon079.shelf(installed: false, installedOnly: true)).isEmpty)
    }

    @Test("search finds it among the plugins and not among the built-ins",
          arguments: ["imessage", "@imessage", "sms", "信息", "短信", "訊息", "簡訊"], [true, false])
    func search(query: String, installed: Bool) {
        for chinese in [true, false] {
            let shelf = Addon079.shelf(installed: installed, chinese: chinese, query: query)
            #expect(item(shelf).count == 1, "\(query) chinese \(chinese)")
            #expect(!shelf.builtins.contains("imessage"), "\(query): \(shelf.builtins)")
        }
    }

    @Test("a search for something else leaves it out")
    func otherSearch() {
        #expect(item(Addon079.shelf(installed: false, query: "currency")).isEmpty)
    }
}
