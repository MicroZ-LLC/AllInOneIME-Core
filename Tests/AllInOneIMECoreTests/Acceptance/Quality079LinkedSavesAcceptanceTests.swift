#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079LinkedSavesAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    enum Switch: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case fileLink
        case folderLink
        var testDescription: String { rawValue }
    }

    @Test(arguments: Switch.allCases)
    func aProfileSwitchedDuringConfigChangeNeverGetsTheOtherProfilesEdit(_ kind: Switch) throws {
        let root = try Links.folder("change-\(kind.rawValue)")
        let dotfiles = root.appendingPathComponent("dotfiles", isDirectory: true)
        let config = root.appendingPathComponent("allinoneime/config.json")
        try Self.fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fileA: URL, fileB: URL, switched: URL, toB: String
        switch kind {
        case .fileLink:
            fileA = dotfiles.appendingPathComponent("a.json")
            fileB = dotfiles.appendingPathComponent("b.json")
            try Self.fm.createDirectory(at: dotfiles, withIntermediateDirectories: true)
            switched = config
            toB = fileB.path
            try Self.fm.createSymbolicLink(atPath: config.path, withDestinationPath: fileA.path)
        case .folderLink:
            let profiles = dotfiles.appendingPathComponent("profiles", isDirectory: true)
            let a = profiles.appendingPathComponent("a", isDirectory: true), b = profiles.appendingPathComponent("b", isDirectory: true)
            for folder in [a, b] { try Self.fm.createDirectory(at: folder, withIntermediateDirectories: true) }
            fileA = a.appendingPathComponent("config.json")
            fileB = b.appendingPathComponent("config.json")
            switched = profiles.appendingPathComponent("current")
            toB = "b"
            try Self.fm.createSymbolicLink(atPath: switched.path, withDestinationPath: "a")
            try Self.fm.createSymbolicLink(atPath: config.path, withDestinationPath: switched.appendingPathComponent("config.json").path)
        }
        try Links.profileA.write(to: fileA)
        try Links.profileB.write(to: fileB)
        for file in [fileA, fileB] { try Self.fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        try #require((try? Data(contentsOf: config)) == Links.profileA, "setup: config.json doesn't lead to profile A")

        var didSwitch = false
        var threw: (any Error)?
        do {
            try Config.change(at: config) { edited in
                try Self.fm.removeItem(at: switched)
                try Self.fm.createSymbolicLink(atPath: switched.path, withDestinationPath: toB)
                didSwitch = true
                edited.maxTokens += 1
            }
        } catch {
            threw = error
        }
        try #require(didSwitch, "setup: Config.change never ran its change (\(String(describing: threw)))")

        let bNow = try? Data(contentsOf: fileB)
        #expect(bNow == Links.profileB, "B got A's edit: it now holds \(String(decoding: bNow ?? Data(), as: UTF8.self))")
        #expect((try? Self.fm.destinationOfSymbolicLink(atPath: switched.path)) == toB, "the switched link no longer leads to B")
        let aNow = try? Data(contentsOf: fileA)
        if threw != nil {
            #expect(aNow == Links.profileA, "the save was refused, but A changed")
        } else {
            let object = Links.object(aNow)
            #expect(object?["maxTokens"] as? Int == 1235 && object?["typeOut"] as? Bool == false
                        && object?["questionBackend"] as? String == "geminiSession",
                    "the save succeeded, but A, the file it read, doesn't hold its edit: \(String(decoding: aNow ?? Data(), as: UTF8.self))")
        }
    }

    enum Placement: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case plain
        case linked
        var testDescription: String { rawValue }
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process ignores a folder's permissions (root): the case can't be made"),
          arguments: Placement.allCases)
    func aSaveIntoAFolderThatCanBeSearchedButNotListedGoesThrough(_ placement: Placement) throws {
        let root = try Links.folder("listing-\(placement.rawValue)")
        let config = root.appendingPathComponent("allinoneime/config.json")
        let file = placement == .plain ? config : root.appendingPathComponent("dotfiles/config.json")
        let folder = file.deletingLastPathComponent()
        for made in [config.deletingLastPathComponent(), folder] { try Self.fm.createDirectory(at: made, withIntermediateDirectories: true) }
        try Quality079ConfigWritersAcceptanceTests.userFile.write(to: file)
        try Self.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        if placement == .linked { try Self.fm.createSymbolicLink(at: config, withDestinationURL: file) }
        try Self.fm.setAttributes([.posixPermissions: 0o300], ofItemAtPath: folder.path)
        defer { try? Self.fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        try #require((try? Self.fm.contentsOfDirectory(atPath: folder.path)) == nil, "setup: the 0300 folder can be listed")
        try #require((try? Data(contentsOf: config)) == Quality079ConfigWritersAcceptanceTests.userFile,
                     "setup: config.json can't be read by name")

        var threw: (any Error)?
        do { try Config.change(at: config) { $0.typeOut = true } } catch { threw = error }

        #expect(threw == nil, "the save failed: \(String(describing: threw))")
        #expect(Links.mode(folder) == 0o300, "the folder is now \(Links.octal(Links.mode(folder)))")
        if placement == .linked {
            #expect(Links.isLink(config) && (try? Self.fm.destinationOfSymbolicLink(atPath: config.path)) == file.path,
                    "config.json is no longer the link to the dotfiles file")
        }
        let object = Links.object(try? Data(contentsOf: file))
        #expect(object?["typeOut"] as? Bool == true && object?["maxTokens"] as? Int == 1234,
                "the change isn't in the file: \(String(describing: object))")
    }
}

#if canImport(Darwin)
extension Quality079LinkedSavesAcceptanceTests {
    typealias Writer = Quality079PrivateWritersAcceptanceTests.Writer
    typealias Access = Quality079InheritedAccessAcceptanceTests

    enum Target: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case missing
        case existing
        var testDescription: String { rawValue }
    }

    @Test(arguments: [Writer.config, .configPatch, .jargon], Target.allCases)
    func aLinkedFileInAFolderThatPassesOnReadAccessGainsNoAccess(_ writer: Writer, _ target: Target) throws {
        let place = try Quality079PrivateWritersAcceptanceTests.place("acl-linked-\(writer.rawValue)-\(target.rawValue)")
        let url = writer.url(in: place.folder)
        let file = place.elsewhere.appendingPathComponent("dotfiles-" + url.lastPathComponent)
        if target == .existing {
            try writer.earlier.write(to: file)
            try Self.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        try Self.fm.createSymbolicLink(at: url, withDestinationURL: file)
        try Access.add(Access.inheritedGrant, to: place.elsewhere)
        try #require(!Access.allowing(place.elsewhere).isEmpty, "setup: the dotfiles folder's access list has no entry")
        if target == .existing { try #require(Access.allowing(file).isEmpty, "setup: the linked file has an access list") }

        try writer.run(in: place.folder, scratch: place.scratch)

        #expect(Links.isLink(url) && (try? Self.fm.destinationOfSymbolicLink(atPath: url.path)) == file.path,
                "\(writer): its link was replaced")
        let now = try? Data(contentsOf: file)
        #expect(now != nil && now != writer.earlier, "\(writer): its change isn't in the linked file")
        #expect(Access.mode(file) == 0o600, "\(writer): the linked file is \(Access.octal(Access.mode(file)))")
        let allowing = Access.allowing(file)
        #expect(allowing.isEmpty,
                "\(writer): the linked file, \(Access.octal(Access.mode(file))), is readable by others all the same: \(allowing)")
    }
}
#endif
#endif
