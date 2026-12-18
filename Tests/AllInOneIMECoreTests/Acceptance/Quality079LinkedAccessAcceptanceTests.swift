// POSIX links, file modes and access lists: the Mac's (`chmod +a`) and Linux's POSIX ACLs (set and read through the
// `system.posix_acl_*` extended attributes, as setfacl does).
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

/// PR #17's independent review, round 5 (at fdc403a), finding "Replacing a linked file can grant new readers access"
/// (Platform/PrivateFiles.swift:261, privacy). A file the user manages through a link (config.json, the jargon list:
/// `writeFollowingLinks`) is replaced by a new file made in its own folder, with its mode as it was and no access list
/// (`clearAccessList`, the round-4 fix). Who may read a file isn't its mode alone:
/// - The file's own access list may keep an account out that the mode lets in: a 0644 file whose list denies an account
///   reading it. The new file has no list: that account reads the new bytes (the Mac; Linux the same, a named entry of
///   no permissions).
/// - On Linux, the folder's default ACL passes its named entries on to each file made in it, and `clearAccessList` does
///   nothing there: a 0640 file (group read) is replaced by one whose mask (its group bits, r) lets a named account the
///   folder grants read access read it, an account that could not read the file before.
///
/// Decided (the review's, and the maintainer's: "replacing a file must never leave it, or the file a symlink points to,
/// readable by more people than before"): no account can read the file after a save that couldn't before, nor its new
/// bytes while they are staged; its mode as it was (a linked file keeps its own). A save that can't keep the file's
/// policy may be refused instead (it throws, the file as it was), where the file itself kept the account out (`denied`);
/// where only its folder passes access on (`inheritedGrant`), the save goes through, as the Mac's does since round 4
/// (Quality079LinkedSavesAcceptanceTests): one behaviour on every platform.
struct Quality079LinkedAccessAcceptanceTests {
    typealias Writer = Quality079PrivateWritersAcceptanceTests.Writer
    typealias Account = Quality079OtherAccount
    typealias Links = Quality079ConfigLinksAcceptanceTests
    static var fm: FileManager { .default }

