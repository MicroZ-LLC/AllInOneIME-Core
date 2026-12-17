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
///   step on its volume), with that file's mode as it was (a file outside the folder may be shared on purpose). A link
///   to nothing makes that file, 0600. A folder of that file's that can't be written fails the write; the link is never
///   replaced instead. More than 32 links (as many as the system follows) fail the write, every link as it was. A save
///   that read the file first (`readFollowingLinks`) writes where its bytes came from, and is refused when a link was
///   re-pointed meanwhile: one file's bytes never go into another.
///
/// The rules of the write itself (POSIX file modes):
/// - A new file is 0600 whatever the umask. A file that is there is replaced by a new one whose mode is the old one's
///   with the group's and others' bits and the owner's execute bit dropped (0644 and 0640 become 0600; 0400 stays
///   0400): never widened. A credential file is 0600 whatever it was; a linked file the user manages keeps its mode.
/// - The new file has its final mode before a byte is in it (`open` with the mode, then `fchmod` past the umask), its
///   data is on disk (`fsync`) before the rename, and the rename replaces the old file in one step: a crash leaves the
///   old file whole or the new one, never a part. (As Foundation's atomic write: a hard link to the old file keeps the
///   old content, the new file is the writer's, extended attributes and an access list aren't carried over.)
/// - A path that may be a link is never given a mode by its path (`chmod` follows a link, and Linux has no `lchmod`): it
///   is opened without following one (`O_NOFOLLOW`), then changed through what was opened (`fchmod`).
///
/// Windows (FileOps.swift's `writeUserOnly`): every write gives its new file an access list of the user alone, and its
/// rename (`MoveFileExW`) replaces a link at the path, as here. What differs there, a system without POSIX modes: a
/// linked file the user manages gets that access list too, not the one it had (narrowed, never widened); a credential's
/// folder is as `createDirectory` makes it (the file in it is the user's alone all the same); and a credential file is
/// written again even when it holds the same bytes (there is no mode to narrow in place). Links are followed there as
/// here (`linkedFile`, the same limit of 32), which no test can check on this Mac.
extension SystemFileOps {
    /// `writePrivate` for a file the user manages (config.json, the jargon list): a link at `url` is followed (see above);
    /// `staging` is used only when there is none. `source`, when given: the file a save read the bytes it changed from
    /// (`readFollowingLinks`); they are written there, and the write is refused (it throws, nothing written) when `url`
    /// no longer leads to it.
    static func writeFollowingLinks(_ data: Data, to url: URL, stagingIn staging: URL? = nil, readFrom source: URL? = nil) throws {
        let linked = try linkedFile(url)
        if let source, (linked ?? url).path != source.path { throw linkError(url, tooMany: false) }  // re-pointed since the read
        guard let linked else { return try SystemFileOps().writePrivate(data, to: url, stagingIn: staging) }
        #if os(Windows)
        try writeUserOnly(data, over: linked, madeIn: linked.deletingLastPathComponent())
        #else
        try replace(linked, with: data, mode: replacementMode(for: linked, keeping: true), madeIn: linked.deletingLastPathComponent())
        #endif
    }

    /// The bytes of the file the user manages at `url` (config.json), a link there followed once, and the file they came
    /// from: a save of them goes there (`writeFollowingLinks`' `readFrom`), never into a file a link points to by then.
    static func readFollowingLinks(_ url: URL) throws -> (data: Data, file: URL) {
        let file = try linkedFile(url) ?? url
        return (try Data(contentsOf: file), file)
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

    /// The mode of a new file that replaces what is at `url` (not followed): a file's own with the group's and others'
    /// bits and the owner's execute bit dropped, or as it is when `keeping` (a linked file the user manages); 0600 when
    /// nothing is there, or a link, or anything but a file.
    static func replacementMode(for url: URL, keeping: Bool) throws -> mode_t {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            guard errno == ENOENT else { throw writeError(errno, url) }
            return 0o600
        }
        guard info.st_mode & 0o170_000 == 0o100_000 else { return 0o600 }  // S_IFMT is S_IFREG: a file
        return info.st_mode & (keeping ? 0o777 : 0o600)
    }

    /// `data` in a new file of `mode` made in `folder` (on `destination`'s volume), renamed over `destination` itself:
    /// whatever is there (a file; a link, never what it points to) is replaced in one step.
    static func replace(_ destination: URL, with data: Data, mode: mode_t, madeIn folder: URL) throws {
        let temporary = folder.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, mode)
        guard fd >= 0 else { throw Self.writeError(errno, temporary) }
        var failure: Int32 = fchmod(fd, mode) == 0 ? 0 : errno  // whatever the umask, before any byte
        data.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }  // no bytes
            var offset = 0
            while failure == 0, offset < bytes.count {
                let n = write(fd, start + offset, bytes.count - offset)
                if n <= 0 { failure = n < 0 ? errno : EIO } else { offset += n }
            }
        }
        if failure == 0, fsync(fd) != 0 { failure = errno }
        close(fd)
        if failure == 0, rename(temporary.path, destination.path) != 0 { failure = errno }
        guard failure == 0 else {
            unlink(temporary.path)
            throw Self.writeError(failure, destination)
        }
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
    /// link's mode is that file's too), and holds `data` already: then it is narrowed to 0600 through the file opened.
    /// False, nothing changed, for anything else (nothing there, a link, other bytes, a file that can't be read or changed).
    static func narrowedInPlace(_ url: URL, holding data: Data) -> Bool {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)  // non-blocking: a pipe put there doesn't hold the open
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & 0o170_000 == 0o100_000, info.st_nlink == 1, info.st_uid == geteuid(),
              Int(info.st_size) == data.count else { return false }
        let held = (try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: data.count + 1)) ?? Data()
        guard held == data else { return false }
        return info.st_mode & 0o777 == 0o600 || fchmod(fd, 0o600) == 0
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
#endif

extension SystemFileOps {
    /// The folder at `url` made when nothing is there (followed if a link): its missing parents as `FileManager` makes
    /// folders, the folder itself the user's only (0700 whatever the umask; on Windows as its parent's, as before). A
    /// folder that is there keeps its mode.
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
        #endif
    }
}
