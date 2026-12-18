import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#endif

/// The user's private files: `SystemFileOps.writePrivate`'s POSIX write (`writePrivatePOSIX`), the two writes beside it
/// (`writeFollowingLinks`, `writeCredential`), and the folder such files are made in (`createPrivateFolder`).
///
/// Whose file it is decides what a link in its place does:
/// - A file the core generates (state.json, learned.json, the questions, coding packs, suggestion lists, …:
///   `writePrivate`; one that holds a credential: `writeCredential`): a link at its path is never followed. The new file
///   is renamed over the link itself, which it replaces; the file the link points to is never opened, written or given
///   another mode, and nothing is made in its folder. A link there isn't the core's to follow: a file of its own is.
/// - A file the user manages, which they may keep elsewhere and link to (their dotfiles): config.json and the jargon list
///   (`Config.jargonURL`), `writeFollowingLinks`, the opt-in. The link stays, and the file it points to in the end
///   (a chain of links, relative ones too) is replaced, its new file made and renamed in that file's own folder (one
///   step on its volume), with that file's mode and access list as they were (a file outside the folder may be shared on
///   purpose, or kept from an account its mode lets in), never what that folder passes on to new files (below). A link
///   to nothing makes that file, 0600, with no list. A folder of that file's that can't be written fails the write; the
///   link is never replaced instead. More than 32 links (as many as the system follows) fail the write, every link as
///   it was. A save that read the file first (`readFollowingLinks`: a `LinkTarget`) writes where its bytes came from,
///   and is refused when a link was re-pointed meanwhile, a folder's on the path too (`profiles/current` switched to
///   another profile): one file's bytes never go into another. Nor over another file put in the one read's place while
///   its new file was written (an editor's save: `commit`); a read that found no file there makes it, never over one
///   made there meanwhile. A save of a change made to what was read before (`Config.change`, Settings', a sync run's)
///   reads again bound to that read (`readFollowingLinks`' `as`): another file there by then refuses it. Its folder
///   needs to be searched and written, never listed (`openFolder`).
///
/// The rules of the write itself (POSIX file modes):
/// - A new file is 0600 whatever the umask. A file that is there is replaced by a new one whose mode is the old one's
///   with the group's and others' bits and the owner's execute bit dropped (0644 and 0640 become 0600; 0400 stays
///   0400): never widened. A credential file is 0600 whatever it was; a linked file the user manages keeps its mode.
/// - The new file has its final mode before a byte is in it (`fchmod`, past the umask), and no access list: on the Mac a
///   folder's may pass entries on to what is made in it (`chmod +a … file_inherit`), which the mode bits don't override;
///   they are taken off before the first byte too (`clearAccessList`), and a file whose list can't be emptied isn't
///   written. Until then no account but the user's may open it, from the moment it is made (`makeStaged`: 0600, and on
///   the Mac a first entry that keeps every account out): what it opened then it would keep. The folder
///   `createPrivateFolder` makes is emptied of them the same way. A linked file the user manages gets the list the file
///   it replaces has instead, before the first byte too (`keepAccessList`: the Mac's, or Linux's POSIX list, whose named
///   entries a folder's default list passes on to new files there), and isn't written when that list can't be read or
///   given: no account reads it after a save, nor its new bytes while they are written, that couldn't read the file
///   before. Its data is on disk (`fsync`) before the rename, and the rename replaces the old file in one step: a crash
///   leaves the old file whole or the new one, never a part. (As Foundation's atomic write: a hard link to the old file
///   keeps the old content, the new file is the writer's, extended attributes aren't carried over, nor an access list
///   but a linked file's.)
/// - A path that may be a link is never given a mode by its path (`chmod` follows a link, and Linux has no `lchmod`): it
///   is opened without following one (`O_NOFOLLOW`), then changed through what was opened (`fchmod`).
///
/// Windows (FileOps.swift's `writeUserOnly`): every write gives its new file an access list of the user alone, and its
/// rename (`MoveFileExW`) replaces a link at the path, as here. What differs there, a system without POSIX modes: a
/// linked file the user manages gets that access list too, not the one it had (narrowed, never widened); a credential's
/// folder is as `createDirectory` makes it (the file in it is the user's alone all the same); and a credential file is
/// written again even when it holds the same bytes (there is no mode to narrow in place). Links are followed there as
/// here (`linkedFile`, the same limit of 32), which no test can check on this Mac; a save that read the file first is
/// bound to it by its path alone there (`LinkTarget` keeps no identity): a folder junction on the path switched between
/// the read and the write isn't seen.
extension SystemFileOps {
    /// `writePrivate` for a file the user manages (config.json, the jargon list): a link at `url` is followed (see above);
    /// `staging` is used only when there is none and no `source`. `source`, when given: the file a save read the bytes it
    /// changed from (`readFollowingLinks`); they are written there, and the write is refused (it throws, nothing written)
    /// when `url` no longer leads to it: another path, or (outside Windows) another folder or file by the same path, a
    /// folder link on it switched, before its new file is written or once it is (`commit`). Its new file is made and
    /// renamed in the folder it found, opened, never by its path
    /// again: a link switched once it was found changes nothing.
    static func writeFollowingLinks(_ data: Data, to url: URL, stagingIn staging: URL? = nil, readFrom source: LinkTarget? = nil) throws {
        let linked = try linkedFile(url)
        if let source, (linked ?? url).path != source.path { throw linkError(url, tooMany: false) }  // re-pointed since the read
        #if !os(Windows)
        if let source, let folder = source.folder {
            let file = linked ?? url
            let directory = try openFolder(of: file, as: folder)
            defer { close(directory) }
            if let read = source.file, try entry(file, in: directory).map(FileIdentity.init) != read {
                throw linkError(url, tooMany: false)  // another file by that name now
            }
            // A read of no file there (an empty profile): the file is made, never put over one made since (`commit`).
            return try replace(file, with: data, mode: replacementMode(for: file, keeping: linked != nil, in: directory),
                               madeIn: file.deletingLastPathComponent(), in: directory, keepingAccess: linked != nil, over: source.file,
                               making: source.file == nil)
        }
        #endif
        guard let linked else { return try SystemFileOps().writePrivate(data, to: url, stagingIn: staging) }
        #if os(Windows)
        try writeUserOnly(data, over: linked, madeIn: linked.deletingLastPathComponent())
        #else
        try replace(linked, with: data, mode: replacementMode(for: linked, keeping: true), madeIn: linked.deletingLastPathComponent(),
                    keepingAccess: true)
        #endif
    }

