// POSIX file modes only: on Windows `writePrivate` gives a file an access list with the user's entry alone (FileOps.swift),
// and `posixPermissions` there says nothing about who can read it. Windows' user-only files are a test of their own.
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Quality review 0.7.9, plan row 15 (4-F4, 4-missed 5, 2-F7): the files the core writes in its config folder
/// (`CorePaths.configDir`: ~/.config/allinoneime on a Mac and on Linux) are the user's only. Today config.json (the
/// user's settings: their name, custom commands and prompts, providers' endpoints, words learned) and jargon.txt are
/// written with the default mode, 0644 under umask 022, in a 0755 ~/.config: other accounts of the computer read them.
///
/// The decided fix: every such file is created at 0600 and kept at 0600, whatever the umask; a wider file (0644 from an
/// earlier version, or made by hand) is narrowed at the next write, its content as the writer leaves it; the config folder
/// is made 0700 when the core makes it. Decisions this suite takes where the notes don't:
/// - A config folder that exists keeps its mode: it may be the user's (a dotfiles checkout, a shared folder); only
///   what the core makes is narrowed.
/// - A narrower file keeps its mode: "narrowed, never widened". A config.json the user made read-only (0400) is written
///   as today (PR #4's rule is about a file that can't be READ: that one is never written over; a 0400 file can be
///   read), and stays 0400: the write adds no permission, not even the owner's write.
/// - config.json as a link (users link dotfiles into a git repository): the link stays a link to the same file, and the
///   writer's change lands in that file. The file it points to keeps its mode. The other option, narrowing it to 0600,
///   is the lead's to choose (git records only the executable bit, so a repository would not see it), but a file
///   outside the config folder may be shared on purpose (another account, a group), and leaving it as it is never breaks
///   the user's setup. Today a write REPLACES the link with a plain file (Foundation's atomic write renames over the
///   link; `writePrivate` would too): those tests fail today for that, a defect beside the mode.
///
/// Every writer the core has for config.json is run through its own entry point (the same table as
/// Quality079ConfigWritersAcceptanceTests, plan row 2), not the helper: Settings' save, `Config.change` (the input
/// menu), English words learned, the Assistant's edits, iCloud sync's write and a whole sync run, script extensions'
/// writes, and the migrations (renames, Gemini CLI session, rewrite styles, repeated languages). jargon.txt is written by
/// the core only in a sync run (Settings' "create a list" is the app's).
///
/// The umask is the process's: set in the test process, it applies to every suite running meanwhile (`.serialized` only
/// orders this suite's own tests). So the tests of a umask set it in a child process of their own (Swift Testing's exit
/// test), which writes into this test's folder and ends; this process then reads the modes. The process's umask is
/// never changed.
struct Quality079PrivateConfigFilesAcceptanceTests {
    typealias Writer = Quality079ConfigWritersAcceptanceTests.Writer

    /// The writers that change `userFile` (each makes a change the file doesn't have yet). Left out: `iCloudSyncRun`
    /// (a run with nothing coming in writes no config: the sync run's write is `aSyncRunsWriteOfAnIncomingValueNarrows`)
    /// and `extensionQuarantine` (nothing to quarantine with no statuses).
    static let changing: [Writer] = Writer.allCases.filter { ![.iCloudSyncRun, .extensionQuarantine, .writeIfMissing].contains($0) }

    /// The writers that make a config.json where there is none.
    static let creating: [Writer] = [.configChange, .settingsStoreSave, .englishWordsWrite, .aiConfigApplying, .iCloudWriteConfig, .writeIfMissing]

    // MARK: - Helpers

