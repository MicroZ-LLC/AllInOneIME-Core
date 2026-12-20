import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079Round2StoresAcceptanceTests {
    typealias Place = Quality079StoresAcceptanceTests.Place

    static func learnedStore(_ url: URL) -> LearnedStore { Quality079StoresAcceptanceTests.learnedStore(url) }
    static func pick(_ n: Int) -> SuggestionPick { Quality079StoresAcceptanceTests.pick(n) }

    static func at<T>(_ now: Date, _ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.clock = FixedWallClock(now)
        return try Platform.$override.withValue(platform, operation: body)
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 folder (root): the case can't be made"))
    func aLearnedFileWhoseFolderCannotBeListedAtLaunchIsNotReplacedOnceAccessReturns() throws {
        let place = try Place()
        let url = place.folder.appendingPathComponent("learned.json")
        try Quality079StoresAcceptanceTests.learnedFile.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: place.folder.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the file is readable")
        let store = Self.learnedStore(url)
        Place.allowAll(in: place.folder)
        store.conversationTyped("quality079-new-conversation", in: .english)
        store.flush()
        #expect(place.survives(Quality079StoresAcceptanceTests.learnedFile, at: url),
                "learned.json, unreachable for a moment at launch, was replaced by an empty store (\(place.names))")
    }

    static func copies(of data: Data, in defaults: RecordingKeyValueStore, besides key: String) -> [String] {
        defaults.keys.filter { $0 != key && defaults.data(forKey: $0) == data }
    }

    @Test func theSameDamagedAutocompleteValueIsSetAsideOnceHoweverManyLaunches() {
        let defaults = RecordingKeyValueStore()
        let damaged = Data(#"{"apps":{"com.example.editor":{"stopped":tr"#.utf8)
        defaults.set(damaged, forKey: AutocompleteStore.learningKey)
        let start = Date(timeIntervalSince1970: 1_900_000_000)
        for launch in 0..<5 {
            _ = Self.at(start.addingTimeInterval(Double(launch) * 3600)) { AutocompleteStore(defaults: defaults, writeDelay: 3600) }
        }
        let copies = Self.copies(of: damaged, in: defaults, besides: AutocompleteStore.learningKey)
        #expect(copies.count <= 1, "5 launches kept \(copies.count) copies of the same value: \(copies)")
        let used = Self.at(start.addingTimeInterval(6 * 3600)) { AutocompleteStore(defaults: defaults, writeDelay: 3600) }
        used.learn { $0.restart() }
        used.flush()
        let after = Self.copies(of: damaged, in: defaults, besides: "")
        #expect(after.count == 1, "after the store wrote, the damaged value is kept \(after.count) times: \(after)")
    }

    @Test func noSetAsideAutocompleteValueIsWrittenOverByAnother() {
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

    @Test func anAutocompleteValueOfAnotherTypeIsKeptBeforeItIsReplaced() {
        let defaults = RecordingKeyValueStore()
        let text = #"{"apps":{"com.example.editor":{"stopped":true}}}"#
        defaults.set(text, forKey: AutocompleteStore.learningKey)
        let store = AutocompleteStore(defaults: defaults, writeDelay: 3600)
        store.learn { $0.restart() }
        store.flush()
        #expect(defaults.holds(text: text), "the string under \(AutocompleteStore.learningKey) was replaced and is gone (\(defaults.keys))")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func aLegacyMigrationThatFailedOnceDoesNotDuplicatePicksWhenItRunsAgain() throws {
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
        launch1.flush()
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
    func holds(text: String) -> Bool {
        keys.contains { string(forKey: $0) == text || data(forKey: $0) == Data(text.utf8) }
    }
}
