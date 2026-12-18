// POSIX links, file modes and folder permissions only (see Quality079PrivateConfigFilesAcceptanceTests); the Mac's
// access lists in their own block below.
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// PR #17's independent review, round 4 (at 4c83697): the saves of the files the user manages (config.json, the jargon
/// list), whose link a write follows (`SystemFileOps.writeFollowingLinks`).
/// - "Config.change can apply one profile's edit to another" (Config.swift:842): `Config.change` loads the config through
///   the link (profile A), runs its caller's change, then `AIConfig.writing` reads the file again through the link
///   (`patchingFile`'s `readFollowingLinks`) and binds the write to that second read. A link switched to profile B in
///   between (a dotfiles tool switching profiles) is never seen: B gets A's edit (`maxTokens` 1234 + 1). Decided (the
///   review's): the save is bound to the file `Config.change` read; it writes there or is refused. The seam is the
///   change itself, which runs between the two reads.
/// - "Saves now require permission to list the containing directory" (Platform/PrivateFiles.swift:211): a save that
///   read the file first opens its folder with `O_RDONLY | O_DIRECTORY`, which needs read (listing) permission on the
///   folder. A folder the user can search and write but not list (0300) holds a config.json they can read and replace
///   by name: before PR #17 a save went through; now it fails at the open. Decided: a save needs what replacing the file
///   by name needs (search and write on its folder), never the listing.
/// - "Linked config and jargon files can gain read access through inherited ACLs" (Platform/PrivateFiles.swift:80): see
///   the Mac's block at the end.
struct Quality079LinkedSavesAcceptanceTests {
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    // MARK: - Config.change across a profile switch

    /// Which link the profile switch re-points.
    enum Switch: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// config.json is a link to `dotfiles/a.json`, re-pointed to `dotfiles/b.json`.
        case fileLink
        /// config.json is a link to `dotfiles/profiles/current/config.json`, `current` a link to the profile's folder
        /// (`a`), switched to `b` (`ln -sfn b current`).
        case folderLink
        var testDescription: String { rawValue }
    }

    /// `Config.change` (the input menu's edits, every caller outside Settings) on config.json linked to profile A
    /// (`maxTokens` 1234); its change switches the link to profile B (`maxTokens` 4321, `provider` openai) and adds one
    /// to `maxTokens`. After it: B keeps its bytes; the switched link still leads to B; and A is either untouched (the
    /// save refused: it threw) or holds the change (`maxTokens` 1235, `typeOut` and the rest of A as they were).
    /// (Fails today: B holds `maxTokens` 1235, A's edit written into the profile switched to.)
    @Test(arguments: Switch.allCases)
    func aProfileSwitchedDuringConfigChangeNeverGetsTheOtherProfilesEdit(_ kind: Switch) throws {
        let root = try Links.folder("change-\(kind.rawValue)")
        let dotfiles = root.appendingPathComponent("dotfiles", isDirectory: true)
        let config = root.appendingPathComponent("allinoneime/config.json")
        try Self.fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The two profiles' files, the link the switch re-points and what it points to then.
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
                // Between `Config.change`'s read (done: `edited` is A's) and its write: the profile switched.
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

    // MARK: - A folder that can be searched but not listed

    /// Where the config file is, in a folder of mode 0300 (the user writes and searches it, can't list it).
    enum Placement: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// config.json itself, in a config folder of 0300.
        case plain
        /// The file config.json links to, in a dotfiles folder of 0300.
        case linked
        var testDescription: String { rawValue }
    }

    /// config.json (the user's, 0600) in a folder of 0300: it reads by name (setup), and `Config.change` saves a change
    /// to it: no error, the change and the rest of the file on disk, the folder still 0300 (a save never changes it),
    /// a link still that link. (Fails today: `Config.change` throws "permission denied" opening the folder
    /// (`openFolder`'s `O_RDONLY`), nothing saved.) Skipped, visibly, for root (permissions don't hold).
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

// MARK: - A linked file in a folder that passes access on (the Mac's access lists)

#if canImport(Darwin)
/// "Linked config and jargon files can gain read access through inherited ACLs" (Platform/PrivateFiles.swift:80): the
/// write of a file the user manages through a link (`writeFollowingLinks`) makes its new file in the linked file's own
/// folder and renames it over that file, `shared`: the access list that folder passes on to new files
/// (`file_inherit`) is left on it. A dotfiles folder that gives every account read access to what is made in it turns
/// a 0600 config.json or jargon list (or one about to be made, a link to nothing) readable by every account, though its
/// mode says the user's alone. Decided (the review's): the write never widens access: no entry the file didn't have
/// before (a new one: none) allows anything after it; its mode as it was (a new one 0600). Whether an entry the user
/// gave the file itself is carried over is not decided here (the file before these tests had none).
extension Quality079LinkedSavesAcceptanceTests {
    typealias Writer = Quality079PrivateWritersAcceptanceTests.Writer
    typealias Access = Quality079InheritedAccessAcceptanceTests

    /// The linked file before the write.
    enum Target: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// None: the link leads to nothing (the write makes the file).
        case missing
        /// The user's file, 0600, with no access list (made before the folder passed anything on).
        case existing
        var testDescription: String { rawValue }
    }

    /// Each writer of a file the user manages (config.json whole and patched, the jargon list a sync run brings), through
    /// its entry point, its path a link to a file in a folder (the user's dotfiles, 0755) that passes read access for
    /// every account on to new files. After it: the link stays that link, the linked file holds the writer's change, it
    /// is 0600, and no entry of its access list allows anything. (Fails today for every case: the new file made in the
    /// dotfiles folder keeps "group:everyone inherited allow read" through the rename.)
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
