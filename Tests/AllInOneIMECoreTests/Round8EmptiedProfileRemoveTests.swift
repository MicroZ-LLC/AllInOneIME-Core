import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Round8EmptiedProfileRemoveTests {
    static let apps = #"""
    { "appProfiles" : {
        "com.example.alpha" : { "noAI" : true, "//" : "why" },
        "com.example.beta" : { "typeOut" : true, "later" : "kept" }
    } }
    """#

    func file(_ text: String = Self.apps) throws -> URL {
        let url = TestScratch.temporary("round8-emptied-profile-\(UUID().uuidString).json")
        try Data(text.utf8).write(to: url)
        return url
    }

    func profile(_ url: URL, _ app: String) throws -> [String: Any]? {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return (json?["appProfiles"] as? [String: Any])?[app] as? [String: Any]
    }

    @Test func removeOfAProfileEmptiedInSettingsTakesItOut() throws {
        let url = try file()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(configURL: url)
        store.changeProfile("com.example.alpha") { $0.noAI = nil }
        let left = try #require(try profile(url, "com.example.alpha"), "precondition: the emptied entry keeps its note")
        #expect(left["noAI"] == nil && left["//"] as? String == "why")
        #expect(store.config.appProfiles["com.example.alpha"] != nil, "precondition: listed as an empty profile")

        store.removeProfile("com.example.alpha")
        #expect(store.saveError == nil)
        #expect(try profile(url, "com.example.alpha") == nil, "Remove left the emptied entry in the file")
        #expect(store.config.appProfiles["com.example.alpha"] == nil, "Remove left the app in Per-App Settings")
        #expect(SettingsStore(configURL: url).config.appProfiles["com.example.alpha"] == nil, "a new window lists it again")
        let beta = try #require(try profile(url, "com.example.beta"))
        #expect(beta["typeOut"] as? Bool == true && beta["later"] as? String == "kept")
    }

    @Test func removeOfAProfileTheAssistantEmptiedTakesItOut() throws {
        let url = try file()
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try AIConfig.applying([.app("com.example.alpha", .noAI(false))], at: url, now: Date(timeIntervalSince1970: 0))
        #expect(try profile(url, "com.example.alpha")?["//"] as? String == "why", "precondition: the note stays")
        let store = SettingsStore(configURL: url)
        #expect(store.config.appProfiles["com.example.alpha"] != nil, "precondition: listed as an empty profile")

        store.removeProfile("com.example.alpha")
        #expect(store.saveError == nil)
        #expect(try profile(url, "com.example.alpha") == nil, "Remove left the emptied entry in the file")
        #expect(store.config.appProfiles["com.example.alpha"] == nil, "Remove left the app in Per-App Settings")
        #expect(SettingsStore(configURL: url).config.appProfiles["com.example.alpha"] == nil, "a new window lists it again")
        #expect(try profile(url, "com.example.beta")?["later"] as? String == "kept")
    }

    @Test func removeOfAnEntryWithOnlyUnknownFieldsTakesItOut() throws {
        let url = try file(#"{ "appProfiles" : { "com.example.alpha" : { "futureSwitch" : true }, "com.example.beta" : { "typeOut" : true } } }"#)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(configURL: url)
        #expect(store.config.appProfiles["com.example.alpha"] != nil, "precondition: listed as an empty profile")

        store.removeProfile("com.example.alpha")
        #expect(try profile(url, "com.example.alpha") == nil, "Remove left the entry in the file")
        #expect(store.config.appProfiles["com.example.alpha"] == nil, "Remove left the app in Per-App Settings")
        #expect(try profile(url, "com.example.beta")?["typeOut"] as? Bool == true)
    }

    @Test func removeOfTheOnlyListedEmptiedProfileKeepsTheEntriesLeftOutOnRead() throws {
        let url = try file(#"{ "appProfiles" : { "com.example.alpha" : { "//" : "why" }, "not a bundle id" : { "noAI" : true } } }"#)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(configURL: url)
        #expect(store.config.appProfiles["com.example.alpha"] != nil, "precondition: listed as an empty profile")

        store.removeProfile("com.example.alpha")
        #expect(try profile(url, "com.example.alpha") == nil, "Remove left the entry in the file")
        #expect(store.config.appProfiles["com.example.alpha"] == nil, "Remove left the app in Per-App Settings")
        #expect(try profile(url, "not a bundle id")?["noAI"] as? Bool == true, "an entry this version left out on read went")
    }

    @Test func removeOfAProfileWithSettingsLeftTakesItOut() throws {
        let url = try file()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(configURL: url)
        store.removeProfile("com.example.alpha")
        #expect(try profile(url, "com.example.alpha") == nil)
        #expect(store.config.appProfiles["com.example.alpha"] == nil)
        let beta = try #require(try profile(url, "com.example.beta"))
        #expect(beta["typeOut"] as? Bool == true && beta["later"] as? String == "kept")
    }

    @Test func unknownFieldsOfAProfileNotRemovedStay() throws {
        let url = try file(#"{ "appProfiles" : { "com.example.alpha" : { "noAI" : true, "//" : "why" }, "#
            + #""com.example.beta" : { "typeOut" : true, "later" : "kept" }, "com.example.gamma" : { "noAI" : true } } }"#)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(configURL: url)
        store.changeProfile("com.example.alpha") { $0.noAI = nil }
        store.changeProfile("com.example.beta") { $0.typeOut = false }
        store.removeProfile("com.example.gamma")
        #expect(try profile(url, "com.example.gamma") == nil)
        #expect(try profile(url, "com.example.alpha")?["//"] as? String == "why", "an emptied profile not removed keeps its note")
        let beta = try #require(try profile(url, "com.example.beta"))
        #expect(beta["typeOut"] as? Bool == false && beta["later"] as? String == "kept")
    }
}
