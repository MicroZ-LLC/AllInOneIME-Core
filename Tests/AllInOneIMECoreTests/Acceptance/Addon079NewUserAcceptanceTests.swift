import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private func newUser() throws -> Config {
    var config = try Config.load(from: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/config.json"))
    config.uiLanguage = "en"
    return config
}

private func ownSnippet() throws -> Config {
    var config = try newUser()
    config.customCommands = [CustomCommand(name: "imessage", type: .snippet, text: "my own handle")]
    return config
}

@Suite("Addon079: a new user has no @imessage", .serialized)
struct Addon079NewUserAcceptanceTests {
    @Test("the @ list has no @imessage row")
    func list() async throws {
        let config = try newUser()
        await withInterfaceLanguage("en") {
            let user = Addon079Host(config)
            let listed = user.list()
            #expect(listed.contains("translate") && listed.contains("reportissue"), "\(listed)")
            #expect(!listed.contains("imessage"), "\(listed)")
            #expect(!user.panelText.contains("imessage"), "\(user.panelText)")
        }
    }

    @Test("searching the @ list by name or search words finds no @imessage",
          arguments: ["i", "imes", "imessage", "sms", "message", "信息", "短信", "訊息"])
    func search(query: String) async throws {
        let config = try newUser()
        await withInterfaceLanguage("en") {
            let listed = Addon079Host(config).list(query)
            #expect(!listed.contains("imessage"), "@\(query): \(listed)")
        }
    }

    @Test("typed in full it is not a command: no recipient, Contacts not read, nothing sent")
    func typed() async throws {
        let config = try newUser()
        await withInterfaceLanguage("en") {
            let user = Addon079Host(config)
            user.host.type("@imessage ")
            #expect(!user.picksRecipients, "\(user.host.composer.draft)")
            user.host.type("ann")
            user.host.press(FakeHost.enter)
            #expect(!user.picksRecipients && user.host.composer.messageRecipient == nil)
            #expect(!user.host.preedit.contains("imessage ›") && !user.host.marked.contains("imessage ›"))
            #expect(user.contactReads.withLock { $0 } == 0)
        }
    }

    @Test("the command list made from a new user's settings has no @imessage and it parses as nothing")
    func catalog() throws {
        var maker = CatalogCache()
        let commands = maker.catalog(try newUser(), plugins: [], index: .empty).commands
        #expect(commands.contains { $0.name == "translate" })
        #expect(!commands.contains { $0.name == "imessage" }, "\(commands.map(\.name))")
        #expect(Command.parse("@imessage hi", in: commands) == nil)
    }

    @Test("an own command named imessage is listed and runs as the user's own")
    func ownCommand() async throws {
        let config = try ownSnippet()
        await withInterfaceLanguage("en") {
            let user = Addon079Host(config)
            let listed = user.list("imessage")
            #expect(listed.contains("imessage"), "\(listed)")
            user.host.press(FakeHost.tab)
            user.host.press(FakeHost.enter)
            #expect(user.host.document == "my own handle", "\(user.host.document) | \(user.host.composer.draft)")
            #expect(!user.picksRecipients && user.contactReads.withLock { $0 } == 0)
        }
    }

    @Test("a free name is kept: the own command is not renamed and can be saved")
    func nameIsFree() throws {
        var config = try ownSnippet()
        #expect(config.freeBuiltinNames(taken: []).isEmpty)
        #expect(config.customCommands.map(\.name) == ["imessage"])
        let prompt = CustomCommand(name: "imessage", type: .prompt, prompt: "Write it.")
        #expect(try newUser().aiCommandProblem(prompt, editing: nil) == nil)
    }

    @Test("a plugin named imessage is listed and is not the add-on")
    func plugin() async throws {
        let config = try newUser()
        let plugin = try LibPage.installed("imessage", type: "link")
        var maker = CatalogCache()
        let commands = maker.catalog(config, plugins: [plugin], index: .empty).commands
        let found = commands.filter { $0.name == "imessage" }
        #expect(found.count == 1 && found.first?.plugin == plugin && found.first?.kind == .link, "\(found)")
        await withInterfaceLanguage("en") {
            let user = Addon079Host(config, plugins: [plugin])
            #expect(user.list("imessage").contains("imessage"))
            user.host.press(FakeHost.tab)
            #expect(!user.picksRecipients && user.contactReads.withLock { $0 } == 0)
        }
    }
}
