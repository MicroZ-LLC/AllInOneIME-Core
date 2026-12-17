import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 2: never overwrite a store's file that could not be read. The owner's one hard rule is
/// that no user data is ever lost. A store that finds its file there but cannot read it (not JSON, cut off, no read
/// permission) must not start empty and then write that empty store over the file. Two outcomes are correct: the file
/// stays as it is and nothing is written over it, or it is moved aside under another name in the same folder (and the user
/// is told). The test accepts both and rejects only the loss: after the store is made, used and flushed, the original
/// bytes are still somewhere in the store's folder. A missing file is the control: a fresh store may write its file.
/// Everything is in temporary folders; no user file is touched.
struct Quality079StoresAcceptanceTests {
    /// What is wrong with the store's file before the store is made.
    enum Damage: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The file is there, but its bytes are not valid JSON (cut off halfway: a crash or a full disk while copied).
        case notJSON
        /// The file is there, valid, but cannot be read (permissions 000: a transient read error, or a file owned by
        /// another user after a migration).
        case noReadPermission
        /// No file at all: the control. A fresh store may write one.
        case missing
        var testDescription: String { rawValue }
    }

    /// One test's temporary folder.
    final class Place {
        let folder = TestScratch.temporary("aio-quality079-stores-\(UUID().uuidString)", isDirectory: true)

        init() throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        deinit {
            Self.allowAll(in: folder)
            try? FileManager.default.removeItem(at: folder)
        }

        /// `damage` made to the file at `url`; `valid` is what a readable file holds. The bytes on disk (nil: no file).
        /// Nil also for `noReadPermission` where the process can read a 000 file anyway (root): the caller skips then.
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

        /// Whether `original` is still on disk: at `url`, or under any other name in the folder (set aside).
        func survives(_ original: Data, at url: URL) -> Bool {
            Self.allowAll(in: folder)
            if (try? Data(contentsOf: url)) == original { return true }
            let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
            while let file = walker?.nextObject() as? URL {
                if file.standardizedFileURL != url.standardizedFileURL, (try? Data(contentsOf: file)) == original { return true }
            }
            return false
        }

        /// The names in the folder, for a failure's message.
        var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

        /// Every file and folder under `folder` readable and writable by the user again (a 000 file, a 555 folder).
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

    /// A learned.json as a user's would hold it: picks, a starting input's app, a conversation's language.
    static let learnedFile = Data("""
    {"conversations":{"quality079-earlier":{"language":"zh","last":700000000}},\
    "picks":[{"match":"#1","plugin":"github","source":"issues"},{"match":"#2","plugin":"github","source":"issues"}],\
    "typosOff":{"com.example.editor":{"app":"com.example.editor","since":700000000}}}
    """.utf8)

    // MARK: (1) LearnedStore / learned.json

    /// learned.json that could not be read survives the first learned change: made, `conversationTyped`, flushed.
    @Test(arguments: [Damage.notJSON, .missing])
    func learnedStoreNeverWritesOverAFileItCouldNotRead(_ damage: Damage) throws {
        // Failed before the fix: LearnedStore.init (Learned.swift:38) took `read` nil (`try?` on both the read and the
        // decode) as an empty store; the first change's write replaced the file.
        try Self.checkLearned(damage)
    }

    /// The same with a learned.json the process has no permission to read (000). Skipped, visibly, where the process
    /// reads a 000 file anyway (root).
    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func learnedStoreNeverWritesOverAFileItHasNoPermissionToRead() throws {
        // Failed before the fix as the case above (any read error was taken as no file).
        try Self.checkLearned(.noReadPermission)
    }

    /// Made, used, flushed; then what happened to the original told apart: kept in place (the store's saves refused, and
    /// the file reads as it was once access returns) or set aside (and the store saves again: recovered).
    static func checkLearned(_ damage: Damage) throws {
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        let prepared = try place.prepare(damage, at: url, valid: Self.learnedFile)
        if damage == .noReadPermission { try #require(prepared != nil, "setup: the 000 file is readable") }
        let store = Self.learnedStore(url)
        store.conversationTyped("quality079-new-conversation", in: .english)
        store.flush()
        guard let original = prepared else {
            // The control: with no file, a fresh store writes one, and it holds what was learned.
            #expect(Self.learnedStore(url).conversationLanguage("quality079-new-conversation") == .english)
            return
        }
        #expect(place.survives(original, at: url),
                "learned.json that could not be read (\(damage)) was replaced: the user's learned data is gone (\(place.names))")
        if (try? Data(contentsOf: url)) == original {
            // Kept in place, saves refused: once access returns, the next launch reads the user's file as it was.
            if damage == .noReadPermission {
                #expect(Self.learnedStore(url).conversationLanguage("quality079-earlier") == .chinese,
                        "kept in place, but the next launch doesn't read it")
            }
        } else {
            // Set aside: the store recovered, and its file holds what was learned since.
            #expect(Self.learnedStore(url).conversationLanguage("quality079-new-conversation") == .english,
                    "set aside, but the store didn't save what it learned after (\(place.names))")
        }
    }

    // MARK: (2) AutocompleteStore

    /// The defaults' autocomplete learning and metrics that could not be decoded survive the store's next write. The
    /// store keeps them in a key-value store (UserDefaults on the Mac), which has no read error, so "unreadable" is a value
    /// that doesn't decode; a missing value is the control.
    @Test(arguments: [Damage.notJSON, .missing])
    func autocompleteStoreNeverWritesOverValuesItCouldNotDecode(_ damage: Damage) throws {
        // Fails today: AutocompleteStore.init (Autocomplete.swift:966-971) decodes both keys with `try?` and starts empty;
        // `count` → `keepSoon`, and `flush` (Autocomplete.swift:1005-1012) writes both keys back over the old values.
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
            // Kept in place (saves refused), or set aside and the store's own value written (recovered): told apart.
            if let now = defaults.data(forKey: AutocompleteStore.metricsKey), now != metrics {
                #expect((try? JSONDecoder().decode(Autocomplete.Metrics.self, from: now))?.asked == 1,
                        "set aside, but what the store counted since isn't what it wrote")
            }
            if let now = defaults.data(forKey: AutocompleteStore.learningKey), now != learning {
                #expect((try? JSONDecoder().decode(Autocomplete.Learning.self, from: now)) != nil,
                        "set aside, but the store wrote no learning it can read")
            }
        } else {
            // The control: nothing kept before, the store writes what it counted.
            #expect(AutocompleteStore(defaults: defaults).metrics.asked == 1)
        }
    }

    // MARK: (3) The legacy picks moved in (`LearnedStore.moveIn`)

    /// `moveIn` says true ("in the file now: the shell may remove where it was") only when the file holds what was moved
    /// in. Here learned.json is there, readable, with other picks, and its replacement fails (a folder that can't be
    /// written: a full or read-only disk): the picks moved in are not in the file, so it must say false, or the shell
    /// (`LegacyLearned.move`) deletes suggestion-picks.json and the picks are lost.
    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func moveInIsNotTrueWhenTheFileStillHoldsOnlyOtherPicks() throws {
        // Fails today: moveIn (Learned.swift:170) drops `flush()`'s false, and its read-back (Learned.swift:171-172) checks
        // only the count of picks: the 3 already in the file pass for the 1 moved in.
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

    /// The same for the apps where typos couldn't be fixed: the file already lists the app, so the read-back passes, but
    /// the picks given with it were not written.
    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func moveInIsNotTrueWhenTheTyposAreThereButThePicksWereNotWritten() throws {
        // Fails today: Learned.swift:170 ignores the failed write; Learned.swift:172 passes on the typos already in the file
        // and on any count of picks >= the number moved in.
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

    /// The control for (3): a folder that can be written takes the picks, and moveIn says so.
    @Test func moveInIsTrueWhenThePicksAreWritten() throws {
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        #expect(Self.learnedStore(url).moveIn(typosOff: [], picks: [Self.pick(1), Self.pick(2), Self.pick(3)]))
        #expect(Self.learnedStore(url).moveIn(typosOff: [], picks: [Self.pick(42)]))
        #expect(Self.learnedStore(url).picks.contains(Self.pick(42)))
    }
}

/// A key-value store that keeps every value set, so that a test can look for one under any key (a value set aside).
final class RecordingKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    var keys: [String] { lock.withLock { values.keys.sorted() } }

    /// Whether `data` is the value of any key.
    func holds(_ data: Data) -> Bool { lock.withLock { values.values.contains { ($0 as? Data) == data } } }

    func data(forKey key: String) -> Data? { lock.withLock { values[key] as? Data } }
    func string(forKey key: String) -> String? { lock.withLock { values[key] as? String } }
    func bool(forKey key: String) -> Bool { lock.withLock { values[key] as? Bool ?? false } }
    func set(_ data: Data, forKey key: String) { lock.withLock { values[key] = data } }
    func set(_ string: String, forKey key: String) { lock.withLock { values[key] = string } }
    func set(_ bool: Bool, forKey key: String) { lock.withLock { values[key] = bool } }
    func removeValue(forKey key: String) { _ = lock.withLock { values.removeValue(forKey: key) } }
}

/// Whether file permissions bind this process (they don't for root): the permission cases are skipped, visibly, where not.
enum Quality079Permissions {
    static let hold: Bool = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aio-quality079-perm-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? Data("x".utf8).write(to: url)) != nil,
              (try? FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)) != nil else { return false }
        return !FileManager.default.isReadableFile(atPath: url.path)
    }()
}