    /// The linked file before the save, and who may read it.
    enum Policy: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// 0644, its own access list denying the account reading it: others read it, that account doesn't.
        case denied
        /// 0640, no access list of its own; its folder passes on to each file made in it an entry that lets the account
        /// read it. The account isn't in the file's group: it can't read it.
        case inheritedGrant
        var testDescription: String { rawValue }
        var mode: Int { self == .denied ? 0o644 : 0o640 }
    }

    /// The file `url` links to, in `place.elsewhere` (the user's dotfiles), holding `earlier`, as `policy` has it.
    static func linkedFile(at url: URL, in place: (root: URL, folder: URL, scratch: URL, elsewhere: URL), holding earlier: Data,
                           _ policy: Policy) throws -> URL {
        let file = place.elsewhere.appendingPathComponent("dotfiles-" + url.lastPathComponent)
        try earlier.write(to: file)
        try fm.setAttributes([.posixPermissions: policy.mode], ofItemAtPath: file.path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: url, withDestinationURL: file)
        switch policy {
        case .denied: try Account.deny(file)
        case .inheritedGrant: try Account.grantInherited(place.elsewhere)
        }
        return file
    }

    // MARK: - After the save

    /// Each writer of a file the user manages (config.json whole and patched, the jargon list a sync run brings), through
    /// its entry point, its path a link to the user's file as `policy` has it. After it: the account still can't read the
    /// file; its mode is as it was; the link is that link; and the file holds the change (`inheritedGrant`; `denied`: or
    /// the save was refused and the file is as it was). (Fails today, every writer: `denied`, the new file has no list and
    /// the account reads it by others' bits, on the Mac and Linux; `inheritedGrant` on Linux, the new file has the folder's
    /// named entry, effective through its 0640 mask. `inheritedGrant` passes on the Mac: `clearAccessList`.)
    @Test(.enabled(if: Account.supported, "access lists can't be set on this system's temporary folder"),
          arguments: [Writer.config, .configPatch, .jargon], Policy.allCases)
    func aLinkedFileNeverBecomesReadableByAnAccountItKeptOut(_ writer: Writer, _ policy: Policy) throws {
        let place = try Quality079PrivateWritersAcceptanceTests.place("access-\(writer.rawValue)-\(policy.rawValue)")
        let url = writer.url(in: place.folder)
        let file = try Self.linkedFile(at: url, in: place, holding: writer.earlier, policy)
        try #require(Account.reads(file) == false, "setup: the account can read the linked file before the save")
        if policy == .denied { try #require(Links.mode(file).map { $0 & 0o004 != 0 } == true, "setup: others can't read it") }

        try writer.run(in: place.folder, scratch: place.scratch)

        let now = try? Data(contentsOf: file)
        let saved = now != nil && now != writer.earlier
        if policy == .inheritedGrant { #expect(saved, "\(writer): its change isn't in the linked file") }
        #expect(Links.isLink(url) && (try? Self.fm.destinationOfSymbolicLink(atPath: url.path)) == file.path,
                "\(writer): its link was replaced")
        #expect(Links.mode(file) == policy.mode, "\(writer): the linked file went from \(Links.octal(policy.mode)) to \(Links.octal(Links.mode(file)))")
        let reads = Account.reads(file)
        #expect(reads == false,
                "\(writer): the linked file, \(saved ? "saved" : "as it was"), \(Links.octal(Links.mode(file))), is readable by \(Account.label), whom it kept out before (\(String(describing: reads)))")
    }

    // MARK: - While the new bytes are staged

    /// The write itself (`writeFollowingLinks` with its read, as a patch of config.json makes it), config.json a link to
    /// the user's file as `policy` has it, the bytes long enough (32 MB past what was read) to be looked at while they are
    /// written: a thread of the test's own (`Quality079StagingWatcher`) opens the save's new file as soon as it holds a
    /// byte, and asks whether the account may read it. It may not; and after the save, as above. (Fails today as above:
    /// the new file, 0644 with no list or 0640 with the folder's entry on Linux, is readable by the account while its
    /// bytes are written.) What a check of the new file only once its bytes are in would miss.
    @Test(.enabled(if: Account.supported, "access lists can't be set on this system's temporary folder"),
          arguments: Policy.allCases)
    func theNewBytesAreNeverReadableByThatAccountWhileStaged(_ policy: Policy) throws {
        var seenStaged = false
        for attempt in 1...Quality079StagingRaceAcceptanceTests.tries where !seenStaged {
            let place = try Quality079PrivateWritersAcceptanceTests.place("staged-\(policy.rawValue)-\(attempt)")
            defer { try? Self.fm.removeItem(at: place.root) }
            let config = place.folder.appendingPathComponent("config.json")
            let file = try Self.linkedFile(at: config, in: place, holding: Quality079ConfigWritersAcceptanceTests.userFile, policy)
            try #require(Account.reads(file) == false, "setup: the account can read the linked file before the save")

            let read = try SystemFileOps.readFollowingLinks(config)
            var patch = read.data
            patch.append(Data(repeating: 0x0A, count: Quality079StagingRaceAcceptanceTests.padding))
            // Whether the account may read the save's new file, looked at once it holds a byte (opened: the same file
            // whatever its name is by then).
            let staged = Quality079Box<Bool?>(nil)
            let watcher = Quality079StagingWatcher(folder: file.deletingLastPathComponent()) { new in
                let fd = open(new.path, O_RDONLY | O_NOFOLLOW)
                guard fd >= 0 else { return false }  // not there any more (renamed), or not this user's to open yet
                defer { close(fd) }
                var info = stat()
                guard fstat(fd, &info) == 0, info.st_size > 0 else { return false }
                staged.value = Account.reads(fd)
                return true
            }
            var threw: (any Error)?
            do {
                try SystemFileOps.writeFollowingLinks(patch, to: config, readFrom: read.file)
            } catch {
                threw = error
            }
            watcher.stop()
            guard let readable = staged.value else { continue }  // never seen holding a byte: tried again
            seenStaged = true

            #expect(readable == false, "\(policy): \(Account.label) may read the new file while its bytes are written")
            let now = try? Data(contentsOf: file)
            if policy == .inheritedGrant || threw == nil {
                #expect(now?.count == patch.count, "\(policy): the save isn't in the linked file (\(String(describing: threw)))")
            } else {
                #expect(now == Quality079ConfigWritersAcceptanceTests.userFile, "\(policy): the save was refused, but the file changed")
            }
            #expect(Links.mode(file) == policy.mode, "\(policy): the linked file went from \(Links.octal(policy.mode)) to \(Links.octal(Links.mode(file)))")
            #expect(Account.reads(file) == false, "\(policy): after the save \(Account.label) may read the linked file")
        }
        #expect(seenStaged, "setup: in \(Quality079StagingRaceAcceptanceTests.tries) tries the save's new file was never seen holding a byte")
    }
}

