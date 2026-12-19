// POSIX links, file modes and access lists (see Quality079LinkedAccessAcceptanceTests): the Mac's (`chmod +a`) and
// Linux's POSIX ACLs.
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// PR #17, its review's fix (round 5, at 7c5e650), looked at again by a fresh reviewer: what it left of "Replacing a
/// linked file can grant new readers access" (Platform/PrivateFiles.swift:266-270, privacy). The new file that replaces
/// a file (`replace`) is made (`openat`, `O_CREAT | O_EXCL`) with the mode of the file it replaces, 0644 say, and given
/// that file's access list (`keepAccessList`; or none, `clearAccessList`) only after: from the moment its name is in the
/// folder to the moment its list is set, it is open to whoever its mode, or what its folder passes on, lets in. An
/// account that may list the folder (a linked file's folder is the user's dotfiles, 0755) and that the file's own list
/// keeps out opens it then, before its first byte, and keeps what it opened: a system checks who may read a file only
/// when it is opened, never at each read. The bytes written after are read through it. So:
/// - `denied`: a 0644 file whose list denies the account reading it (the Mac's `nobody`, Linux's user id 4242): the new
///   file is 0644 with no list until `keepAccessList` gives it the old one's.
/// - `inheritedGrant`: a 0640 file, its folder passing the account a read grant (Linux: a default ACL's named entry,
///   which a 0640 file's mask lets through; the Mac: an entry with `file_inherit`, which no mode bits override): the new
///   file has that grant until it is taken off.
/// - `generated` (a file the core makes, `writePrivate`, 0600) in such a folder: the same on the Mac, whose inherited
///   entry a 0600 file doesn't stop; on Linux a 0600 file's mask (nothing for the group) stops it already (a control).
///
/// Decided (the maintainer's: "replacing a file must never leave it, or the file a symlink points to, readable by more
/// people than before"; round 5's tests: "nor its new bytes while they are staged"): no account that couldn't read the
/// file can open its new one at any moment, the first one too, before its access list is the one it ends with.
///
/// The seam: none in the code, and none can show the mode a file is made with. A thread of the test's own
/// (`Quality079Loop2Watcher`) lists the folder over and over, as fast as it can, and opens the save's new file the moment
/// its name is listed; at once it asks whether the account may open it now (its mode and list as they are then:
/// `Quality079OtherAccount.reads`) and whether it holds a byte yet. A file the account may open while it holds none is the
/// window: the descriptor the watcher opened then is kept, and once the save is done it is read (`pread`): it gives the
/// bytes the save wrote, as it would to that account. The moment is a few microseconds long: the save is made again,
/// up to `attempts` times, until the watcher lands in it (today it does at the first or second, on the Mac and on
/// Linux); that it opened a save's new file at all is checked too (without that, nothing was looked at). A new file
/// the account can't open from the moment it is made passes, however often it is looked at: made 0600, its list then
/// set, then its mode; on the Mac, where a folder's inherited entry lets an account into a 0600 file, made with a list
/// that keeps every account from reading it until its own is set (`openx_np`: entries given at creation come before
/// inherited ones).
struct Quality079Loop2StagedAccessAcceptanceTests {
    typealias Account = Quality079OtherAccount
    typealias Policy = Quality079LinkedAccessAcceptanceTests.Policy
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    /// Saves made at most, one after another, for the watcher to land in the moment before the new file's list is set.
    static let attempts = 400