    /// The bytes of the file the user manages at `url` (config.json), a link there followed once, and the file they came
    /// from: a save of them goes there (`writeFollowingLinks`' `readFrom`), never into a file a link points to by then.
    /// `expected`, when given: an earlier read the save is of (`Config.change` read the config, then changed it); this
    /// one is refused (it throws, as a write re-pointed since its read: `linkError`) when it isn't in the same place:
    /// another path, or (outside Windows) another folder by the same path, a folder link on it switched. The file itself
    /// may have been replaced in its place meanwhile (another program's save): its bytes are what a patch goes over.
    static func readFollowingLinks(_ url: URL, as expected: LinkTarget? = nil) throws -> (data: Data, file: LinkTarget) {
        var file = LinkTarget(try linkedFile(url) ?? url)
        let data = try file.read()
        if let expected, !file.isPlace(of: expected) { throw linkError(url, tooMany: false) }
        return (data, file)
    }

    /// A file the user manages as a save finds it (`readFollowingLinks`; the jargon list a sync run reads): the file a
    /// link at its path leads to (`url`, links followed: `linkedFile`), and outside Windows the folder it is in and the
    /// file read, each by device and inode. A folder link on the path switched (`profiles/current` to another profile)
    /// leaves the path as it was, not them: a save of its bytes goes into that folder over that file, or is refused.
    /// A read that finds no file there (`Config.loadFollowingLinks`: an empty profile) is bound to where it found none:
    /// the path and its folder; the save makes the file there, or is refused (`found`).
    /// Public only as what a save is bound to (`AIConfig.writing`'s `readFrom`): made and read in the core alone.
    public struct LinkTarget: Sendable {
        let url: URL
        var path: String { url.path }
        #if os(Windows)
        /// Whether the file was read (`read`); false: none was there.
        private(set) var found = false
        #else
        /// The folder as found (nil: none there then), then as read from; the file read (nil: not read, or none there).
        private(set) var folder: FileIdentity?
        private(set) var file: FileIdentity?
        /// Whether the file was read (`read`); false: none was there.
        var found: Bool { file != nil }
        #endif

