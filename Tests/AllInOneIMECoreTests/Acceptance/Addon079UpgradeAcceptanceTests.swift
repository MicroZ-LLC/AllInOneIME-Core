import Foundation
import Testing
@testable import AllInOneIMECore

private func storedUsage(_ json: String) throws -> CommandUsage {
    try JSONDecoder().decode(CommandUsage.self, from: Data(json.utf8))
}

private func offers(_ config: Config) -> Bool {
    var maker = CatalogCache()
    return maker.catalog(config, plugins: [], index: .empty).commands.contains { $0.name == "imessage" }
}

private func upgraded(_ fields: [String: Any] = [:], usage: CommandUsage = CommandUsage()) throws -> Config {
    var config = try Addon079.config(fields)
    Addon079.upgrade(&config, usage: usage)
    return try Addon079.reread(config)
}

@Suite("Addon079: the update from a version that had @imessage built in")
struct Addon079UpgradeAcceptanceTests {
    @Test("used once before the update, it stays installed")
    func used() throws {
        var usage = CommandUsage()
        usage.record("imessage")
        #expect(offers(try upgraded(usage: usage)))
    }

    @Test("used long ago, as the app stored it, it stays installed")
    func usedLongAgo() throws {
        let usage = try storedUsage(#"{"entries":{"imessage":{"score":0.02,"last":700000000}}}"#)
        #expect(offers(try upgraded(usage: usage)))
    }

    @Test("usage kept only for one app counts too")
    func usedInOneApp() throws {
        let usage = try storedUsage(#"{"entries":{},"apps":{"com.example.chat":{"imessage":{"score":1,"last":700000000}}}}"#)
        #expect(offers(try upgraded(usage: usage)))
    }

    @Test("with a place in the saved command settings, it stays installed")
    func savedSettings() throws {
        #expect(offers(try upgraded(["hiddenFromCommandList": ["imessage"]])))
    }

    @Test("never used, it is not installed")
    func neverUsed() throws {
        var usage = CommandUsage()
        usage.record("translate", in: "com.example.chat")
        #expect(!offers(try upgraded(usage: usage)))
        #expect(!offers(try upgraded()))
    }

    @Test("an own command of another name that mentions it is no use of it")
    func otherNames() throws {
        var usage = CommandUsage()
        usage.record("myimessage")
        let own: [String: Any] = ["name": "myimessage", "type": "snippet", "text": "imessage"]
        #expect(!offers(try upgraded(["customCommands": [own]], usage: usage)))
    }

    @Test("removed after the update, the old usage does not bring it back")
    func removedStaysRemoved() throws {
        var usage = CommandUsage()
        usage.record("imessage")
        var config = try Addon079.removed()
        Addon079.upgrade(&config, usage: usage)
        #expect(!offers(config))
        var later = try Addon079.reread(config)
        Addon079.upgrade(&later, usage: usage)
        #expect(!offers(later))
    }

    @Test("doing it again changes nothing")
    func again() throws {
        var usage = CommandUsage()
        usage.record("imessage")
        var config = try upgraded(usage: usage)
        let first = try Addon079.written(config)[Addon079.configKey] as? [String]
        Addon079.upgrade(&config, usage: usage)
        #expect(try Addon079.written(config)[Addon079.configKey] as? [String] == first)
        #expect(first == ["imessage"])
    }
}
