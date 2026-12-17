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

/// The user's private files outside Windows: `SystemFileOps.writePrivate`'s POSIX write, and the folder such files are
/// made in (`createPrivateFolder`).
///
/// The rules of a private write (POSIX file modes):
/// - A new file is 0600 whatever the umask. A file that is there is replaced by a new one whose mode is the old one's
///   with the group's and others' bits and the owner's execute bit dropped (0644 and 0640 become 0600; 0400 stays
///   0400): never widened.
/// - `url` a link (a chain of links, relative ones too): the link stays, and the file it points to in the end is
///   replaced, its new file made and renamed in that file's own folder (so the rename is one step on its volume), with
///   that file's mode as it was (a file outside the folder may be shared on purpose). A link to nothing (its file
///   missing) makes that file, 0600. A folder of that file's that can't be written fails the write; the link is never
///   replaced instead.
/// - The new file has its final mode before a byte is in it (`open` with the mode, then `fchmod` past the umask), its
///   data is on disk (`fsync`) before the rename, and the rename replaces the old file in one step: a crash leaves the
///   old file whole or the new one, never a part. (As Foundation's atomic write: a hard link to the old file keeps the
///   old content, the new file is the writer's, extended attributes and an access list aren't carried over.)
extension SystemFileOps {
    static func writePrivatePOSIX(_ data: Data, to url: URL, stagingIn staging: URL?) throws {
        let linked = Self.linkedFile(url)
        let destination = linked ?? url
        var info = stat()
        let mode: mode_t
        if stat(destination.path, &info) == 0 {
            mode = linked == nil ? info.st_mode & 0o600 : info.st_mode & 0o777
        } else if errno == ENOENT {
            mode = 0o600
        } else {
            throw Self.writeError(errno, destination)
        }
        let folder = linked == nil ? (staging ?? url.deletingLastPathComponent()) : destination.deletingLastPathComponent()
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

    /// The file `url` points to in the end when it is a link (relative links read from their own folder; at most 32
    /// links followed, as the system does); nil when `url` isn't a link (a file, or nothing there).
    static func linkedFile(_ url: URL) -> URL? {
        var path = url.path, hops = 0
        while hops < 32, let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
            path = target.hasPrefix("/") ? target : ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(target)
            hops += 1
        }
        return hops == 0 ? nil : URL(fileURLWithPath: path)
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