        init(_ url: URL) {
            self.url = url
            #if !os(Windows)
            var info = stat()
            folder = stat(url.deletingLastPathComponent().path, &info) == 0 ? FileIdentity(info) : nil
            #endif
        }

        /// The file's bytes, read in the folder as found (refused, EAGAIN, when a folder link on the path leads to another
        /// one now), both remembered. Throws as `Data(contentsOf:)` does (no file: `fileReadNoSuchFile`).
        mutating func read() throws -> Data {
            #if os(Windows)
            let data = try Data(contentsOf: url)
            found = true
            return data
            #else
            let directory = try SystemFileOps.openFolder(of: url, as: folder, reading: true)
            defer { close(directory) }
            let fd = openat(directory, url.lastPathComponent, O_RDONLY | O_NOFOLLOW)  // a link there now: re-pointed
            guard fd >= 0 else { throw SystemFileOps.readError(errno, url) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var info = stat(), held = stat()
            guard fstat(fd, &info) == 0, fstat(directory, &held) == 0 else { throw SystemFileOps.readError(errno, url) }
            (folder, file) = (FileIdentity(held), FileIdentity(info))
            return try handle.readToEnd() ?? Data()
            #endif
        }

        /// Whether this file, as read, is where `other` was read: the same path, and (outside Windows) the same folder, or
        /// any folder when `other` found neither file nor folder (a new user's: another writer may have made both since).
        func isPlace(of other: LinkTarget) -> Bool {
            #if os(Windows)
            return path == other.path
            #else
            return path == other.path && (folder == other.folder || (other.folder == nil && !other.found))
            #endif
        }
    }

    /// The file `url` points to in the end when it is a link (relative links read from their own folder); nil when `url`
    /// isn't a link (a file, or nothing there). Throws when the 32nd link followed leads to a link still: the system
    /// follows no more (ELOOP), and a write would take that link for the file and replace it.
    static func linkedFile(_ url: URL) throws -> URL? {
        var path = url.path, hops = 0
        while let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
            guard hops < 32 else { throw linkError(url, tooMany: true) }
            #if os(Windows)
            let absolute = (target as NSString).isAbsolutePath  // "C:\…", "\\server\…"
            #else
            let absolute = target.hasPrefix("/")
            #endif
            path = absolute ? target : ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(target)
            hops += 1
        }
        return hops == 0 ? nil : URL(fileURLWithPath: path)
    }

    /// A file the core generates that holds a credential (the session's provider settings, the MCP servers' files): the
    /// user's alone, in a folder of theirs alone, never written through a link. Its folder is made 0700, or narrowed to
    /// its owner's bits (a link there, the user's, is left as it is: the file is 0600 in any case); then the file is
    /// written 0600 over whatever is in its place (a link replaced, as `writePrivate` does), unless it is a file of this
    /// user's, with no other name, that holds `data` already: that one is only narrowed to 0600, so a program watching it
    /// sees no change.
    static func writeCredential(_ data: Data, to url: URL) throws {
        let folder = url.deletingLastPathComponent()
        #if os(Windows)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeUserOnly(data, over: url, madeIn: folder)
        #else
        try createPrivateFolder(at: folder)
        narrowFolder(folder)
        guard !narrowedInPlace(url, holding: data) else { return }
        try replace(url, with: data, mode: 0o600, madeIn: folder)
        #endif
    }

    /// The error of a write refused for `url`'s links: more than 32 of them (`tooMany`: ELOOP), or one re-pointed since
    /// the read (EAGAIN: the save can be made again). On Windows Foundation's error alone.
    static func linkError(_ url: URL, tooMany: Bool) -> CocoaError {
        #if os(Windows)
        return CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        #else
        return writeError(tooMany ? ELOOP : EAGAIN, url)
        #endif
    }
}

#if !os(Windows)
extension SystemFileOps {
    static func writePrivatePOSIX(_ data: Data, to url: URL, stagingIn staging: URL?) throws {
        try replace(url, with: data, mode: replacementMode(for: url, keeping: false), madeIn: staging ?? url.deletingLastPathComponent())
    }

    /// The mode of a new file that replaces what is at `url` (not followed; `in`: as for `replace`): a file's own with the
    /// group's and others' bits and the owner's execute bit dropped, or as it is when `keeping` (a linked file the user
    /// manages); 0600 when nothing is there, or a link, or anything but a file.
    static func replacementMode(for url: URL, keeping: Bool, in directory: Int32 = AT_FDCWD) throws -> mode_t {
        guard let info = try entry(url, in: directory) else { return 0o600 }
        guard info.st_mode & 0o170_000 == 0o100_000 else { return 0o600 }  // S_IFMT is S_IFREG: a file
        return info.st_mode & (keeping ? 0o777 : 0o600)
    }

