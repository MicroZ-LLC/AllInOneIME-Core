#if canImport(Darwin)
import AllInOneIMETestSupport
import Darwin
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079InheritedAccessAcceptanceTests {
    typealias Writer = Quality079PrivateWritersAcceptanceTests.Writer
    typealias Session = Quality079PrivateSessionFilesAcceptanceTests
    static var fm: FileManager { .default }

    static let inheritedGrant = "group:everyone allow read,list,search,file_inherit,directory_inherit"
    static let grant = "group:everyone allow read"

    static func add(_ entry: String, to url: URL) throws {
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = ["+a", entry, url.path]
        try chmod.run()
        chmod.waitUntilExit()
        guard chmod.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path]) }
    }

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
