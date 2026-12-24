#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Round8NewUserSaveAfterFolderMadeTests {
    static var fm: FileManager { .default }

    enum Save: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case save
        case onQuit
        var testDescription: String { rawValue }
    }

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

    static let edited = 1537

    @Test(arguments: Save.allCases)
    func aNewUsersEditIsSavedAfterAnotherWriterMadeTheFolderAndFile(_ save: Save) throws {
        let config = try Self.root("made-\(save.rawValue)").appendingPathComponent("allinoneime/config.json")
        let store = SettingsStore(configURL: config, fresh: { .fresh })
        try #require(store.canSave && !Self.fm.fileExists(atPath: config.deletingLastPathComponent().path),
                     "setup: Settings didn't open a new user's settings without a folder (\(String(describing: store.loadError)))")
        try #require(store.config.maxTokens != Self.edited && !store.config.typeOut, "setup: a new user's settings have the values used")

        try Config.change(at: config) { $0.typeOut = true }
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
