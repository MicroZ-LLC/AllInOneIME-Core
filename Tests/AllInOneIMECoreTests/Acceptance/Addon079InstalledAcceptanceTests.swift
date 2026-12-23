import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private func picks(_ user: Addon079Host) {
    user.host.type("@imessage")
    user.host.press(FakeHost.tab)
}

@Suite("Addon079: installed and removed", .serialized)
struct Addon079InstalledAcceptanceTests {
    @Test("installed, @imessage is in the @ list once")
    func list() async throws {
        let config = try Addon079.installed()
        await withInterfaceLanguage("en") {
            let listed = Addon079Host(config).list()
            #expect(listed.filter { $0 == "imessage" }.count == 1, "\(listed)")
        }
    }

    @Test("installed, the @ list finds it by name", arguments: ["imes", "imessage"])
    func search(query: String) async throws {
        let config = try Addon079.installed()
        await withInterfaceLanguage("en") {
            let listed = Addon079Host(config).list(query)
            #expect(listed.contains("imessage"), "\(listed)")
        }
    }

    @Test("installed, the typed command asks for a recipient from Contacts")
    func typed() async throws {
        let config = try Addon079.installed()
        await withInterfaceLanguage("en") {
            let user = Addon079Host(config)
            picks(user)
            #expect(user.picksRecipients, "\(user.host.composer.draft)")
            user.host.type("an")
            #expect(user.host.settle(timeout: 5) { user.host.composer.currentRecipients.first?.name == "Ann Lee" })
        }
    }

    @Test("removed, it is gone from the @ list and not recognised")
    func removed() async throws {
        let config = try Addon079.removed()
        await withInterfaceLanguage("en") {
            let user = Addon079Host(config)
            #expect(!user.list().contains("imessage"))
            let typing = Addon079Host(config)
            picks(typing)
            #expect(!typing.picksRecipients && typing.contactReads.withLock { $0 } == 0)
        }
    }

    @Test("installed or removed is one entry of the config, kept when written back")
    func writtenBack() throws {
        let installed = try Addon079.reread(try Addon079.installed())
        #expect(try Addon079.written(installed)[Addon079.configKey] as? [String] == ["imessage"])
        let removed = try Addon079.written(try Addon079.reread(try Addon079.removed()))
        #expect((removed[Addon079.configKey] as? [String] ?? []).isEmpty)
        var maker = CatalogCache()
        #expect(maker.catalog(installed, plugins: [], index: .empty).commands.contains { $0.name == "imessage" })
    }

    @Test("an add-on this version doesn't know does not stop the config being read")
    func unknown() throws {
        let config = try Addon079.config([Addon079.configKey: ["later", "imessage"]])
        var maker = CatalogCache()
        let names = maker.catalog(config, plugins: [], index: .empty).commands.map(\.name)
        #expect(names.contains("imessage") && !names.contains("later"), "\(names)")
    }

    @Test("synced settings take it along")
    func synced() {
        #expect(ICloudSync.category(of: Addon079.configKey) == .settings)
    }

    @Test("installed, an own command named imessage behaves as before: hidden, renamed, its name taken")
    func ownCommand() throws {
        var config = try Addon079.installed()
        config.customCommands = [CustomCommand(name: "imessage", type: .snippet, text: "my own handle")]
        var maker = CatalogCache()
        let found = maker.catalog(config, plugins: [], index: .empty).commands.filter { $0.name == "imessage" }
        #expect(found.count == 1 && found.first?.custom == nil && found.first?.kind == .message, "\(found)")
        #expect(config.freeBuiltinNames(taken: []).map(\.new) == ["myimessage"])
        let prompt = CustomCommand(name: "imessage", type: .prompt, prompt: "Write it.")
        #expect(try Addon079.installed().aiCommandProblem(prompt, editing: nil) == .nameTaken)
    }

    @Test("installed, a plugin named imessage does not take its place")
    func plugin() throws {
        let plugin = try LibPage.installed("imessage", type: "link")
        var maker = CatalogCache()
        let found = maker.catalog(try Addon079.installed(), plugins: [plugin], index: .empty).commands.filter { $0.name == "imessage" }
        #expect(found.count == 1 && found.first?.plugin == nil && found.first?.kind == .message, "\(found)")
    }
}