    /// What is at `url` (not followed; `in`: as for `replace`), nil when nothing is.
    static func entry(_ url: URL, in directory: Int32 = AT_FDCWD) throws -> stat? {
        var info = stat()
        guard fstatat(directory, name(url, in: directory), &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            guard errno == ENOENT else { throw writeError(errno, url) }
            return nil
        }
        return info
    }

    /// `url` as the calls `in` a folder opened take it: its name there, or (`AT_FDCWD`) its path.
    static func name(_ url: URL, in directory: Int32) -> String { directory == AT_FDCWD ? url.path : url.lastPathComponent }

    /// The folder `file` is in, opened (links on its path followed), refused (EAGAIN: a link on the path switched) when
    /// it isn't `identity` (when given): a save goes into the folder it read from or nowhere. Opened to search, not to
    /// list (`searchOnly`): a folder the user can search and write but not list (0300) takes a save, as it takes a file
    /// replaced by its name.
    static func openFolder(of file: URL, as identity: FileIdentity?, reading: Bool = false) throws -> Int32 {
        let fd = open(file.deletingLastPathComponent().path, searchOnly | O_DIRECTORY)
        guard fd >= 0 else { throw reading ? readError(errno, file) : writeError(errno, file) }
        var info = stat()
        guard fstat(fd, &info) == 0, identity == nil || FileIdentity(info) == identity else {
            let code = identity == nil ? errno : EAGAIN
            close(fd)
            throw reading ? readError(code, file) : writeError(code, file)
        }
        return fd
    }

    /// How `openFolder` opens a folder: for its files to be reached by name (`openat`, `renameat`, `fstatat`) and itself
    /// looked at (`fstat`), which needs search permission, never read (listing) permission. The Mac's `O_SEARCH`; Linux's
    /// `O_PATH` (Android's too), by its value (the kernel's generic one): not every C library's module names it.
    #if canImport(Darwin)
    static let searchOnly = O_SEARCH
    #else
    static let searchOnly: Int32 = 0o10_000_000
    #endif

