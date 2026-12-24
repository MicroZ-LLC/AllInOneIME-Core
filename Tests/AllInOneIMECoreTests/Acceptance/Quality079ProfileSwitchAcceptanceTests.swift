#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079ProfileSwitchAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    typealias Switch = Quality079LinkedSavesAcceptanceTests.Switch
    static var fm: FileManager { .default }

    struct Profiles {
        let config: URL, fileA: URL, fileB: URL
        let switched: URL, toB: String

        init(_ kind: Switch, config: URL, dotfiles: URL, a: Data, b: Data) throws {
            self.config = config
            try Quality079ProfileSwitchAcceptanceTests.fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
            switch kind {
            case .fileLink:
                (fileA, fileB) = (dotfiles.appendingPathComponent("a.json"), dotfiles.appendingPathComponent("b.json"))
                try Quality079ProfileSwitchAcceptanceTests.fm.createDirectory(at: dotfiles, withIntermediateDirectories: true)
                (switched, toB) = (config, fileB.path)
                try a.write(to: fileA)
                try Quality079ProfileSwitchAcceptanceTests.fm.createSymbolicLink(atPath: config.path, withDestinationPath: fileA.path)
            case .folderLink:
                let profiles = dotfiles.appendingPathComponent("profiles", isDirectory: true)
                let folderA = profiles.appendingPathComponent("a", isDirectory: true), folderB = profiles.appendingPathComponent("b", isDirectory: true)
                for folder in [folderA, folderB] { try Quality079ProfileSwitchAcceptanceTests.fm.createDirectory(at: folder, withIntermediateDirectories: true) }
                (fileA, fileB) = (folderA.appendingPathComponent("config.json"), folderB.appendingPathComponent("config.json"))
                (switched, toB) = (profiles.appendingPathComponent("current"), "b")
                try a.write(to: fileA)
                try Quality079ProfileSwitchAcceptanceTests.fm.createSymbolicLink(atPath: switched.path, withDestinationPath: "a")
                try Quality079ProfileSwitchAcceptanceTests.fm.createSymbolicLink(atPath: config.path, withDestinationPath: switched.appendingPathComponent("config.json").path)
            }
            try b.write(to: fileB)
            for (file, age) in [(fileA, -7200.0), (fileB, -3600.0)] {
                try Quality079ProfileSwitchAcceptanceTests.fm.setAttributes([.posixPermissions: 0o644, .modificationDate: Date(timeIntervalSinceNow: age)], ofItemAtPath: file.path)
            }
        }

        func switchToB() throws {
            try Quality079ProfileSwitchAcceptanceTests.fm.removeItem(at: switched)
            try Quality079ProfileSwitchAcceptanceTests.fm.createSymbolicLink(atPath: switched.path, withDestinationPath: toB)
        }

        var stillSwitchedToB: Bool { (try? Quality079ProfileSwitchAcceptanceTests.fm.destinationOfSymbolicLink(atPath: switched.path)) == toB }
    }

    static func text(_ data: Data?) -> String { String(decoding: data ?? Data(), as: UTF8.self) }

    enum Save: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case save
        case onQuit
        var testDescription: String { rawValue }
    }

    @Test(arguments: Switch.allCases, Save.allCases)
    func settingsNeverSavesAnEditIntoAProfileSwitchedToBeforeItReloads(_ kind: Switch, _ save: Save) throws {
        let root = try Links.folder("settings-\(kind.rawValue)-\(save.rawValue)")
        let profiles = try Profiles(kind, config: root.appendingPathComponent("allinoneime/config.json"),
                                    dotfiles: root.appendingPathComponent("dotfiles", isDirectory: true), a: Links.profileA, b: Links.profileB)
        let store = SettingsStore(configURL: profiles.config)
        try #require(store.canSave && store.config.maxTokens == 1234, "setup: Settings didn't read profile A (\(String(describing: store.loadError)))")

        try profiles.switchToB()
        store.config.maxTokens += 1
        switch save {
        case .save: store.save()
        case .onQuit: store.saveOnQuit()()
        }

        let bNow = try? Data(contentsOf: profiles.fileB)
        #expect(bNow == Links.profileB, "B got the edit made on A: it now holds \(Self.text(bNow))")
        #expect(profiles.stillSwitchedToB, "the switched link no longer leads to B")
        let aNow = try? Data(contentsOf: profiles.fileA)
        let object = Links.object(aNow)
        let edited = object?["maxTokens"] as? Int == 1235 && object?["typeOut"] as? Bool == false
            && object?["questionBackend"] as? String == "geminiSession"
        switch save {
        case .save where store.saveError != nil:
            #expect(aNow == Links.profileA, "the save was refused (\(store.saveError ?? "")), but A changed: \(Self.text(aNow))")
        case .save:
            #expect(edited, "the save says it worked, but A, the profile it was made on, doesn't hold the edit: \(Self.text(aNow))")
        case .onQuit:
            #expect(aNow == Links.profileA || edited, "A is neither as it was nor holds the edit: \(Self.text(aNow))")
        }
    }

    enum Reload: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case direct
        case fileRead
        var testDescription: String { rawValue }
    }

    @Test(arguments: Reload.allCases)
    func settingsSavesIntoTheProfileItReadAfterASwitch(_ reload: Reload) throws {
        let root = try Links.folder("settings-reloaded-\(reload.rawValue)")
        let profiles = try Profiles(.fileLink, config: root.appendingPathComponent("allinoneime/config.json"),
                                    dotfiles: root.appendingPathComponent("dotfiles", isDirectory: true), a: Links.profileA, b: Links.profileB)
        let store = SettingsStore(configURL: profiles.config)
        try #require(store.config.maxTokens == 1234, "setup: Settings didn't read profile A")
        Thread.sleep(forTimeInterval: 0.05)
        try profiles.switchToB()
        try #require(SettingsStore.modificationDate(profiles.config) != store.fileDate, "setup: the switch left config.json's date as it was")

        switch reload {
        case .direct: store.reloadIfChanged()
        case .fileRead:
            let read = try #require(SettingsStore.FileRead(profiles.config, since: store.fileDate), "setup: no read")
            try #require(store.reloadIfChanged(read), "setup: Settings didn't take the read")
        }
        try #require(store.config.maxTokens == 4321 && store.config.provider == .openai, "setup: Settings doesn't show B after reloading")
        store.config.maxTokens = 4322
        store.save()

        #expect(store.saveError == nil, "the save into B, the profile Settings shows, failed: \(store.saveError ?? "")")
        let object = Links.object(try? Data(contentsOf: profiles.fileB))
        #expect(object?["maxTokens"] as? Int == 4322 && object?["provider"] as? String == "openai",
                "B, the profile Settings read and shows, doesn't hold the edit: \(String(describing: object))")
        #expect((try? Data(contentsOf: profiles.fileA)) == Links.profileA, "A, the profile switched from, changed")
    }

    final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private let action: () throws -> Void

        init(_ action: @escaping () throws -> Void) { self.action = action }

        var ran: Bool {
            lock.lock()
            defer { lock.unlock() }
            return done
        }

        func run() {
            lock.lock()
            defer { lock.unlock() }
            guard !done else { return }
            done = true
            try? action()
        }
    }

    @Test(arguments: Switch.allCases)
    func aSyncRunNeverWritesIntoAProfileSwitchedToDuringIt(_ kind: Switch) throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-switch-\(kind.rawValue)")
        let other = ProbeMac("q079-switch-o-\(kind.rawValue)", in: world, drive: drive) { $0.awsProfile = "work" }
        other.sync(at: pt(1))
        let mac = ProbeMac("q079-switch-m-\(kind.rawValue)", in: world, drive: drive)
        let base = try #require(Links.object(try Data(contentsOf: mac.engine.configURL)), "setup: this Mac's config isn't JSON")
        try #require(base["awsProfile"] as? String != "work", "setup: this Mac's AWS profile is the other Mac's already")
        func profile(_ name: String) throws -> Data {
            var object = base
            object["profile"] = name
            return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        }
        let (a, b) = (try profile("A"), try profile("B"))
        try Self.fm.removeItem(at: mac.engine.configURL)
        let profiles = try Profiles(kind, config: mac.engine.configURL, dotfiles: mac.dir.appendingPathComponent("dotfiles", isDirectory: true),
                                    a: a, b: b)
        try #require((try? Data(contentsOf: mac.engine.configURL)) == a, "setup: config.json doesn't lead to profile A")
        let switching = Once { try profiles.switchToB() }
        mac.engine.environment = ICloudSync.Environment(awsProfiles: {
            switching.run()
            return ["default", "work"]
        })

        let report = mac.sync(at: pt(2))
        try #require(switching.ran, "setup: the run never checked the AWS profile from iCloud (\(report.outcome), applied \(report.applied))")

        let bNow = try? Data(contentsOf: profiles.fileB)
        #expect(bNow == b, "B, switched to during the run, got its write: its AWS profile is now \(String(describing: Links.object(bNow)?["awsProfile"]))")
        #expect(profiles.stillSwitchedToB, "the switched link no longer leads to B")
        let aNow = try? Data(contentsOf: profiles.fileA)
        let object = Links.object(aNow)
        #expect(aNow == a || (object?["awsProfile"] as? String == "work" && object?["profile"] as? String == "A"),
                "A, the profile the run read, is neither as it was nor holds what came in: \(Self.text(aNow))")
    }
}
#endif
