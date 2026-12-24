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

struct Quality079Loop2StagedAccessAcceptanceTests {
    typealias Account = Quality079OtherAccount
    typealias Policy = Quality079LinkedAccessAcceptanceTests.Policy
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    static let attempts = 400

    enum Write: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case linked
        case generated
        var testDescription: String { rawValue }
    }

    struct Sighting: Sendable {
        let readable: Bool?
        let empty: Bool
        let mode: Int
        let kept: Int32
    }

    static let cases: [(Write, Policy)] = [(.linked, .denied), (.linked, .inheritedGrant), (.generated, .inheritedGrant)]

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

    static func watching(_ folder: URL, _ save: () throws -> Void) -> (sighting: Sighting?, threw: (any Error)?) {
        let seen = Quality079Box<Sighting?>(nil)
        let watcher = Quality079Loop2Watcher(folder: folder) { name, directory in
            let fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { return false }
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

struct Quality079Loop2EmptyProfileAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    typealias Switch = Quality079LinkedSavesAcceptanceTests.Switch
    typealias Profiles = Quality079ProfileSwitchAcceptanceTests.Profiles
    typealias Save = Quality079ProfileSwitchAcceptanceTests.Save
    static var fm: FileManager { .default }

    static func emptyProfileA(_ kind: Switch, _ name: String) throws -> Profiles {
        let root = try Links.folder("loop2-\(name)")
        let profiles = try Profiles(kind, config: root.appendingPathComponent("allinoneime/config.json"),
                                    dotfiles: root.appendingPathComponent("dotfiles", isDirectory: true), a: Links.profileA, b: Links.profileB)
        try fm.removeItem(at: profiles.fileA)
        return profiles
    }

    static func text(_ data: Data?) -> String { data.map { String(decoding: $0, as: UTF8.self) } ?? "<no file>" }
    static func maxTokens(_ data: Data?) -> Int? { Links.object(data)?["maxTokens"] as? Int }

    enum Opening: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case loaded
        case freshGiven
        var testDescription: String { rawValue }

        func store(_ url: URL) -> SettingsStore {
            self == .loaded ? SettingsStore(configURL: url) : SettingsStore(configURL: url, fresh: { Config.default })
        }
    }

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

    typealias Reload = Quality079ProfileSwitchAcceptanceTests.Reload

    @Test(arguments: Reload.allCases, Opening.allCases)
    func settingsReloadedOnAnEmptyProfileNeverSavesIntoAProfileSwitchedTo(_ reload: Reload, _ opening: Opening) throws {
        let root = try Links.folder("loop2-reload-\(reload.rawValue)-\(opening.rawValue)")
        let dotfiles = root.appendingPathComponent("dotfiles", isDirectory: true)
        let profiles = try Profiles(.fileLink, config: root.appendingPathComponent("allinoneime/config.json"), dotfiles: dotfiles,
                                    a: Links.profileA, b: Links.profileB)
        let fileC = dotfiles.appendingPathComponent("c.json")
        let store = opening.store(profiles.config)
        try #require(store.config.maxTokens == 1234, "setup: Settings didn't read profile A")
        Thread.sleep(forTimeInterval: 0.05)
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

    enum NewUser: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case noFolder
        case noFile
        case deletedLater
        var testDescription: String { rawValue }
    }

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

    enum Placement: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case plain
        case linked
        var testDescription: String { rawValue }
    }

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
        ready.wait()
    }

    private var isStopping: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopping
    }

    func stop() {
        lock.lock()
        stopping = true
        lock.unlock()
        finished.wait()
    }
}
#endif