    /// Which write makes the new file.
    enum Write: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// A file the user manages, linked (config.json to their dotfiles), saved bound to its read: `writeFollowingLinks`
        /// with `readFrom`, as every patch of config.json saves.
        case linked
        /// A file the core generates (`writePrivate`: state.json), 0600.
        case generated
        var testDescription: String { rawValue }
    }

    /// What the watcher saw of a save's new file, the moment it opened it.
    struct Sighting: Sendable {
        /// Whether the account may open it then (nil: can't be told).
        let readable: Bool?
        /// Whether it held no byte yet.
        let empty: Bool
        let mode: Int
        /// The descriptor, kept open when the account could have opened it while it held no byte; else -1.
        let kept: Int32
    }

    static let cases: [(Write, Policy)] = [(.linked, .denied), (.linked, .inheritedGrant), (.generated, .inheritedGrant)]

    /// A file as `write` and `policy` have it, in a folder others may list, and its saves, made again and again with the
    /// watcher on the folder: no save's new file is ever one the account may open before its first byte. After them,
    /// the account can't read the file, and its mode is as it was. (Fails today, the Mac and Linux: `linked` both ways,
    /// the new file 0644 with no list yet (`denied`), or 0640 with the folder's grant (`inheritedGrant`); `generated` on
    /// the Mac, the new file with the folder's grant until `clearAccessList`. `generated` passes on Linux.)
    @Test(.enabled(if: Account.supported, "access lists can't be set on this system's temporary folder"), arguments: cases)
    func noAccountKeptOutCanOpenTheNewFileBeforeItsAccessListIsSet(_ write: Write, _ policy: Policy) throws {
        let place = try Quality079PrivateWritersAcceptanceTests.place("loop2-staged-\(write.rawValue)-\(policy.rawValue)")
        defer { try? Self.fm.removeItem(at: place.root) }
        let config = place.folder.appendingPathComponent("config.json")
        let file: URL, mode: Int
        switch write {
        case .linked:
            file = try Quality079LinkedAccessAcceptanceTests.linkedFile(at: config, in: place, holding: Links.profileA, policy)
            mode = policy.mode
        case .generated:
            file = place.elsewhere.appendingPathComponent("state.json")
            try Data("{}\n".utf8).write(to: file)
            try Self.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            try Account.grantInherited(place.elsewhere)
            mode = 0o600
        }
        try #require(Account.reads(file) == false, "setup: \(Account.label) can read the file before the saves")

        var leak: (attempt: Int, sighting: Sighting, read: Int, saved: Int)?
        var looked = 0
        for attempt in 1...Self.attempts where leak == nil {
            let data: Data
            switch write {
            case .linked:
                let read = try SystemFileOps.readFollowingLinks(config)
                data = Data("{\n  \"attempt\" : \(attempt),".utf8) + Links.profileA.dropFirst(1)
                let seen = Self.watching(file.deletingLastPathComponent()) {
                    try SystemFileOps.writeFollowingLinks(data, to: config, readFrom: read.file)
                }
                Self.tally(seen.sighting, seen.threw, attempt: attempt, data: data, into: &leak, &looked)
            case .generated:
                data = Data("{\"attempt\":\(attempt)}\n".utf8)
                let seen = Self.watching(file.deletingLastPathComponent()) { try SystemFileOps().writePrivate(data, to: file) }
                Self.tally(seen.sighting, seen.threw, attempt: attempt, data: data, into: &leak, &looked)
            }
        }

        if let leak {
            Issue.record("""
                \(write)/\(policy): \(Account.label) could open the save's new file before its first byte (attempt \(leak.attempt) \
                of \(Self.attempts): \(Links.octal(leak.sighting.mode)), its access list not set yet); what it opened then \
                read \(leak.read) bytes of the \(leak.saved) the save wrote
                """)
        }
        #expect(looked > 0, "setup: in \(Self.attempts) saves the watcher never opened a save's new file: nothing was looked at")
        #expect(Account.reads(file) == false, "\(write)/\(policy): after the saves \(Account.label) may read the file")
        #expect(Links.mode(file) == mode, "\(write)/\(policy): the file went from \(Links.octal(mode)) to \(Links.octal(Links.mode(file)))")
        if write == .linked {
            #expect(Links.isLink(config) && (try? Self.fm.destinationOfSymbolicLink(atPath: config.path)) == file.path,
                    "config.json is no longer the link to the dotfiles file")
        }
    }

    /// `save` run with the watcher on `folder`: what it saw of the save's new file (nil: it never opened one), and what
    /// the save threw.
    static func watching(_ folder: URL, _ save: () throws -> Void) -> (sighting: Sighting?, threw: (any Error)?) {
        let seen = Quality079Box<Sighting?>(nil)
        let watcher = Quality079Loop2Watcher(folder: folder) { name, directory in
            let fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { return false }  // renamed already: not this one
            // Who may open it, then whether it holds a byte: a file that holds none after the first held none at it.
            let readable = Account.reads(fd)
            var info = stat()
            let empty = fstat(fd, &info) == 0 && info.st_size == 0
            let keep = empty && readable == true
            if !keep { close(fd) }
            seen.value = Sighting(readable: readable, empty: empty, mode: Int(info.st_mode & 0o7777), kept: keep ? fd : -1)
            return true
        }
        var threw: (any Error)?
        do { try save() } catch { threw = error }
        watcher.stop()
        return (seen.value, threw)
    }

    /// One save's sighting counted (`looked`): a new file the account could open before its first byte is the leak, its
    /// kept descriptor read now that the save is done.
    static func tally(_ sighting: Sighting?, _ threw: (any Error)?, attempt: Int, data: Data,
                      into leak: inout (attempt: Int, sighting: Sighting, read: Int, saved: Int)?, _ looked: inout Int) {
        guard let sighting else { return }
        looked += 1
        guard sighting.kept >= 0 else { return }
        defer { close(sighting.kept) }
        var bytes = [UInt8](repeating: 0, count: data.count + 1)
        let count = pread(sighting.kept, &bytes, bytes.count, 0)
        leak = (attempt, sighting, count, data.count)
        if let threw { Issue.record("the save threw (\(threw)), though its new file was opened by an account it keeps out") }
    }
}