    /// `data` in a new file of `mode` made in `folder` (on `destination`'s volume), renamed over `destination` itself:
    /// whatever is there (a file; a link, never what it points to) is replaced in one step. `directory`: the folder of
    /// both, opened (`openFolder`), the new file made and renamed in it by name; `AT_FDCWD`, by their paths. Before its
    /// first byte the new file has no access list (`clearAccessList`), or, `keeping` (a linked file the user manages),
    /// the one the file it replaces has (`keepAccessList`): never what the folder passes on; no account but the user's
    /// may open it before (`makeStaged`). `expected`: the file a save read, the only one it may replace; `making`: a save
    /// that read no file there, which replaces none (`commit`).
    static func replace(_ destination: URL, with data: Data, mode: mode_t, madeIn folder: URL, in directory: Int32 = AT_FDCWD,
                        keepingAccess keeping: Bool = false, over expected: FileIdentity? = nil, making: Bool = false) throws {
        let temporary = folder.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        let (made, path) = (name(temporary, in: directory), name(destination, in: directory))
        let fd = makeStaged(made, in: directory)  // PrivateFiles+Staging.swift
        guard fd >= 0 else { throw Self.writeError(errno, temporary) }
        // Who may read it, before any byte: its access list, then its mode whatever the umask (Linux: a list set sets it).
        var failure = keeping ? keepAccessList(of: destination, in: directory, on: fd) : clearAccessList(fd)
        if failure == 0, fchmod(fd, mode) != 0 { failure = errno }
        data.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }  // no bytes
            var offset = 0
            while failure == 0, offset < bytes.count {
                let n = write(fd, start + offset, bytes.count - offset)
                if n <= 0 { failure = n < 0 ? errno : EIO } else { offset += n }
            }
        }
        if failure == 0, fsync(fd) != 0 { failure = errno }
        var info = stat()
        let staged = fstat(fd, &info) == 0 ? FileIdentity(info) : nil
        close(fd)
        if failure == 0 { failure = commit(made, over: path, in: directory, expecting: expected, making: making) }
        guard failure == 0 else {
            if identity(made, in: directory) == staged { unlinkat(directory, made, 0) }  // the new file: never one swapped back
            throw Self.writeError(failure, destination)
        }
    }

    /// The new file `made` put in place of `path` (names in `directory`, or paths: `AT_FDCWD`) in one step: 0, or the
    /// error (`errno`), the new file left for the caller to take away. `expected`, when given: the file a save read, the
    /// only one it may replace, never a file another program put there while the new one was written (an editor's save,
    /// its own file renamed over this one: EAGAIN, as a link re-pointed). What is there is looked at once the new file is
    /// staged; then the two are swapped in one step (`exchange`) and the one swapped out looked at again: another file,
    /// put there between the look and the swap, is swapped back. Where the volume can't swap two files, the new one is
    /// renamed over the file looked at, the moment between the two left. `making` (no `expected`: a save that read no
    /// file there): the new one is put where nothing is, in one step (`exchange`'s `swapping` false), never over a file
    /// made there meanwhile (EAGAIN); where the volume can't, renamed once nothing is seen there.
    static func commit(_ made: String, over path: String, in directory: Int32, expecting expected: FileIdentity?, making: Bool = false) -> Int32 {
        let unsupported = [EINVAL, ENOTSUP, EOPNOTSUPP, ENOSYS]  // no such step on this volume (or system)
        guard let expected else {
            guard making else { return renameat(directory, made, directory, path) == 0 ? 0 : errno }
            let placed = exchange(made, path, in: directory, swapping: false)
            guard unsupported.contains(placed) else { return placed == EEXIST ? EAGAIN : placed }
            return identity(path, in: directory) == nil ? commit(made, over: path, in: directory, expecting: nil) : EAGAIN
        }
        guard identity(path, in: directory) == expected else { return EAGAIN }  // replaced while the new file was written
        let swapped = exchange(made, path, in: directory)
        if unsupported.contains(swapped) {
            return renameat(directory, made, directory, path) == 0 ? 0 : errno
        }
        guard swapped == 0 else { return swapped }
        guard identity(made, in: directory) == expected else {
            _ = exchange(made, path, in: directory)  // another file than the one read: back in its place
            return EAGAIN
        }
        unlinkat(directory, made, 0)  // the file read, swapped out
        return 0
    }

    /// What is at `name` in `directory` (not followed: as `entry`), by identity; nil when nothing is (or it can't be looked at).
    static func identity(_ name: String, in directory: Int32) -> FileIdentity? {
        var info = stat()
        return fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 ? FileIdentity(info) : nil
    }

    /// The two names in `directory` (or paths: `AT_FDCWD`) swapped in one step, each then naming what the other did: the
    /// Mac's `renameatx_np` (`RENAME_SWAP`), Linux's `renameat2` (`RENAME_EXCHANGE`). Not `swapping`: `one` renamed to
    /// `other` only where nothing is (EEXIST else; `RENAME_EXCL`, `RENAME_NOREPLACE`). 0, or the error (`errno`): ENOTSUP
    /// (the Mac) or EINVAL (Linux) where the volume can't, ENOSYS where the C library has no such call.
    static func exchange(_ one: String, _ other: String, in directory: Int32, swapping: Bool = true) -> Int32 {
        #if canImport(Darwin)
        return renameatx_np(directory, one, directory, other, UInt32(swapping ? RENAME_SWAP : RENAME_EXCL)) == 0 ? 0 : errno
        #else
        guard let renameat2 = CFunctions.renameat2 else { return ENOSYS }
        return renameat2(directory, one, directory, other, swapping ? 2 : 1) == 0 ? 0 : errno  // RENAME_EXCHANGE, _NOREPLACE
        #endif
    }

    /// The access list of the file at `destination` (not followed; `in`: as for `replace`), a linked file the user manages,
    /// given to the new file open as `fd` in place of whatever its folder passed on: who may read the file is who could
    /// (an entry of its own that keeps an account out stays; one its folder passes on to new files isn't added). Read by
    /// the file's path, which needs no permission to read the file (a write-only file has a list too), then checked to be
    /// the file in the folder (another by then: EAGAIN). Nothing there (a link to nothing), or not a file: a new file's,
    /// none (`clearAccessList`). The Mac's extended list (`acl_set_fd_np`); Linux's POSIX one (its extended attribute,
    /// copied, or taken off the new file). 0, or the error (`errno`): a list that can't be read or given refuses the save.
    static func keepAccessList(of destination: URL, in directory: Int32, on fd: Int32) -> Int32 {
        var there = stat()
        guard fstatat(directory, name(destination, in: directory), &there, AT_SYMLINK_NOFOLLOW) == 0 else {
            return errno == ENOENT ? clearAccessList(fd) : errno
        }
        guard there.st_mode & 0o170_000 == 0o100_000 else { return clearAccessList(fd) }  // not a file
        let path = destination.path, none = [ENOENT, ENOTSUP, EOPNOTSUPP]  // ENOENT: the Mac's "no list"
        #if canImport(Darwin)
        let list = acl_get_link_np(path, ACL_TYPE_EXTENDED)
        defer { if let list { acl_free(UnsafeMutableRawPointer(list)) } }
        if list == nil, !none.contains(errno) { return errno }
        #else
        let key = "system.posix_acl_access"
        guard let get = CFunctions.lgetxattr, let set = CFunctions.fsetxattr, let remove = CFunctions.fremovexattr else { return ENOSYS }
        var list: [UInt8]?
        let size = get(path, key, nil, 0)
        if size > 0 {
            var bytes = [UInt8](repeating: 0, count: size)
            let read = bytes.withUnsafeMutableBytes { get(path, key, $0.baseAddress, size) }
            guard read > 0 else { return read == 0 || errno == ERANGE ? EAGAIN : errno }  // changed meanwhile: as a file replaced
            list = Array(bytes.prefix(read))
        } else if size < 0, !(none + [ENODATA]).contains(errno) {
            return errno
        }
        #endif
        var now = stat()
        guard lstat(path, &now) == 0, FileIdentity(now) == FileIdentity(there) else { return EAGAIN }  // the file in the folder
        #if canImport(Darwin)
        guard let list else { return clearAccessList(fd) }
        return acl_set_fd_np(fd, list, ACL_TYPE_EXTENDED) == 0 ? 0 : errno
        #else
        if let list { return list.withUnsafeBytes { set(fd, key, $0.baseAddress, $0.count, 0) } == 0 ? 0 : errno }
        return remove(fd, key) == 0 || (none + [ENODATA]).contains(errno) ? 0 : errno  // what the folder passed on
        #endif
    }

    /// The access list of what is open as `fd` emptied: 0, or the error (`errno`); 0 when it has none (or its volume
    /// keeps none). The Mac's: entries a folder passes on to what is made in it (`file_inherit`), which mode bits don't
    /// override. Elsewhere nothing to do: Linux's POSIX lists are kept to the mode by their mask (0600: nothing to others).
    static func clearAccessList(_ fd: Int32) -> Int32 {
        #if canImport(Darwin)
        guard let list = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) else { return 0 }  // none (ENOENT), or none kept
        acl_free(UnsafeMutableRawPointer(list))
        guard let empty = acl_init(0) else { return errno }
        defer { acl_free(UnsafeMutableRawPointer(empty)) }
        return acl_set_fd_np(fd, empty, ACL_TYPE_EXTENDED) == 0 ? 0 : errno
        #else
        return 0
        #endif
    }

    /// The folder at `url` narrowed to its owner's bits (0755 becomes 0700) through the folder opened, never a link
    /// followed: a link there (the user's) is left as it is, and so is what it points to. Best effort: a folder that
    /// can't be opened or changed (another account's) stays, and the file written in it is 0600 all the same.
    static func narrowFolder(_ url: URL) {
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { return }
        defer { close(fd) }
        var info = stat()
        if fstat(fd, &info) == 0, info.st_mode & 0o077 != 0 { _ = fchmod(fd, info.st_mode & 0o700) }
    }

    /// Whether the file at `url` (not followed: a link there isn't the core's) is this user's, with no other name (a hard
    /// link's mode is that file's too), and holds `data` already: then it is narrowed to 0600, its access list emptied
    /// (`clearAccessList`), through the file opened. False for anything else (nothing there, a link, other bytes, a file
    /// that can't be read or changed: maybe an access list taken off, nothing more).
    static func narrowedInPlace(_ url: URL, holding data: Data) -> Bool {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)  // non-blocking: a pipe put there doesn't hold the open
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & 0o170_000 == 0o100_000, info.st_nlink == 1, info.st_uid == geteuid(),
              Int(info.st_size) == data.count else { return false }
        let held = (try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: data.count + 1)) ?? Data()
        guard held == data, clearAccessList(fd) == 0 else { return false }
        return info.st_mode & 0o777 == 0o600 || fchmod(fd, 0o600) == 0
    }

    /// `code` (an `errno`) of a read as Foundation's file errors say it (`Data(contentsOf:)`'s), the POSIX error underneath.
    static func readError(_ code: Int32, _ url: URL) -> CocoaError {
        let kind: CocoaError.Code
        switch code {
        case EACCES, EPERM: kind = .fileReadNoPermission
        case ENOENT, ENOTDIR: kind = .fileReadNoSuchFile
        default: kind = .fileReadUnknown
        }
        return CocoaError(kind, userInfo: [NSFilePathErrorKey: url.path,
                                           NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)])
    }

    /// `code` (an `errno`) as Foundation's file errors say it, the POSIX error underneath.
    static func writeError(_ code: Int32, _ url: URL) -> CocoaError {
        let kind: CocoaError.Code
        switch code {
        case EACCES, EPERM: kind = .fileWriteNoPermission
        case EROFS: kind = .fileWriteVolumeReadOnly
        case ENOSPC, EDQUOT: kind = .fileWriteOutOfSpace
        case ENOENT, ENOTDIR: kind = .fileNoSuchFile
        default: kind = .fileWriteUnknown
        }
        return CocoaError(kind, userInfo: [NSFilePathErrorKey: url.path,
                                           NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)])
    }
}