/// An account other than the user's, which a file's access list keeps out or lets in: the Mac's `nobody` (named by an
/// entry of the Mac's access lists, `chmod +a`); on Linux the user id 4242 (a POSIX ACL entry names it by number: no
/// such account is needed). Whether it may read a file is worked out as the system does for an account that isn't the
/// file's owner: its access list's entries for it first, then the mode's group bits (when it is in the file's group)
/// or others' bits.
enum Quality079OtherAccount {
    #if canImport(Darwin)
    static let label = "nobody"

    /// Whether access lists can be set here: the Mac's volumes keep them.
    static let supported = true

    /// `file`'s own access list denies the account reading it.
    static func deny(_ file: URL) throws {
        try Quality079InheritedAccessAcceptanceTests.add("user:nobody deny read", to: file)
    }

    /// `folder` passes on to each file made in it an entry that lets the account read it.
    static func grantInherited(_ folder: URL) throws {
        try Quality079InheritedAccessAcceptanceTests.add("user:nobody allow read,file_inherit", to: folder)
    }

    /// The groups `nobody` is in (`id -G nobody`).
    static let groups: Set<UInt32> = {
        let id = Process(), out = Pipe()
        id.executableURL = URL(fileURLWithPath: "/usr/bin/id")
        id.arguments = ["-G", "nobody"]
        id.standardOutput = out
        guard (try? id.run()) != nil else { return [] }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        id.waitUntilExit()
        return Set(text.split(whereSeparator: \.isWhitespace).compactMap { UInt32($0) })
    }()