/// PR #17, its review's fix (round 5, at 7c5e650), looked at again by a fresh reviewer: what it left of "Settings can
/// save an edit into a different linked profile" (Settings/SettingsStore.swift:150, correctness). A save is bound to the
/// file it read (`readFrom`); a read that finds no file (an empty profile: config.json, or the profile folder a link on
/// its path leads to, holds none yet) is bound to nothing: `Config.loadFollowingLinks` (Config+Load.swift:24-25) and
/// Settings' read with a new user's settings (`SettingsStore.read`, SettingsStore+FileRead.swift:42; a `FileRead` of
/// none, :35) give back `(fresh, nil)`. The save that follows (`AIConfig.writing`, AIConfig.swift:515) finds a file at
/// the path by then and patches it, whichever profile it is: switch from empty profile A to B (`profiles/current`
/// re-pointed, or config.json itself) between Settings' read and its save, and the edit made on A's (new user's) settings
/// goes into B. The same for `Config.change`.
///
/// Decided (the review's, and the reviewer's): a save of settings read from no file is bound to where none was (the
/// path, and the folder it is in): it makes the file there, and only there, or is refused (Settings says why,
/// `saveError`; `Config.change` throws); B never gets it. What stays as it is: a save where still no file is (a new user,
/// a profile left empty, a file deleted later and read again) writes the whole file, and the next save patches the file
/// it made. Bound to making the file, never to replacing one: a file another program made in its place while the save
/// staged its own (an editor's save) is never written over (the save may be refused, or patch it).
///
/// Not real for a sync run (ICloudSync+RunRead.swift:21, ICloudSync.swift:683-684): a run that reads no config file
/// reads a new user's settings (`Config.fresh`), whose iCloud sync is off (`ICloudSyncSettings.enabled`, false by
/// default), and returns `.off` before it looks at iCloud (ICloudSyncEngine.swift:102-114): it never writes the config,
/// so a profile switched during it gets nothing (`aSyncRunThatReadsNoConfigWritesNothing`, which passes today).
///
/// The seams, all existing: Settings' edit and save are the test's own calls, the switch made between its read and the
/// save; `Config.change`'s change switches it (as Quality079LinkedSavesAcceptanceTests does); the editor's save is made
/// by a thread of the test's own (`Quality079Loop2Watcher`) the moment the save's new file is in the folder.
struct Quality079Loop2EmptyProfileAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    typealias Switch = Quality079LinkedSavesAcceptanceTests.Switch
    typealias Profiles = Quality079ProfileSwitchAcceptanceTests.Profiles
    typealias Save = Quality079ProfileSwitchAcceptanceTests.Save
    static var fm: FileManager { .default }

    /// config.json linked to profile A, which holds no config.json (`Switch`'s two ways: config.json a link to
    /// `dotfiles/a.json`, not there; or to `profiles/current/config.json`, `current` a link to the empty folder `a`), and
    /// profile B beside it (`maxTokens` 4321, `provider` openai).
    static func emptyProfileA(_ kind: Switch, _ name: String) throws -> Profiles {
        let root = try Links.folder("loop2-\(name)")
        let profiles = try Profiles(kind, config: root.appendingPathComponent("allinoneime/config.json"),
                                    dotfiles: root.appendingPathComponent("dotfiles", isDirectory: true), a: Links.profileA, b: Links.profileB)
        try fm.removeItem(at: profiles.fileA)
        return profiles
    }

    static func text(_ data: Data?) -> String { data.map { String(decoding: $0, as: UTF8.self) } ?? "<no file>" }
    static func maxTokens(_ data: Data?) -> Int? { Links.object(data)?["maxTokens"] as? Int }

    /// How Settings came to read no file.
    enum Opening: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// `SettingsStore(configURL:)`: `Config.loadFollowingLinks` finds none (`Config.fresh`).
        case loaded
        /// `SettingsStore(configURL:fresh:)`, the Mac's: its new user's settings, read from no file (`SettingsStore.read`).
        case freshGiven
        var testDescription: String { rawValue }

        func store(_ url: URL) -> SettingsStore {
            self == .loaded ? SettingsStore(configURL: url) : SettingsStore(configURL: url, fresh: { Config.default })
        }
    }

    // MARK: - Settings opened on an empty profile

    /// Settings opens on empty profile A (a new user's settings); the profile is switched to B before Settings reads the
    /// file again; the user's edit (`maxTokens` 1111) is saved (`save`, `saveOnQuit`'s work). After it: B keeps its
    /// bytes; the switched link still leads to B; A holds no file (refused: `save` says so, `saveError`) or the edit.
    /// (Fails today, every case: B holds `maxTokens` 1111, patched into it.)
    @Test(arguments: Switch.allCases, Opening.allCases)
    func settingsOnAnEmptyProfileNeverSavesIntoAProfileSwitchedTo(_ kind: Switch, _ opening: Opening) throws {
        for save in Save.allCases {
            let profiles = try Self.emptyProfileA(kind, "settings-\(kind.rawValue)-\(opening.rawValue)-\(save.rawValue)")
            let store = opening.store(profiles.config)
            try #require(store.canSave && store.config.maxTokens != 1111 && store.config.maxTokens != 4321,
                         "setup: Settings didn't open on a new user's settings (\(String(describing: store.loadError)))")

            try profiles.switchToB()
            store.config.maxTokens = 1111
            switch save {
            case .save: store.save()
            case .onQuit: store.saveOnQuit()()
            }

            let bNow = try? Data(contentsOf: profiles.fileB)
            #expect(bNow == Links.profileB, "\(save): B got the edit made on empty profile A: it now holds \(Self.text(bNow))")
            #expect(profiles.stillSwitchedToB, "\(save): the switched link no longer leads to B")
            let aNow = try? Data(contentsOf: profiles.fileA)
            switch save {
            case .save where store.saveError != nil:
                #expect(aNow == nil, "the save was refused (\(store.saveError ?? "")), but A has a file: \(Self.text(aNow))")
            case .save:
                #expect(Self.maxTokens(aNow) == 1111, "the save says it worked, but A, the profile it was made on, doesn't hold the edit: \(Self.text(aNow))")
            case .onQuit:
                #expect(aNow == nil || Self.maxTokens(aNow) == 1111, "\(save): A is neither empty nor holds the edit: \(Self.text(aNow))")
            }
        }
    }

    /// How Settings reads the file again.
    typealias Reload = Quality079ProfileSwitchAcceptanceTests.Reload

    /// Settings opens on profile A (a file: `maxTokens` 1234); the profile is switched to empty profile C (config.json
    /// re-pointed to `dotfiles/c.json`, not there) and Settings reads it again (`reloadIfChanged()`, or a `FileRead`):
    /// a new user's settings. Then the profile is switched to B and the user's edit (`maxTokens` 1111) saved. After it: B
    /// keeps its bytes, A too; C holds no file (refused, `saveError`) or the edit. (Fails today, every case: B holds
    /// `maxTokens` 1111.)
    @Test(arguments: Reload.allCases, Opening.allCases)
    func settingsReloadedOnAnEmptyProfileNeverSavesIntoAProfileSwitchedTo(_ reload: Reload, _ opening: Opening) throws {
        let root = try Links.folder("loop2-reload-\(reload.rawValue)-\(opening.rawValue)")
        let dotfiles = root.appendingPathComponent("dotfiles", isDirectory: true)
        let profiles = try Profiles(.fileLink, config: root.appendingPathComponent("allinoneime/config.json"), dotfiles: dotfiles,
                                    a: Links.profileA, b: Links.profileB)
        let fileC = dotfiles.appendingPathComponent("c.json")
        let store = opening.store(profiles.config)
        try #require(store.config.maxTokens == 1234, "setup: Settings didn't read profile A")
        Thread.sleep(forTimeInterval: 0.05)  // the new link's own date is another than the old one's
        try Self.fm.removeItem(at: profiles.config)
        try Self.fm.createSymbolicLink(atPath: profiles.config.path, withDestinationPath: fileC.path)
        try #require(SettingsStore.modificationDate(profiles.config) != store.fileDate, "setup: the switch left config.json's date as it was")
        switch reload {
        case .direct: store.reloadIfChanged()
        case .fileRead:
            let read = try #require(SettingsStore.FileRead(profiles.config, since: store.fileDate), "setup: no read")
            try #require(store.reloadIfChanged(read), "setup: Settings didn't take the read")
        }
        try #require(store.canSave && store.config.maxTokens != 1234 && store.config.maxTokens != 1111,
                     "setup: Settings doesn't show a new user's settings after reading empty profile C")

        try profiles.switchToB()
        store.config.maxTokens = 1111
        store.save()

        let bNow = try? Data(contentsOf: profiles.fileB)
        #expect(bNow == Links.profileB, "B got the edit made on empty profile C: it now holds \(Self.text(bNow))")
        #expect((try? Data(contentsOf: profiles.fileA)) == Links.profileA, "A, the profile switched from first, changed")
        let cNow = try? Data(contentsOf: fileC)
        if store.saveError != nil {
            #expect(cNow == nil, "the save was refused (\(store.saveError ?? "")), but C has a file: \(Self.text(cNow))")
        } else {
            #expect(Self.maxTokens(cNow) == 1111, "the save says it worked, but C, the profile Settings read, doesn't hold the edit: \(Self.text(cNow))")
        }
    }

    // MARK: - Config.change on an empty profile

    /// `Config.change` (the input menu's edits) on empty profile A; its change switches the profile to B and sets
    /// `maxTokens` 1111. After it: B keeps its bytes; the switched link still leads to B; A holds no file (refused: it
    /// threw) or the change. (Fails today, both ways of switching: B holds `maxTokens` 1111.)
    @Test(arguments: Switch.allCases)
    func configChangeOnAnEmptyProfileNeverSavesIntoAProfileSwitchedTo(_ kind: Switch) throws {
        let profiles = try Self.emptyProfileA(kind, "change-\(kind.rawValue)")
        var threw: (any Error)?
        do {
            try Config.change(at: profiles.config) {
                try profiles.switchToB()
                $0.maxTokens = 1111
            }
        } catch {
            threw = error
        }

        let bNow = try? Data(contentsOf: profiles.fileB)
        #expect(bNow == Links.profileB, "B got the change made on empty profile A: it now holds \(Self.text(bNow))")
        #expect(profiles.stillSwitchedToB, "the switched link no longer leads to B")
        let aNow = try? Data(contentsOf: profiles.fileA)
        if threw != nil {
            #expect(aNow == nil, "the change was refused (\(String(describing: threw))), but A has a file: \(Self.text(aNow))")
        } else {
            #expect(Self.maxTokens(aNow) == 1111, "the change says it worked, but A doesn't hold it: \(Self.text(aNow))")
        }
    }

    // MARK: - What stays as it is (controls, passing today)

    /// Settings on empty profile A, no switch: its save makes A's file (the whole config, the edit in it), the links as
    /// they were; the next save patches that file. `Config.change` the same. B untouched throughout.
    @Test(arguments: Switch.allCases)
    func aSaveOnAnEmptyProfileMakesItsFileThere(_ kind: Switch) throws {
        let profiles = try Self.emptyProfileA(kind, "control-\(kind.rawValue)")
        let link = try Self.fm.destinationOfSymbolicLink(atPath: profiles.switched.path)
        let store = SettingsStore(configURL: profiles.config)
        try #require(store.canSave, "setup: Settings can't save (\(String(describing: store.loadError)))")
        store.config.maxTokens = 1111
        store.save()
        #expect(store.saveError == nil, "the first save into empty profile A failed: \(store.saveError ?? "")")
        #expect(Self.maxTokens(try? Data(contentsOf: profiles.fileA)) == 1111, "A doesn't hold the first save")
        store.config.maxTokens = 2222
        store.save()
        #expect(store.saveError == nil, "the second save into A failed: \(store.saveError ?? "")")
        #expect(Self.maxTokens(try? Data(contentsOf: profiles.fileA)) == 2222, "A doesn't hold the second save")
        try Self.fm.removeItem(at: profiles.fileA)
        try Config.change(at: profiles.config) { $0.maxTokens = 3333 }
        #expect(Self.maxTokens(try? Data(contentsOf: profiles.fileA)) == 3333, "A doesn't hold Config.change's")

        #expect(Links.isLink(profiles.config) && (try? Self.fm.destinationOfSymbolicLink(atPath: profiles.switched.path)) == link,
                "a link was replaced or re-pointed")
        #expect((try? Data(contentsOf: profiles.fileB)) == Links.profileB, "B changed")
    }

    /// Where a new user's file is made.
    enum NewUser: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Neither config.json nor its folder is there.
        case noFolder
        /// The folder is there, config.json isn't.
        case noFile
        /// config.json was there when Settings opened, deleted since, and read again (`reloadIfChanged`).
        case deletedLater
        var testDescription: String { rawValue }
    }

    /// No link: a new user's Settings saves an edit, and config.json is made whole with it (`saveError` nil); the next
    /// save patches it.
    @Test(arguments: NewUser.allCases, Opening.allCases)
    func aNewUsersSaveMakesTheFile(_ newUser: NewUser, _ opening: Opening) throws {
        let root = try Links.folder("loop2-new-\(newUser.rawValue)-\(opening.rawValue)")
        let config = root.appendingPathComponent("allinoneime/config.json")
        if newUser != .noFolder { try Self.fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true) }
        if newUser == .deletedLater { try Links.profileA.write(to: config) }
        let store = opening.store(config)
        if newUser == .deletedLater {
            try #require(store.config.maxTokens == 1234, "setup: Settings didn't read the file")
            try Self.fm.removeItem(at: config)
            store.reloadIfChanged()
            try #require(store.config.maxTokens != 1234, "setup: Settings didn't read the deletion")
        }
        try #require(store.canSave, "setup: Settings can't save (\(String(describing: store.loadError)))")
        store.config.maxTokens = 1111
        store.save()
        #expect(store.saveError == nil, "\(newUser): the save failed: \(store.saveError ?? "")")
        #expect(Self.maxTokens(try? Data(contentsOf: config)) == 1111, "\(newUser): config.json doesn't hold the save")
        store.config.maxTokens = 2222
        store.save()
        #expect(store.saveError == nil, "\(newUser): the second save failed: \(store.saveError ?? "")")
        #expect(Self.maxTokens(try? Data(contentsOf: config)) == 2222, "\(newUser): config.json doesn't hold the second save")
    }

    // MARK: - Making the file, never replacing one

    /// Where config.json's file is made.
    enum Placement: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// config.json itself, a new user's (no file).
        case plain
        /// The file config.json links to, `dotfiles/a.json`, not there (empty profile A).
        case linked
        var testDescription: String { rawValue }
    }

    /// Settings reads no file (as above) and saves an edit (`maxTokens` 1111): it makes the file. The moment the save's
    /// new file is in the folder, an editor saves its own file there (renamed into the file's place, the save's new file
    /// still there, proven: else the try doesn't count and is made again). After it: the editor's file isn't written over
    /// (its own key, `savedBy`, is there): the save refused (`saveError`, the editor's bytes as it saved them) or patched
    /// it (the edit in it too); nothing of the save is left in the folder. (Fails today, both: the save's rename puts a
    /// new user's whole config over the editor's file.)
    @Test(arguments: Placement.allCases)
    func aFileMadeWhileSettingsMakesItIsNeverWrittenOver(_ placement: Placement) throws {
        var hit = false
        for attempt in 1...Quality079StagingRaceAcceptanceTests.tries * 4 where !hit {
            let root = try Links.folder("loop2-make-\(placement.rawValue)-\(attempt)")
            defer { try? Self.fm.removeItem(at: root) }
            let config = root.appendingPathComponent("allinoneime/config.json")
            let file = placement == .plain ? config : root.appendingPathComponent("dotfiles/a.json")
            let folder = file.deletingLastPathComponent()
            for made in [config.deletingLastPathComponent(), folder] { try Self.fm.createDirectory(at: made, withIntermediateDirectories: true) }
            if placement == .linked { try Self.fm.createSymbolicLink(atPath: config.path, withDestinationPath: file.path) }
            let editor = folder.appendingPathComponent("editor-save.json")
            try Quality079StagingRaceAcceptanceTests.editorBytes.write(to: editor)
            let store = SettingsStore(configURL: config)
            try #require(store.canSave && store.config.maxTokens != 1111, "setup: Settings didn't open on a new user's settings")
            store.config.maxTokens = 1111

            // The editor's rename, as soon as the save's new file is in the folder; whether that file was still there.
            let landed = Quality079Box<Bool?>(nil)
            let watcher = Quality079Loop2Watcher(folder: folder) { name, directory in
                guard rename(editor.path, file.path) == 0 else { return true }
                var info = stat()
                landed.value = fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0
                return true
            }
            store.save()
            watcher.stop()
            guard landed.value == true else { continue }
            hit = true

            let now = try? Data(contentsOf: file)
            let object = Links.object(now)
            if store.saveError != nil {
                #expect(now == Quality079StagingRaceAcceptanceTests.editorBytes,
                        "\(placement): the save was refused (\(store.saveError ?? "")), but the editor's file changed: \(Self.text(now))")
            } else {
                #expect(object?["savedBy"] as? String == "an editor" && object?["maxTokens"] as? Int == 1111,
                        "\(placement): the editor's file, saved while Settings made the file, was written over: \(Self.text(now))")
            }
            let left = ((try? Self.fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(".") }
            #expect(left.isEmpty, "\(placement): left in the folder: \(left)")
            if placement == .linked {
                #expect((try? Self.fm.destinationOfSymbolicLink(atPath: config.path)) == file.path, "config.json is no longer the link")
            }
        }
        #expect(hit, "setup: the editor's save never landed while Settings' save was making the file")
    }

    // MARK: - A sync run (not real)

    /// This Mac's config.json linked to empty profile A, B beside it with iCloud sync on: a run reads A (no file: a new
    /// user's settings, sync off) and ends `.off` at once, before it asks anything that could switch the profile, and
    /// writes nothing: B keeps its bytes, A holds no file. (Passes today: the finding isn't real for a run.)
    @Test(arguments: Switch.allCases)
    func aSyncRunThatReadsNoConfigWritesNothing(_ kind: Switch) throws {
        let world = ProbeWorld()
        let drive = world.drive("loop2-sync-\(kind.rawValue)")
        let other = ProbeMac("loop2-sync-o-\(kind.rawValue)", in: world, drive: drive) { $0.awsProfile = "work" }
        other.sync(at: pt(1))
        let mac = ProbeMac("loop2-sync-m-\(kind.rawValue)", in: world, drive: drive)
        let b = try Data(contentsOf: mac.engine.configURL)
        try Self.fm.removeItem(at: mac.engine.configURL)
        let profiles = try Profiles(kind, config: mac.engine.configURL, dotfiles: mac.dir.appendingPathComponent("dotfiles", isDirectory: true),
                                    a: b, b: b)
        try Self.fm.removeItem(at: profiles.fileA)
        let asked = Quality079Box(false)
        mac.engine.environment = ICloudSync.Environment(awsProfiles: {
            asked.value = true
            try? profiles.switchToB()
            return ["default", "work"]
        })

        let report = mac.sync(at: pt(2))

        #expect(report.outcome == .off, "a run that read no config isn't off: \(report.outcome)")
        #expect(!asked.value, "the run asked for the AWS profiles: it went on past its read of no config")
        #expect((try? Data(contentsOf: profiles.fileB)) == b, "B changed")
        #expect(!Links.exists(profiles.fileA), "the run wrote empty profile A's file")
    }
}

