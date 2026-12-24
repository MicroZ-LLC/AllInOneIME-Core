import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079StoresAcceptanceTests {
    enum Damage: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case notJSON
        case noReadPermission
        case missing
        var testDescription: String { rawValue }
    }

    final class Place {
        let folder = TestScratch.temporary("aio-quality079-stores-\(UUID().uuidString)", isDirectory: true)

        init() throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        deinit {
            Self.allowAll(in: folder)
            try? FileManager.default.removeItem(at: folder)
        }

        func prepare(_ damage: Damage, at url: URL, valid: Data) throws -> Data? {
            switch damage {
            case .missing:
                return nil
            case .notJSON:
                let cut = valid.prefix(valid.count / 2)
                try cut.write(to: url)
                #expect((try? JSONSerialization.jsonObject(with: cut)) == nil, "the damaged bytes still parse (setup)")
                return cut
            case .noReadPermission:
                try valid.write(to: url)
                try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
                return FileManager.default.isReadableFile(atPath: url.path) ? nil : valid
            }
        }

        func survives(_ original: Data, at url: URL) -> Bool {
            Self.allowAll(in: folder)
            if (try? Data(contentsOf: url)) == original { return true }
            let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
            while let file = walker?.nextObject() as? URL {
                if file.standardizedFileURL != url.standardizedFileURL, (try? Data(contentsOf: file)) == original { return true }
            }
            return false
        }

        var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

        static func allowAll(in folder: URL) {
            let files = FileManager.default
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            let walker = files.enumerator(at: folder, includingPropertiesForKeys: nil)
            while let file = walker?.nextObject() as? URL {
                var isFolder: ObjCBool = false
                _ = files.fileExists(atPath: file.path, isDirectory: &isFolder)
                try? files.setAttributes([.posixPermissions: isFolder.boolValue ? 0o700 : 0o600], ofItemAtPath: file.path)
            }
        }
    }

    static func pick(_ n: Int) -> SuggestionPick { SuggestionPick(plugin: "github", source: "issues", match: "#\(n)") }

    static func learnedStore(_ url: URL) -> LearnedStore {
        LearnedStore(file: url, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
    }

    static let learnedFile = Data("""
    {"conversations":{"quality079-earlier":{"language":"zh","last":700000000}},\
    "picks":[{"match":"#1","plugin":"github","source":"issues"},{"match":"#2","plugin":"github","source":"issues"}],\
    "typosOff":{"com.example.editor":{"app":"com.example.editor","since":700000000}}}
    """.utf8)

    @Test(arguments: [Damage.notJSON, .missing])
    func learnedStoreNeverWritesOverAFileItCouldNotRead(_ damage: Damage) throws {
        try Self.checkLearned(damage)
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func learnedStoreNeverWritesOverAFileItHasNoPermissionToRead() throws {
        try Self.checkLearned(.noReadPermission)
    }

    static func checkLearned(_ damage: Damage) throws {
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        let prepared = try place.prepare(damage, at: url, valid: Self.learnedFile)
        if damage == .noReadPermission { try #require(prepared != nil, "setup: the 000 file is readable") }
        let store = Self.learnedStore(url)
        store.conversationTyped("quality079-new-conversation", in: .english)
        store.flush()
        guard let original = prepared else {
            #expect(Self.learnedStore(url).conversationLanguage("quality079-new-conversation") == .english)
            return
        }
        #expect(place.survives(original, at: url),
                "learned.json that could not be read (\(damage)) was replaced: the user's learned data is gone (\(place.names))")
        if (try? Data(contentsOf: url)) == original {
            if damage == .noReadPermission {
                #expect(Self.learnedStore(url).conversationLanguage("quality079-earlier") == .chinese,
                        "kept in place, but the next launch doesn't read it")
            }
        } else {
            #expect(Self.learnedStore(url).conversationLanguage("quality079-new-conversation") == .english,
                    "set aside, but the store didn't save what it learned after (\(place.names))")
        }
    }

    @Test(arguments: [Damage.notJSON, .missing])
    func autocompleteStoreNeverWritesOverValuesItCouldNotDecode(_ damage: Damage) throws {
        let defaults = RecordingKeyValueStore()
        let learning = Data(#"{"apps":{"com.example.editor":{"stopped":true,"declines":[1,2,3]"#.utf8)
        let metrics = Data(#"{"asked":4012,"shown":1999,"accep"#.utf8)
        if damage == .notJSON {
            defaults.set(learning, forKey: AutocompleteStore.learningKey)
            defaults.set(metrics, forKey: AutocompleteStore.metricsKey)
        }
        let store = AutocompleteStore(defaults: defaults, writeDelay: 3600)
        store.count { $0.asked += 1 }
        store.flush()
        if damage == .notJSON {
            #expect(defaults.holds(learning), "the autocomplete learning that didn't decode was written over (\(defaults.keys))")
            #expect(defaults.holds(metrics), "the autocomplete metrics that didn't decode were written over (\(defaults.keys))")
            if let now = defaults.data(forKey: AutocompleteStore.metricsKey), now != metrics {
                #expect((try? JSONDecoder().decode(Autocomplete.Metrics.self, from: now))?.asked == 1,
                        "set aside, but what the store counted since isn't what it wrote")
            }
            if let now = defaults.data(forKey: AutocompleteStore.learningKey), now != learning {
                #expect((try? JSONDecoder().decode(Autocomplete.Learning.self, from: now)) != nil,
                        "set aside, but the store wrote no learning it can read")
            }
        } else {
            #expect(AutocompleteStore(defaults: defaults).metrics.asked == 1)
        }
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func moveInIsNotTrueWhenTheFileStillHoldsOnlyOtherPicks() throws {
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        let before = Self.learnedStore(url)
        #expect(before.moveIn(typosOff: [], picks: [Self.pick(1), Self.pick(2), Self.pick(3)]), "setup: the file holds 3 picks")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place.folder.path)
        try #require(!FileManager.default.isWritableFile(atPath: place.folder.path), "setup: the 555 folder is writable")
        let store = Self.learnedStore(url)
        let moved = store.moveIn(typosOff: [], picks: [Self.pick(42)])
        Place.allowAll(in: place.folder)
        let kept = Self.learnedStore(url).picks
        #expect(!moved || kept.contains(Self.pick(42)),
                "moveIn said the legacy picks are in learned.json, but the file has \(kept.map(\.match)): the shell would delete them")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func moveInIsNotTrueWhenTheTyposAreThereButThePicksWereNotWritten() throws {
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        let before = Self.learnedStore(url)
        #expect(before.moveIn(typosOff: ["com.example.editor"], picks: [Self.pick(1), Self.pick(2)]), "setup")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place.folder.path)
        try #require(!FileManager.default.isWritableFile(atPath: place.folder.path), "setup: the 555 folder is writable")
        let moved = Self.learnedStore(url).moveIn(typosOff: ["com.example.editor"], picks: [Self.pick(7), Self.pick(8)])
        Place.allowAll(in: place.folder)
        let kept = Self.learnedStore(url).picks
        #expect(!moved || (kept.contains(Self.pick(7)) && kept.contains(Self.pick(8))),
                "moveIn said true, but learned.json has \(kept.map(\.match))")
    }

    @Test func moveInIsTrueWhenThePicksAreWritten() throws {
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        #expect(Self.learnedStore(url).moveIn(typosOff: [], picks: [Self.pick(1), Self.pick(2), Self.pick(3)]))
        #expect(Self.learnedStore(url).moveIn(typosOff: [], picks: [Self.pick(42)]))
        #expect(Self.learnedStore(url).picks.contains(Self.pick(42)))
    }
}

final class RecordingKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    var keys: [String] { lock.withLock { values.keys.sorted() } }

    func holds(_ data: Data) -> Bool { lock.withLock { values.values.contains { ($0 as? Data) == data } } }

    func data(forKey key: String) -> Data? { lock.withLock { values[key] as? Data } }
    func string(forKey key: String) -> String? { lock.withLock { values[key] as? String } }
    func bool(forKey key: String) -> Bool { lock.withLock { values[key] as? Bool ?? false } }
    func set(_ data: Data, forKey key: String) { lock.withLock { values[key] = data } }
    func set(_ string: String, forKey key: String) { lock.withLock { values[key] = string } }
    func set(_ bool: Bool, forKey key: String) { lock.withLock { values[key] = bool } }
    func removeValue(forKey key: String) { _ = lock.withLock { values.removeValue(forKey: key) } }
}

enum Quality079Permissions {
    static let hold: Bool = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aio-quality079-perm-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? Data("x".utf8).write(to: url)) != nil,
              (try? FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)) != nil else { return false }
        return !FileManager.default.isReadableFile(atPath: url.path)
    }()
}