    /// Whether `nobody` may read what is open as `fd`.
    static func reads(_ fd: Int32) -> Bool? {
        var info = stat()
        guard fstat(fd, &info) == 0, !groups.isEmpty else { return nil }
        if let acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) {
            defer { acl_free(UnsafeMutableRawPointer(acl)) }
            if let text = acl_to_text(acl, nil) {
                defer { acl_free(UnsafeMutableRawPointer(text)) }
                // "user:<uuid>:nobody:-2:deny:read", "group:<uuid>:everyone:12:allow,inherited:read": the first entry
                // for it (or every account) that names reading decides.
                for line in String(cString: text).split(separator: "\n") where line.contains(":nobody:") || line.contains(":everyone:") {
                    guard let permissions = line.split(separator: ":").last,
                          permissions.split(separator: ",").contains("read") else { continue }
                    return line.contains(":allow")
                }
            }
        }
        return info.st_mode & (groups.contains(UInt32(info.st_gid)) ? 0o040 : 0o004) != 0
    }
    #elseif canImport(Glibc)
    static let uid: UInt32 = 4242
    static let label = "the account of user id 4242"

    /// A POSIX ACL entry (`acl_ea_entry`): its tag, permissions (r 4, w 2, x 1) and the user or group id it names.
    struct Entry {
        let tag: UInt16, permissions: UInt16, id: UInt32
        static let userObject: UInt16 = 0x01, user: UInt16 = 0x02, groupObject: UInt16 = 0x04, mask: UInt16 = 0x10, other: UInt16 = 0x20
        static let none: UInt32 = 0xFFFF_FFFF

        init(_ tag: UInt16, _ permissions: UInt16, _ id: UInt32 = none) {
            (self.tag, self.permissions, self.id) = (tag, permissions, id)
        }
    }

    // The C library's extended attribute calls, found at run time: Swift's Glibc module doesn't declare them.
    typealias SetAttribute = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeRawPointer?, Int, Int32) -> Int32
    typealias GetAttribute = @convention(c) (Int32, UnsafePointer<CChar>?, UnsafeMutableRawPointer?, Int) -> Int
    static let setAttribute: SetAttribute? = dlsym(nil, "setxattr").map { unsafeBitCast($0, to: SetAttribute.self) }
    static let getAttribute: GetAttribute? = dlsym(nil, "fgetxattr").map { unsafeBitCast($0, to: GetAttribute.self) }

    /// `entries` as the kernel takes an ACL (`system.posix_acl_access`, `_default`): version 2, then each entry.
    static func encoded(_ entries: [Entry]) -> [UInt8] {
        func bytes<T: FixedWidthInteger>(_ value: T) -> [UInt8] { withUnsafeBytes(of: value.littleEndian) { Array($0) } }
        return bytes(UInt32(2)) + entries.flatMap { bytes($0.tag) + bytes($0.permissions) + bytes($0.id) }
    }

    static func decoded(_ bytes: [UInt8]) -> [Entry] {
        func u16(_ at: Int) -> UInt16 { UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8 }
        func u32(_ at: Int) -> UInt32 { UInt32(u16(at)) | UInt32(u16(at + 2)) << 16 }
        return stride(from: 4, to: bytes.count - 7, by: 8).map { Entry(u16($0), u16($0 + 2), u32($0 + 4)) }
    }

    static func set(_ entries: [Entry], on url: URL, default isDefault: Bool) throws {
        let name = isDefault ? "system.posix_acl_default" : "system.posix_acl_access"
        let bytes = encoded(entries)
        guard let setAttribute, bytes.withUnsafeBytes({ setAttribute(url.path, name, $0.baseAddress, $0.count, 0) }) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    /// Whether POSIX ACLs can be set in the temporary folder (its file system keeps them).
    static let supported: Bool = {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("aio-q079-acl-\(UUID().uuidString)")
        guard mkdir(folder.path, 0o700) == 0 else { return false }
        defer { rmdir(folder.path) }
        return (try? grantInherited(folder)) != nil
    }()

    /// `file`'s own access list denies the account everything (a named entry of no permissions), its mode as it was.
    static func deny(_ file: URL) throws {
        var info = stat()
        guard stat(file.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let mode = UInt16(info.st_mode & 0o777)
        try set([Entry(Entry.userObject, mode >> 6 & 7), Entry(Entry.user, 0, uid), Entry(Entry.groupObject, mode >> 3 & 7),
                 Entry(Entry.mask, mode >> 3 & 7), Entry(Entry.other, mode & 7)], on: file, default: false)
    }

    /// `folder`'s default ACL lets the account read each file made in it.
    static func grantInherited(_ folder: URL) throws {
        try set([Entry(Entry.userObject, 7), Entry(Entry.user, 4, uid), Entry(Entry.groupObject, 5), Entry(Entry.mask, 5),
                 Entry(Entry.other, 5)], on: folder, default: true)
    }

    /// Whether the account may read what is open as `fd`: its named entry, within the mask; else others' bits (it is in
    /// no group).
    static func reads(_ fd: Int32) -> Bool? {
        var info = stat()
        guard fstat(fd, &info) == 0, let getAttribute else { return nil }
        if info.st_uid == uid { return info.st_mode & 0o400 != 0 }
        var buffer = [UInt8](repeating: 0, count: 4096)
        let count = buffer.withUnsafeMutableBytes { getAttribute(fd, "system.posix_acl_access", $0.baseAddress, $0.count) }
        if count > 0 {
            let entries = decoded(Array(buffer[0..<count]))
            let mask = entries.first { $0.tag == Entry.mask }?.permissions ?? 7
            if let named = entries.first(where: { $0.tag == Entry.user && $0.id == uid }) { return named.permissions & mask & 4 != 0 }
        }
        return info.st_mode & 0o004 != 0
    }
    #else
    static let label = "another account"
    static let supported = false
    static func deny(_ file: URL) throws {}
    static func grantInherited(_ folder: URL) throws {}
    static func reads(_ fd: Int32) -> Bool? { nil }
    #endif

    /// Whether the account may read the file at `url` (opened; nil: it can't be).
    static func reads(_ url: URL) -> Bool? {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        return reads(fd)
    }
}
#endif
