import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 10 (7-G8, "0 edits lost at quit", the core's half): two writers in a row keep both
/// changes. The second writer is started first (`Writer.start`: a Settings window opened and read the file, an edit
/// typed but not saved yet, the Assistant's change waiting for Undo), then the first writes, then the second writes from
/// what it read before. No writer may write its stale copy over the other's change, and every value neither owns comes
/// back as the rich file has it.
///
/// The pairs are those that happen: a window open (Settings, its quit-time save, the wire's settings service) while
/// a sync run, a launch migration, the input menu, a word learned, the Assistant or an extension write the file; and
/// the other way round, Settings saving while the Assistant's change waits for Undo. Pairs whose two writers own the
/// same key (the sync run and `ICloudSync.writeConfig`: `maxTokens`) are left out: that is a conflict, not a loss.
struct Quality079SettingsWritersPairsAcceptanceTests {
    typealias Rig = Quality079SettingsWritersRig
    typealias Writer = Rig.Writer

    /// The writers that hold a copy read earlier, run second.
    static let holders: [Writer] = [.settingsSave, .settingsAppProfile, .settingsProvider, .settingsHiddenWords,
                                    .settingsQuitSave, .settingsServiceSet, .aiConfigUndo]
    /// The writers that write in between.
    static let between: [Writer] = Writer.allCases.filter { !$0.isSettings && ![.writeIfMissing, .aiConfigUndo].contains($0) }
        + [.settingsSave, .settingsAppProfile]

    static var pairs: [Pair] {
        holders.flatMap { second in between.filter { $0 != second }.map { Pair(first: $0, second: second) } }
    }

    struct Pair: Sendable, CustomTestStringConvertible {
        let first: Writer
        let second: Writer
        var testDescription: String { "\(first.rawValue) while \(second.rawValue) holds a copy" }
    }

    @Test(arguments: pairs)
    func twoWritersInARowKeepBothChanges(_ pair: Pair) throws {
        let place = try Rig.Place("pair-\(pair.first.rawValue)-\(pair.second.rawValue)",
                                  sync: [pair.first, pair.second].contains(.iCloudSyncRun))
        let before = try place.file()
        let second = try pair.second.start(place)
        try pair.first.run(place)
        try #require(pair.first.applied(try place.file(), place), "setup: \(pair.first)'s change isn't in the file")
        try second()
        let after = try #require(try? place.file() as? [String: Any], "the file is no longer a JSON object")
        #expect(pair.first.applied(after, place), "\(pair.second) wrote over \(pair.first)'s change from its stale copy")
        #expect(pair.second.applied(after, place), "\(pair.second)'s own change isn't in the file after \(pair.first)")
        // Only what the pair loses: a loss either writer makes alone is its row's in the round-trip table.
        let alone = try Set([pair.first, pair.second].flatMap(Self.lostAlone))
        let lost = Rig.lost(before, after, ownedBy: [pair.first, pair.second]).filter { !alone.contains($0) }
        #expect(lost.isEmpty, Comment(rawValue: "\(pair.first) then \(pair.second): changed or dropped what neither owns:\n" + lost.joined(separator: "\n")))
    }

    /// What `writer` changes or drops alone, on its own copy of the rich file (`Rig.lost`).
    static func lostAlone(_ writer: Writer) throws -> [String] {
        let place = try Rig.Place("alone-\(writer.rawValue)", sync: writer == .iCloudSyncRun)
        let before = try place.file()
        try writer.run(place)
        return Rig.lost(before, try place.file(), ownedBy: [writer])
    }

    // MARK: - The quit-time save in detail

    /// The quit-time save's stale copy against another writer's change INSIDE the same object: the sync run's write of
    /// an app's field (another app than the one edited) and of one switch of `redaction` (another than the one edited).
    /// Field by field (`AIConfig.merged`): neither is put back.
    @Test func aQuitTimeSaveKeepsAnotherWritersFieldOfTheSameObject() throws {
        let place = try Rig.Place("quit-same-object", sync: false)
        let store = SettingsStore(configURL: place.url)
        store.config.changeProfile(for: "com.example.alpha") { $0.typeOut = true }
        store.config.redaction.ips = true
        let quit = store.saveOnQuit()
        // Meanwhile: another writer (sync, the Assistant) changes beta's profile and another switch of redaction.
        _ = try AIConfig.applying([.app("com.example.beta", .noAI(true)), .flag(.redactionPhones, true)], at: place.url)
        quit()
        let after = try place.file()
        func at(_ path: String...) -> Any? { Rig.value(at: path, in: after) }
        #expect(at("appProfiles", "com.example.alpha", "typeOut") as? Bool == true, "the quit-time save's own edit")
        #expect(at("redaction", "ips") as? Bool == true, "the quit-time save's own edit")
        #expect(at("appProfiles", "com.example.beta", "noAI") as? Bool == true, "the other writer's app field was put back")
        #expect(at("redaction", "phones") as? Bool == true, "the other writer's switch was put back")
    }

    /// The quit-time save with the hidden-words field being edited (`words`), while a sync run added a word meanwhile:
    /// the field's edit is made on the list as the file has it at quit, so the synced word stays.
    @Test func aQuitTimeSaveOfTheHiddenWordsKeepsAWordAddedMeanwhile() throws {
        let place = try Rig.Place("quit-words", sync: false)
        let store = SettingsStore(configURL: place.url)
        let quit = store.saveOnQuit(words: (field: "Alex Chen, Sam Lee", shown: ["Alex Chen"]))
        try Config.change(at: place.url) { $0.redaction.customWords.append("Jordan Park") }
        quit()
        let words = Rig.value(at: ["redaction", "customWords"], in: try place.file()) as? [String]
        #expect(words == ["Alex Chen", "Jordan Park", "Sam Lee"], "hidden words after the quit-time save: \(words ?? [])")
    }

    /// Nothing edited: the quit-time save writes nothing, whatever another writer did meanwhile.
    @Test func aQuitTimeSaveWithNothingEditedWritesNothing() throws {
        let place = try Rig.Place("quit-nothing", sync: false)
        let quit = SettingsStore(configURL: place.url).saveOnQuit()
        try Config.change(at: place.url) { $0.menuBarIcon = false }
        let between = try Data(contentsOf: place.url)
        quit()
        #expect(try Data(contentsOf: place.url) == between, "a quit-time save with no edit rewrote the file")
    }
}
