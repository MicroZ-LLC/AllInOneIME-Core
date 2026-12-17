import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 2, round 2: reproductions of the outside review of the store fixes (row2/review-gpt.md),
/// findings 1, 7, 8 and 10, for the local stores. As in round 1: no user data is ever lost, and a store never writes over
/// what it could not read. Everything in temporary folders and an in-memory key-value store.
struct Quality079Round2StoresAcceptanceTests {
    typealias Place = Quality079StoresAcceptanceTests.Place

    static func learnedStore(_ url: URL) -> LearnedStore { Quality079StoresAcceptanceTests.learnedStore(url) }
    static func pick(_ n: Int) -> SuggestionPick { Quality079StoresAcceptanceTests.pick(n) }

    /// The platform of the caller, with its clock at `now` (`Platform.$override`: this test's task only).
    static func at<T>(_ now: Date, _ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.clock = FixedWallClock(now)
        return try Platform.$override.withValue(platform, operation: body)
    }

    // MARK: Finding 1: a file whose folder can't be listed is not a missing file

    /// learned.json is there, but its folder can't be searched when the store is made (permissions; a volume not ready).
    /// That is not "no file": once access returns, the first save must not replace the user's file.
    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 folder (root): the case can't be made"))
    func aLearnedFileWhoseFolderCannotBeListedAtLaunchIsNotReplacedOnceAccessReturns() throws {
        // Fails today: StoreFile.read (StoreFile.swift:24-26) asks `fileExists` after the read failed, which is false too
        // when the folder can't be searched, so the file is `.missing` and the store is writable (Learned.swift:41-43).
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        try Quality079StoresAcceptanceTests.learnedFile.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: place.folder.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the file is readable")
        let store = Self.learnedStore(url)
        Place.allowAll(in: place.folder)  // access returns
        store.conversationTyped("quality079-new-conversation", in: .english)
        store.flush()
        #expect(place.survives(Quality079StoresAcceptanceTests.learnedFile, at: url),
                "learned.json, unreachable for a moment at launch, was replaced by an empty store (\(place.names))")
    }

    // MARK: Finding 7: bounded side copies, never one over another

    /// The keys other than `key` whose value is `data`.
    static func copies(of data: Data, in defaults: RecordingKeyValueStore, besides key: String) -> [String] {
        defaults.keys.filter { $0 != key && defaults.data(forKey: $0) == data }
    }

    /// The same damaged value, found at each of many launches before the store writes again (autocomplete not used): kept
    /// once, not once per launch.
    @Test func theSameDamagedAutocompleteValueIsSetAsideOnceHoweverManyLaunches() {
        // Fails today: AutocompleteStore.kept (AutocompleteStore+Kept.swift:12-18) copies the value to a new key at every
        // init that finds it, without looking for a copy already made.
        let defaults = RecordingKeyValueStore()
        let damaged = Data(#"{"apps":{"com.example.editor":{"stopped":tr"#.utf8)
        defaults.set(damaged, forKey: AutocompleteStore.learningKey)
        let start = Date(timeIntervalSince1970: 1_900_000_000)
        for launch in 0..<5 {
            _ = Self.at(start.addingTimeInterval(Double(launch) * 3600)) { AutocompleteStore(defaults: defaults, writeDelay: 3600) }
        }
        let copies = Self.copies(of: damaged, in: defaults, besides: AutocompleteStore.learningKey)
        #expect(copies.count <= 1, "5 launches kept \(copies.count) copies of the same value: \(copies)")
        // Then a launch whose store writes (autocomplete used): the value is still kept, and still once.
        let used = Self.at(start.addingTimeInterval(6 * 3600)) { AutocompleteStore(defaults: defaults, writeDelay: 3600) }
        used.learn { $0.restart() }
        used.flush()
        let after = Self.copies(of: damaged, in: defaults, besides: "")
        #expect(after.count == 1, "after the store wrote, the damaged value is kept \(after.count) times: \(after)")
    }

    /// Many different damaged values set aside at one time (a clock that stands still or was set back): each kept, none
    /// written over another.
    @Test func noSetAsideAutocompleteValueIsWrittenOverByAnother() {
        // Fails today: AutocompleteStore+Kept.swift:14-17 tries 100 names for one time and then writes the 100th again.
        let defaults = RecordingKeyValueStore()
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        let values = (1...101).map { Data(#"{"asked":\#($0),"sho"#.utf8) }
        for value in values {
            defaults.set(value, forKey: AutocompleteStore.metricsKey)
            _ = Self.at(now) { AutocompleteStore(defaults: defaults, writeDelay: 3600) }
        }
        let lost = values.indices.filter { !defaults.holds(values[$0]) }.map { $0 + 1 }
        #expect(lost.isEmpty, "damaged values set aside and then written over by another: \(lost)")
    }

    // MARK: Finding 8: a value of another type under the key

    /// A value of another type under the store's key (a string: a hand edit, `defaults write`, another version) reads as
    /// no value, but it is the user's: kept before the store writes its own over it.
    @Test func anAutocompleteValueOfAnotherTypeIsKeptBeforeItIsReplaced() {
        // Fails today: AutocompleteStore+Kept.swift:10 asks `data(forKey:)`, nil for a string, and `flush`
        // (Autocomplete.swift:1007-1008) sets the key without keeping it.
        let defaults = RecordingKeyValueStore()
        let text = #"{"apps":{"com.example.editor":{"stopped":true}}}"#
        defaults.set(text, forKey: AutocompleteStore.learningKey)
        let store = AutocompleteStore(defaults: defaults, writeDelay: 3600)
        store.learn { $0.restart() }
        store.flush()
        #expect(defaults.holds(text: text), "the string under \(AutocompleteStore.learningKey) was replaced and is gone (\(defaults.keys))")
    }

    // MARK: Finding 10: a migration run again doesn't duplicate picks

    /// A migration whose write failed (a folder that couldn't be written) says false, so the legacy picks stay where they
    /// were; a later ordinary save then writes them, and the next launch moves them in again. They are there once.
    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func aLegacyMigrationThatFailedOnceDoesNotDuplicatePicksWhenItRunsAgain() throws {
        // Fails today: moveIn (Learned.swift:166-180) puts the picks before those kept with no check that they are there
        // already; the failed first run left them in memory, and the save after wrote them.
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        #expect(Self.learnedStore(url).moveIn(typosOff: [], picks: [Self.pick(1)]), "setup: an earlier pick in the file")
        let legacy = [Self.pick(7), Self.pick(8)]
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place.folder.path)
        try #require(!FileManager.default.isWritableFile(atPath: place.folder.path), "setup: the 555 folder is writable")
        let launch1 = Self.learnedStore(url)
        #expect(!launch1.moveIn(typosOff: [], picks: legacy), "setup: the failed write says false")
        Place.allowAll(in: place.folder)
        launch1.conversationTyped("quality079-later", in: .english)
        launch1.flush()  // an ordinary save, later in the same run
        // A migration that failed has no effect: the ordinary save doesn't write the legacy picks (they are still only
        // where they were, for the next launch).
        let saved = Self.learnedStore(url).picks
        #expect(!saved.contains(Self.pick(7)) && !saved.contains(Self.pick(8)),
                "the failed migration's picks were saved later anyway: \(saved.map(\.match))")
        let launch2 = Self.learnedStore(url)
        #expect(launch2.moveIn(typosOff: [], picks: legacy), "the second migration")
        let picks = Self.learnedStore(url).picks
        for pick in legacy {
            #expect(picks.filter { $0 == pick }.count == 1, "\(pick.match) is in learned.json \(picks.filter { $0 == pick }.count) times")
        }
    }
}

extension RecordingKeyValueStore {
    /// Whether `text` is kept under any key: as a string, or as its bytes.
    func holds(text: String) -> Bool {
        keys.contains { string(forKey: $0) == text || data(forKey: $0) == Data(text.utf8) }
    }
}
