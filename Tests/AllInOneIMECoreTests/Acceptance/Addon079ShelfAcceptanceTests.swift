import Foundation
import Testing
@testable import AllInOneIMECore

private let tile = CommandShelf.Tile.addon("imessage")

private func headings(_ shelf: CommandShelf) -> [CommandShelf.Heading] {
    shelf.sections.filter { $0.tiles.contains(tile) }.map(\.heading)
}

@Suite("Addon079: @imessage in the Plugins tab")
struct Addon079ShelfAcceptanceTests {
    @Test("not installed, it is offered as available, and says what it reads")
    func available() throws {
        #expect(headings(Addon079.shelf(installed: false)) == [.available])
        let addon = try #require(Addon.named("imessage"))
        #expect(!addon.notice.isEmpty)
    }

    @Test("installed, it is under Installed only")
    func installed() {
        #expect(headings(Addon079.shelf(installed: true)) == [.installed])
    }

    @Test("it is never a built-in tile", arguments: [true, false])
    func notBuiltin(installed: Bool) {
        let tiles = Addon079.shelf(installed: installed, tab: .builtin).tiles
        #expect(!tiles.isEmpty && !tiles.contains(tile) && !tiles.contains(.builtin("imessage")))
    }

    @Test("search finds it among the plugins and not among the built-ins",
          arguments: ["imessage", "@imessage", "sms", "信息", "短信", "訊息", "簡訊"], [true, false])
    func search(query: String, installed: Bool) {
        for tab in CommandShelf.Tab.allCases {
            let shelf = Addon079.shelf(installed: installed, query: query, tab: tab)
            #expect(headings(shelf) == [.plugins], "\(query) from \(tab)")
            #expect(!shelf.tiles.contains(.builtin("imessage")), "\(query)")
        }
    }

    @Test("a search for something else leaves it out")
    func otherSearch() {
        #expect(headings(Addon079.shelf(installed: false, query: "currency")).isEmpty)
    }
}
