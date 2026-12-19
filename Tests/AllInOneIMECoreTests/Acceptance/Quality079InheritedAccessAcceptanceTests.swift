// The Mac's access lists (ACLs, `chmod +a`) only: entries a folder passes on to what is made in it, which a file's mode
// bits don't override. (Linux's POSIX ACLs are kept to the mode by their mask: a 0600 file's named entries give nothing.)
#if canImport(Darwin)
import AllInOneIMETestSupport
import Darwin
import Foundation
import Testing
@testable import AllInOneIMECore

/// PR #17's independent review, round 3, finding "Inherited macOS ACLs can expose files with mode 0600"
/// (Platform/PrivateFiles.swift:142): on the Mac a folder's access list may hold entries that every new file in it gets
/// (`file_inherit`), such as read access for every account (`group:everyone`). The private write makes its new file in
/// the folder and gives it 0600 (`open` with the mode, `fchmod`): the mode bits leave the inherited entry as it is, so
/// another account can read the file, during staging and after the rename, though its mode says it is the user's
/// alone. A credential file already holding the bytes, 0600, is kept as it is (`narrowedInPlace`) whatever its access
/// list allows.
///
/// Decided (the review's): a private file is the user's alone, its access list too: once a writer is done, no entry of
/// the file's access list allows anything (its mode alone says who may read it), whatever the folder passes on and
/// whatever the file had; and a folder the private write makes for one (0700) is the user's alone in the same way.
/// What the tests can't see: the staging. The bytes go into the new file before the rename; an entry taken off only
/// after them leaves them readable meanwhile (For the implementer: before the first byte).
struct Quality079InheritedAccessAcceptanceTests {
    typealias Writer = Quality079PrivateWritersAcceptanceTests.Writer
    typealias Session = Quality079PrivateSessionFilesAcceptanceTests
    static var fm: FileManager { .default }

    /// Read access for every account, passed on to each file made in the folder and to each folder made in it.
    static let inheritedGrant = "group:everyone allow read,list,search,file_inherit,directory_inherit"
    /// Read access for every account, on a file.
    static let grant = "group:everyone allow read"