/// A thread of the test's own, as quick as it can be: it lists `folder` (opened once) over and over and gives each
/// entry whose name starts with "." ("." and ".." aside: a save's new file, `.<name>.<UUID>.tmp`) to `act` the moment
/// it is listed (its name, and the folder open, for `openat`, `fstatat`), until `act` says it is done (true), or until
/// `stop`. Quicker than `Quality079StagingWatcher` (a listing through `FileManager`, each time a new one), whose first
/// look at a new file comes after the moment `Quality079Loop2StagedAccessAcceptanceTests` looks for.
final class Quality079Loop2Watcher: @unchecked Sendable {
    private let lock = NSLock()
    private var stopping = false
    private let finished = DispatchSemaphore(value: 0)

    init(folder: URL, _ act: @escaping @Sendable (_ name: UnsafePointer<CChar>, _ folder: Int32) -> Bool) {
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            defer { finished.signal() }
            let listing = opendir(folder.path), directory = open(folder.path, O_RDONLY | O_DIRECTORY)
            defer {
                if let listing { closedir(listing) }
                if directory >= 0 { close(directory) }
            }
            ready.signal()
            guard let listing, directory >= 0 else { return }
            while !isStopping {
                rewinddir(listing)
                while let entry = readdir(listing) {
                    let done = withUnsafeMutablePointer(to: &entry.pointee.d_name) { field in
                        field.withMemoryRebound(to: CChar.self, capacity: 3) { name in
                            guard name[0] == 0x2E, name[1] != 0, !(name[1] == 0x2E && name[2] == 0) else { return false }
                            return act(UnsafePointer(name), directory)
                        }
                    }
                    if done { return }
                }
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()  // the folder open before the save starts
    }

    private var isStopping: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopping
    }

    /// Stops the watching, and waits for its thread to be done.
    func stop() {
        lock.lock()
        stopping = true
        lock.unlock()
        finished.wait()
    }
}
#endif