/// Which file or folder it is (`stat`'s device and inode), whatever path leads to it.
struct FileIdentity: Equatable, Sendable {
    let device: UInt64, inode: UInt64

    init(_ info: stat) {
        (device, inode) = (UInt64(truncatingIfNeeded: info.st_dev), UInt64(truncatingIfNeeded: info.st_ino))
    }
}

#if !canImport(Darwin)
/// Calls of the C library (Linux's, Android's) found at run time, nil where it has none: not every C library's headers
/// declare them to Swift (glibc's as Swift reads them lack these).
enum CFunctions {
    typealias RenameAt2 = @convention(c) (Int32, UnsafePointer<CChar>?, Int32, UnsafePointer<CChar>?, UInt32) -> Int32
    typealias GetAttribute = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?, Int) -> Int
    typealias SetAttribute = @convention(c) (Int32, UnsafePointer<CChar>?, UnsafeRawPointer?, Int, Int32) -> Int32
    typealias RemoveAttribute = @convention(c) (Int32, UnsafePointer<CChar>?) -> Int32

    /// Linux 3.15; glibc 2.28, musl, Android's bionic from API 30.
    static let renameat2 = find("renameat2", as: RenameAt2.self)
    /// A file's extended attributes (Linux's POSIX access list is one): by path, not following a link; of a file open.
    static let lgetxattr = find("lgetxattr", as: GetAttribute.self)
    static let fsetxattr = find("fsetxattr", as: SetAttribute.self)
    static let fremovexattr = find("fremovexattr", as: RemoveAttribute.self)

    private static func find<Function>(_ name: String, as type: Function.Type) -> Function? {
        guard let program = dlopen(nil, RTLD_NOW) else { return nil }
        defer { dlclose(program) }
        return dlsym(program, name).map { unsafeBitCast($0, to: type) }
    }
}
#endif
#endif

extension SystemFileOps {
    /// The folder at `url` made when nothing is there (followed if a link): its missing parents as `FileManager` makes
    /// folders, the folder itself the user's only (0700 whatever the umask, no access list: `clearAccessList`, or it is
    /// taken back and the write fails; on Windows as its parent's, as before). A folder that is there keeps its mode.
    public static func createPrivateFolder(at url: URL) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: url.path) else { return }
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(Windows)
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        #else
        guard mkdir(url.path, 0o700) == 0 else {
            if errno == EEXIST { return }  // made meanwhile by another writer: theirs as it is
            throw writeError(errno, url)
        }
        _ = chmod(url.path, 0o700)  // past a umask that took the owner's bits
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        let failure = fd < 0 ? errno : clearAccessList(fd)  // what its folder passes on to new folders
        if fd >= 0 { close(fd) }
        guard failure == 0 else {
            rmdir(url.path)
            throw writeError(failure, url)
        }
        #endif
    }
}