    /// `entry` added to `url`'s access list (`chmod +a`).
    static func add(_ entry: String, to url: URL) throws {
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = ["+a", entry, url.path]
        try chmod.run()
        chmod.waitUntilExit()
        guard chmod.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path]) }
    }

    /// The entries of `url`'s access list (not followed if a link) that allow anything, as `acl_to_text` says them;
    /// empty when it has none (no access list, or one that only denies).
    static func allowing(_ url: URL) -> [String] {
        guard let acl = acl_get_link_np(url.path, ACL_TYPE_EXTENDED) else { return [] }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var allows = 0
        var entry: acl_entry_t?
        var which = ACL_FIRST_ENTRY.rawValue
        while acl_get_entry(acl, which, &entry) == 0, let current = entry {
            var tag = ACL_UNDEFINED_TAG
            if acl_get_tag_type(current, &tag) == 0, tag == ACL_EXTENDED_ALLOW { allows += 1 }
            which = ACL_NEXT_ENTRY.rawValue
        }
        guard allows > 0 else { return [] }
        guard let text = acl_to_text(acl, nil) else { return ["\(allows) allowing entries"] }
        defer { acl_free(UnsafeMutableRawPointer(text)) }
        return String(cString: text).split(separator: "\n").map(String.init).filter { $0.contains("allow") }
    }

    static func mode(_ url: URL) -> Int? { (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }
    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }

    // MARK: - A folder that passes read access on

    /// Each writer of a private file (Quality079PrivateWritersAcceptanceTests' table, through its entry point), its earlier
    /// version's file there (0644), the file's folder passing read access for every account on to new files: after it,
    /// its change is on disk, its file is 0600 (controls), and no entry of the file's access list allows anything.
    /// (Fails today for every writer: the new file inherits "group:everyone inherited allow read".)
    @Test(arguments: Writer.allCases)
    func aPrivateFileMadeInAFolderThatPassesOnReadAccessIsTheUsersAlone(_ writer: Writer) throws {
        let place = try Quality079PrivateWritersAcceptanceTests.place("acl-\(writer.rawValue)")
        let url = writer.url(in: place.folder)
        try Self.fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writer.earlier.write(to: url)
        try Self.fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try Self.add(Self.inheritedGrant, to: url.deletingLastPathComponent())
        try #require(!Self.allowing(url.deletingLastPathComponent()).isEmpty, "setup: the folder's access list has no entry")

        try writer.run(in: place.folder, scratch: place.scratch)

        let now = try? Data(contentsOf: url)
        #expect(now != nil && now != writer.earlier, "\(writer): its change isn't on disk")
        #expect(Self.mode(url) == 0o600, "\(writer): its file is \(Self.octal(Self.mode(url)))")
        let allowing = Self.allowing(url)
        #expect(allowing.isEmpty, "\(writer): its file, \(Self.octal(Self.mode(url))), is readable by others all the same: \(allowing)")
    }

    /// A writer whose file's folder is made by the private write (`SystemFileOps.createPrivateFolder`: 0700, the user's
    /// alone): config.json's (`Config.write`) and the credential files' (`writeCredential`), the folder made in one that
    /// passes read access on to new folders and files. After it: neither the folder made nor the file has an entry that
    /// allows anything. (Fails today: both inherit the entry.)
    @Test(arguments: [Writer.config, .providerSettings, .claudeMCP, .kiroMCP])
    func aPrivateFolderMadeInAFolderThatPassesOnReadAccessIsTheUsersAlone(_ writer: Writer) throws {
        let place = try Quality079PrivateWritersAcceptanceTests.place("acl-folder-\(writer.rawValue)")
        try Self.add(Self.inheritedGrant, to: place.folder)
        let made = place.folder.appendingPathComponent("made", isDirectory: true)
        let url = writer.url(in: made)
        try #require(!Self.fm.fileExists(atPath: url.deletingLastPathComponent().path), "setup: the file's folder is there")

        try writer.run(in: made, scratch: place.scratch)

        let folder = url.deletingLastPathComponent()
        #expect(Self.mode(folder) == 0o700, "\(writer): the folder made is \(Self.octal(Self.mode(folder)))")
        let folderAllowing = Self.allowing(folder)
        #expect(folderAllowing.isEmpty, "\(writer): the folder made for its file, \(Self.octal(Self.mode(folder))), lets others in: \(folderAllowing)")
        #expect(Self.mode(url) == 0o600, "\(writer): its file is \(Self.octal(Self.mode(url)))")
        let allowing = Self.allowing(url)
        #expect(allowing.isEmpty, "\(writer): its file, \(Self.octal(Self.mode(url))), is readable by others all the same: \(allowing)")
    }

    // MARK: - A credential file kept as it is

    /// A credential file that holds what its writer writes already, 0600, whose access list gives every account read
    /// access (the user's, or an earlier write's): its writer (as a session's start runs it) leaves it, or a new file in
    /// its place, holding its content with no entry that allows anything. (Fails today: the file is kept as it is,
    /// `narrowedInPlace` looks at its mode only, and every account can still read the key.)
    @Test(arguments: Session.CredentialFile.allCases)
    func aCredentialFileKeptAsItIsIsTheUsersAlone(_ file: Session.CredentialFile) throws {
        let place = try Session.Place("acl-kept-\(file.rawValue)")
        let url = file.url(in: place.session)
        try Self.fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #require(!file.content.isEmpty, "setup: nothing to write")
        try file.content.write(to: url)
        try Self.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        try Self.add(Self.grant, to: url)
        try #require(!Self.allowing(url).isEmpty, "setup: the file's access list has no entry")

        #expect(file.run(place.store, user: place.user), "\(file): its writer failed")

        #expect((try? Data(contentsOf: url)) == file.content, "\(file): it doesn't hold what its writer writes")
        #expect(Self.mode(url) == 0o600, "\(file): it is \(Self.octal(Self.mode(url)))")
        let allowing = Self.allowing(url)
        #expect(allowing.isEmpty, "\(file): kept as it was, every account can still read it: \(allowing)")
    }
}
#endif
