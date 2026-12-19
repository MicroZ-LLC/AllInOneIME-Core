// POSIX folder identities only: on Windows a save is bound to its read by the path alone (`LinkTarget`).
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// The review of PR #17 (0.7.9/private-file-modes) at 04618c6c: "New user's Settings save refused when config.json and
// its folder were made by another writer after Settings opened" (Platform/PrivateFiles.swift:155). Written by the test
// author for the implementer (AGENTS.md rules 11, 19 and 20). The two regression cases fail today; the controls pass.
// On release-0.7.9 this save worked.
//
// How it goes today: a fresh install has no config folder. Settings opens (`SettingsStore.read`, with `fresh`) and binds
// its save to where it found no file: a `LinkTarget` whose `folder` is nil (the folder's stat failed). Another writer of
// the process then makes the folder and config.json (an English word learned, `Config.change`, the input menu). Settings'
// next save (`save`, or `saveOnQuit`'s work) goes `AIConfig.writing` → `patchingFile(readFrom:)` →
// `readFollowingLinks(url, as: expected)`, whose `isPlace` compares the folder found now with nil: refused (EAGAIN).
// Settings shows "Couldn't save", and `rollBack` drops the edit.
//
// What these tests ask: an edit made in Settings on a fresh install is saved into the file another writer made there
// meanwhile (that writer's change kept, the edit added). PR #17's protection stays: a folder link on the path switched
// to another folder between Settings' read and its save is still refused, and the other folder's file keeps its bytes.

struct Round8NewUserSaveAfterFolderMadeTests {
    static var fm: FileManager { .default }