    static func mode(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int
    }

    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }

    static func setMode(_ mode: Int, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    /// A new folder of the test's own; `name` in it is the config folder's stand-in (made only when `make`).
    static func place(_ test: String, make: Bool = true, mode folderMode: Int = 0o755) throws -> (root: URL, folder: URL, config: URL, scratch: URL) {
        let root = TestScratch.temporary("aio-q079-private-\(test)-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("allinoneime", isDirectory: true)
        let scratch = root.appendingPathComponent("scratch", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        if make {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try setMode(folderMode, folder)
        }
        return (root, folder, folder.appendingPathComponent("config.json"), scratch)
    }

    /// The user's config.json written by hand (or by an earlier version) with `mode`.
    static func userConfig(at url: URL, mode: Int) throws {
        try Quality079ConfigWritersAcceptanceTests.userFile.write(to: url)
        try setMode(mode, url)
        try #require(Self.mode(url) == mode, "setup: the file is \(octal(Self.mode(url))), not \(octal(mode))")
    }

    /// The file still holds the user's config: a JSON object with the key no writer changes (`maxTokens` 1234).
    static func intact(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (object["maxTokens"] as? Int) == 1234
    }

    /// What a child process runs under a umask of its own (`underUmask`).
    enum UmaskWrite: String, Codable, Sendable {
        /// `Config.write` of the default config to the path given.
        case configWrite
        /// Settings' save (`SettingsStore.save`, a patch in place) of `typeOut` into the config.json at the path given.
        case settingsSave
    }

    /// `write` done in a child process whose umask is `mask` (an exit test), at `path`; this process's umask untouched.
    /// The child exits 0 when the write didn't fail (Settings' save: no `saveError`). The modes are the caller's to read.
    static func underUmask(_ mask: Int, _ write: UmaskWrite, at path: String) async {
        await #expect(processExitsWith: .success, "\(write) under umask \(octal(mask)) failed in its child process") { [mask, write, path] in
            umask(mode_t(mask))
            let url = URL(fileURLWithPath: path)
            switch write {
            case .configWrite:
                do { try Config.default.write(to: url) } catch { exit(EXIT_FAILURE) }
            case .settingsSave:
                let store = SettingsStore(configURL: url)
                store.config.typeOut = true
                store.save()
                if store.saveError != nil { exit(EXIT_FAILURE) }
            }
            exit(EXIT_SUCCESS)
        }
    }

    /// The writer's own change is in config.json: `typeOut` on (Settings' save, `Config.change`, the Assistant, iCloud
    /// sync's write), or the word learned (English words). What tells a write from no write at all.
    static func changed(_ url: URL, by writer: Writer) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        switch writer {
        case .englishWordsWrite: return (object[Config.englishWordsKey] as? [String])?.contains("Quokkaword") == true
        default: return object["typeOut"] as? Bool == true
        }
    }

    // MARK: - config.json: a fresh write

    /// No config.json yet, in a config folder that isn't there either (a new user): each writer that makes one makes it
    /// 0600, and the folder it makes 0700.
    @Test(arguments: creating)
    func aConfigMadeByAnyWriterIsTheUsersOnly(_ writer: Writer) throws {
        let place = try Self.place("fresh-\(writer.rawValue)", make: false)
        writer.run(at: place.config, scratch: place.scratch)
        try #require(FileManager.default.fileExists(atPath: place.config.path), "setup: \(writer) made no config.json")
        #expect(Self.mode(place.config) == 0o600, "\(writer) made config.json \(Self.octal(Self.mode(place.config)))")
        #expect(Self.mode(place.folder) == 0o700, "\(writer) made the config folder \(Self.octal(Self.mode(place.folder)))")
    }

    /// A config folder that is there (0755, maybe the user's dotfiles) keeps its mode; the new config.json is 0600.
    @Test func aConfigFolderThatExistsKeepsItsMode() throws {
        let place = try Self.place("folder-kept", mode: 0o755)
        try Config.default.write(to: place.config)
        #expect(Self.mode(place.config) == 0o600, "config.json is \(Self.octal(Self.mode(place.config)))")
        #expect(Self.mode(place.folder) == 0o755, "the folder that was there is now \(Self.octal(Self.mode(place.folder)))")
    }

    /// Whatever the umask the input method is started with: 000 (everything readable and writable by all), 077, 022.
    /// Each in a child process of its own (`underUmask`).
    @Test(arguments: [mode_t(0o000), mode_t(0o077), mode_t(0o022)])
    func aFreshConfigIs0600WhateverTheUmask(_ mask: mode_t) async throws {
        let place = try Self.place("umask-\(mask)", make: false)
        await Self.underUmask(Int(mask), .configWrite, at: place.config.path)
        #expect(Self.mode(place.config) == 0o600, "umask \(Self.octal(Int(mask))): config.json is \(Self.octal(Self.mode(place.config)))")
        #expect(Self.mode(place.folder) == 0o700, "umask \(Self.octal(Int(mask))): the folder is \(Self.octal(Self.mode(place.folder)))")
    }

    /// Settings' save into a config.json that is there (a patch in place, not a whole write), under umask 000 and 077,
    /// each in a child process of its own: 0600, its change in, the user's other settings kept.
    @Test(arguments: [mode_t(0o000), mode_t(0o077)])
    func aSettingsSaveGives0600WhateverTheUmask(_ mask: mode_t) async throws {
        let place = try Self.place("umask-save-\(mask)")
        try Self.userConfig(at: place.config, mode: 0o644)
        await Self.underUmask(Int(mask), .settingsSave, at: place.config.path)
        #expect(Self.mode(place.config) == 0o600, "umask \(Self.octal(Int(mask))): config.json is \(Self.octal(Self.mode(place.config)))")
        #expect(Self.changed(place.config, by: .settingsStoreSave), "umask \(Self.octal(Int(mask))): the save's change isn't in config.json")
        #expect(Self.intact(place.config), "the user's other settings are gone")
    }

    // MARK: - config.json: a wider file narrowed at the next write

    /// A config.json at 0644 (every earlier version wrote it so): the next write of any writer makes it 0600, the
    /// user's settings intact; a second write (an atomic replace of a 0600 file) keeps it 0600.
    @Test(arguments: changing)
    func aWideConfigIsNarrowedAtTheNextWriteOfAnyWriter(_ writer: Writer) throws {
        let place = try Self.place("narrow-\(writer.rawValue)")
        try Self.userConfig(at: place.config, mode: 0o644)
        writer.run(at: place.config, scratch: place.scratch)
        try #require((try? Data(contentsOf: place.config)) != Quality079ConfigWritersAcceptanceTests.userFile,
                     "setup: \(writer) wrote nothing")
        #expect(Self.mode(place.config) == 0o600, "after \(writer) config.json is \(Self.octal(Self.mode(place.config)))")
        #expect(Self.intact(place.config), "\(writer) lost the user's other settings")
        let store = SettingsStore(configURL: place.config)
        store.config.maxTokens = 1234  // unchanged: what the check reads
        store.config.typeOutVaries.toggle()
        store.save()
        #expect(Self.mode(place.config) == 0o600, "after \(writer) and a Settings save config.json is \(Self.octal(Self.mode(place.config)))")
    }

    /// Other wide modes a user or a tool may leave: group-readable only, others-readable only, made under umask 000.
    @Test(arguments: [0o640, 0o604, 0o666, 0o660])
    func anyGroupOrOthersBitIsDroppedAtTheNextSave(_ wide: Int) throws {
        let place = try Self.place("narrow-\(String(wide, radix: 8))")
        try Self.userConfig(at: place.config, mode: wide)
        _ = try Config.change(at: place.config) { $0.typeOut = true }
        #expect(Self.mode(place.config) == 0o600, "\(Self.octal(wide)) became \(Self.octal(Self.mode(place.config)))")
        #expect(Self.intact(place.config))
    }

    /// A sync run that takes another Mac's newer value writes config.json (`ICloudSync.writeConfig` inside the run):
    /// a 0644 file becomes 0600.
    @Test func aSyncRunsWriteOfAnIncomingValueNarrows() throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-private-config")
        let a = ProbeMac("q079-pA", in: world, drive: drive), b = ProbeMac("q079-pB", in: world, drive: drive)
        a.sync(at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
        b.edit(at: pt(4)) { $0.maxTokens = 3333 }
        b.sync(at: pt(5))
        try Self.setMode(0o644, a.engine.configURL)
        let report = a.sync(at: pt(6))
        try #require(a.config.maxTokens == 3333, "setup: the run took nothing in (\(report.outcome))")
        #expect(Self.mode(a.engine.configURL) == 0o600, "after the sync run config.json is \(Self.octal(Self.mode(a.engine.configURL)))")
    }

    // MARK: - jargon.txt

    /// The jargon list another Mac put in iCloud arrives on a Mac that has none: the file the run makes is 0600; and a
    /// later change arriving over a 0644 list narrows it.
    @Test func aJargonListWrittenByASyncRunIsTheUsersOnly() throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-private-jargon")
        let b = ProbeMac("q079-jB", in: world, drive: drive)
        b.jargon("bandwidth: time and attention\n", at: pt(0))
        b.sync(at: pt(1))
        let a = ProbeMac("q079-jA", in: world, drive: drive)
        let jargon = a.dir.appendingPathComponent("jargon.txt")
        a.sync(at: pt(2))
        try #require(a.jargonText.contains("bandwidth"), "setup: the list didn't arrive (\(a.jargonText))")
        #expect(Self.mode(jargon) == 0o600, "the jargon list the run made is \(Self.octal(Self.mode(jargon)))")

        try Self.setMode(0o644, jargon)
        b.jargon("bandwidth: time and attention\nleverage: a way in\n", at: pt(3))
        b.sync(at: pt(4))
        a.sync(at: pt(5))
        try #require(a.jargonText.contains("leverage"), "setup: the change didn't arrive (\(a.jargonText))")
        #expect(Self.mode(jargon) == 0o600, "the 0644 jargon list the run replaced is \(Self.octal(Self.mode(jargon)))")
    }

    // MARK: - A linked config.json

    /// config.json is a link to a file in the user's dotfiles repository (0644 there). Each writer keeps the link and
    /// writes into the file it points to; that file keeps its mode (see the suite's comment).
    @Test(arguments: changing)
    func aLinkedConfigStaysALinkAndItsFileIsWritten(_ writer: Writer) throws {
        let place = try Self.place("link-\(writer.rawValue)")
        let repository = place.root.appendingPathComponent("dotfiles", isDirectory: true)
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
        let target = repository.appendingPathComponent("allinoneime-config.json")
        try Self.userConfig(at: target, mode: 0o644)
        try FileManager.default.createSymbolicLink(at: place.config, withDestinationURL: target)
        writer.run(at: place.config, scratch: place.scratch)
        let link = try? FileManager.default.destinationOfSymbolicLink(atPath: place.config.path)
        #expect(link == target.path, "\(writer) replaced the link with a plain file (\(String(describing: link)))")
        #expect((try? Data(contentsOf: target)) != Quality079ConfigWritersAcceptanceTests.userFile,
                "\(writer)'s change didn't reach the linked file")
        #expect(Self.intact(target), "\(writer) lost the user's settings in the linked file")
        #expect(Self.mode(target) == 0o644, "\(writer) changed the linked file's mode to \(Self.octal(Self.mode(target)))")
    }

    // MARK: - A read-only config.json

    /// The user made config.json read-only (0400). It can be read, so it is written as today (PR #4's "never written
    /// over" is for a file that can't be read: Quality079ConfigWritersAcceptanceTests), and it stays 0400: no
    /// permission is added, not even the owner's write. The writer's change is in the file: a writer that did nothing
    /// would leave a 0400 file with the user's settings too, so the mode and the settings alone prove nothing (PR #17's
    /// review, round 2). Expected to pass today (a control): the private write keeps a narrower mode and writes.
    @Test(arguments: [Writer.settingsStoreSave, .configChange, .englishWordsWrite, .iCloudWriteConfig])
    func aReadOnlyConfigIsWrittenAndNotWidened(_ writer: Writer) throws {
        let place = try Self.place("readonly-\(writer.rawValue)")
        defer { try? Self.setMode(0o600, place.config) }
        try Self.userConfig(at: place.config, mode: 0o400)
        try #require(!Self.changed(place.config, by: writer), "setup: the file already has \(writer)'s change")
        writer.run(at: place.config, scratch: place.scratch)
        #expect(Self.changed(place.config, by: writer), "\(writer)'s change isn't in a read-only config.json: the save did nothing")
        #expect(Self.intact(place.config), "\(writer) lost the user's settings in a read-only config.json")
        #expect(Self.mode(place.config) == 0o400, "\(writer) made a 0400 config.json \(Self.octal(Self.mode(place.config)))")
    }
}
#endif