    /// How Settings saves.
    enum Save: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// `save()`: each change of the window's.
        case save
        /// `saveOnQuit()`'s work: what wasn't saved when the window closes.
        case onQuit
        var testDescription: String { rawValue }
    }

    /// A folder of the test's own (made), in which the config folder is not made yet.
    static func root(_ name: String) throws -> URL {
        let url = TestScratch.temporary("round8-\(name)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func saving(_ store: SettingsStore, _ save: Save) {
        switch save {
        case .save: store.save()
        case .onQuit: store.saveOnQuit()()
        }
    }

    static func text(_ url: URL) -> String { String(decoding: (try? Data(contentsOf: url)) ?? Data(), as: UTF8.self) }

    /// The edit made in Settings: a `maxTokens` no new user's settings have.
    static let edited = 1537

    // MARK: - The regression

    /// A fresh install: no config folder. Settings opens (a new user's settings); another writer then makes the folder and
    /// config.json (`Config.change`: `typeOut` on); the user's edit (`maxTokens`) is saved. After it: no save error, and
    /// the file holds both the edit and the other writer's change. (Fails today, both ways of saving: the save is refused,
    /// "Couldn't save" (EAGAIN), and the file lacks the edit.)
    @Test(arguments: Save.allCases)
    func aNewUsersEditIsSavedAfterAnotherWriterMadeTheFolderAndFile(_ save: Save) throws {
        let config = try Self.root("made-\(save.rawValue)").appendingPathComponent("allinoneime/config.json")
        let store = SettingsStore(configURL: config, fresh: { .fresh })
        try #require(store.canSave && !Self.fm.fileExists(atPath: config.deletingLastPathComponent().path),
                     "setup: Settings didn't open a new user's settings without a folder (\(String(describing: store.loadError)))")
        try #require(store.config.maxTokens != Self.edited && !store.config.typeOut, "setup: a new user's settings have the values used")

        try Config.change(at: config) { $0.typeOut = true }  // another writer: the folder and file made
        try #require(Self.fm.fileExists(atPath: config.path), "setup: the other writer made no config.json")

        store.config.maxTokens = Self.edited
        Self.saving(store, save)

        if save == .save {
            #expect(store.saveError == nil, "the new user's save was refused: \(store.saveError ?? "")")
            #expect(store.config.maxTokens == Self.edited, "Settings dropped the edit (rolled back to \(store.config.maxTokens))")
        }
        let saved = try Config.load(from: config)
        #expect(saved.maxTokens == Self.edited, "config.json lacks the edit: \(Self.text(config))")
        #expect(saved.typeOut, "the other writer's change is gone: \(Self.text(config))")
    }

    // MARK: - Controls (pass today)

    /// The folder there from the start (no file): Settings opens, another writer makes config.json, the edit is saved
    /// into it, the other writer's change kept.
    @Test(arguments: Save.allCases)
    func aNewUsersEditIsSavedWhenTheFolderWasThereFromTheStart(_ save: Save) throws {
        let config = try Self.root("there-\(save.rawValue)").appendingPathComponent("allinoneime/config.json")
        try Self.fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        let store = SettingsStore(configURL: config, fresh: { .fresh })
        try #require(store.canSave, "setup: Settings can't save (\(String(describing: store.loadError)))")

        try Config.change(at: config) { $0.typeOut = true }
        store.config.maxTokens = Self.edited
        Self.saving(store, save)

        if save == .save { #expect(store.saveError == nil, "the save was refused: \(store.saveError ?? "")") }
        let saved = try Config.load(from: config)
        #expect(saved.maxTokens == Self.edited && saved.typeOut, "config.json doesn't hold both changes: \(Self.text(config))")
    }

    /// Only the folder made meanwhile (another of the core's files written in it), no config.json: the save makes the
    /// file there, whole.
    @Test(arguments: Save.allCases)
    func aNewUsersEditIsSavedWhenOnlyTheFolderWasMadeMeanwhile(_ save: Save) throws {
        let config = try Self.root("folder-\(save.rawValue)").appendingPathComponent("allinoneime/config.json")
        let store = SettingsStore(configURL: config, fresh: { .fresh })
        try #require(store.canSave, "setup: Settings can't save (\(String(describing: store.loadError)))")

        try SystemFileOps.createPrivateFolder(at: config.deletingLastPathComponent())
        try SystemFileOps().writePrivate(Data("{}".utf8), to: config.deletingLastPathComponent().appendingPathComponent("state.json"))
        store.config.maxTokens = Self.edited
        Self.saving(store, save)

        if save == .save { #expect(store.saveError == nil, "the save was refused: \(store.saveError ?? "")") }
        #expect((try? Config.load(from: config))?.maxTokens == Self.edited, "config.json lacks the edit: \(Self.text(config))")
    }

    /// PR #17's protection: the config folder is a link to an empty profile A (`allinoneime` → `profiles/a`); Settings
    /// opens there (a new user's settings); the link is switched to profile B, whose config.json is there; the edit is
    /// saved. It is refused (`save` says so), B keeps its bytes, and nothing is made in A.
    @Test(arguments: Save.allCases)
    func aSaveIsStillRefusedWhenTheFolderLinkWasSwitchedToAnotherProfile(_ save: Save) throws {
        let root = try Self.root("switched-\(save.rawValue)")
        let profiles = root.appendingPathComponent("profiles", isDirectory: true)
        let folderA = profiles.appendingPathComponent("a", isDirectory: true), folderB = profiles.appendingPathComponent("b", isDirectory: true)
        for folder in [folderA, folderB] { try Self.fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        let fileB = folderB.appendingPathComponent("config.json")
        let bytesB = Data(#"{"maxTokens": 4321, "provider": "openai"}"#.utf8)
        try bytesB.write(to: fileB)
        let link = root.appendingPathComponent("allinoneime")
        try Self.fm.createSymbolicLink(atPath: link.path, withDestinationPath: "profiles/a")
        let config = link.appendingPathComponent("config.json")

        let store = SettingsStore(configURL: config, fresh: { .fresh })
        try #require(store.canSave && store.config.maxTokens != 4321, "setup: Settings didn't open A's new-user settings")
        try Self.fm.removeItem(at: link)
        try Self.fm.createSymbolicLink(atPath: link.path, withDestinationPath: "profiles/b")

        store.config.maxTokens = Self.edited
        Self.saving(store, save)

        #expect((try? Data(contentsOf: fileB)) == bytesB, "B, switched to after Settings read A, got the edit: \(Self.text(fileB))")
        #expect(!Self.fm.fileExists(atPath: folderA.appendingPathComponent("config.json").path), "a file was made in A through B's link")
        if save == .save { #expect(store.saveError != nil, "the save into the switched profile says it worked") }
    }
}
#endif
