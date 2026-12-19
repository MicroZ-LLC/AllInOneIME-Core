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

#if !os(Windows)
extension SystemFileOps {
    /// The new file of a write (`replace`) made, open to write: `made` a name in `directory` (opened: `openFolder`), or a
    /// path (`AT_FDCWD`). No account but the user's may open it from the moment its name is in the folder until `replace`
    /// gives it its access list and mode (before its first byte): one that opened it then would keep what it opened, as a
    /// system checks who may read a file only when it is opened, and read the bytes written after. So it is made 0600, and
    /// on the Mac with an entry that keeps every account from reading or writing it (`keepEveryoneOut`): entries given as a
    /// file is made come before those its folder passes on (`file_inherit`), which mode bits don't override (`openx_np`).
    /// Linux's entries a folder passes on (a default ACL) are kept to the mode by their mask: 0600 stops them. The file
    /// descriptor, or -1 and `errno`.
    static func makeStaged(_ made: String, in directory: Int32) -> Int32 {
        let flags = O_WRONLY | O_CREAT | O_EXCL
        #if canImport(Darwin)
        // `openx_np` takes a path: the folder opened's, the file made there then checked to be in that folder.
        var path = made
        if directory != AT_FDCWD {
            var folder = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(directory, F_GETPATH, &folder) != -1 else { return -1 }
            path = String(cString: folder) + "/" + made
        }
        guard let security = filesec_init() else { return -1 }
        defer { filesec_free(security) }
        guard var list = acl_from_text(keepEveryoneOut) else { return -1 }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        var mode: mode_t = 0o600
        guard filesec_set_property(security, FILESEC_MODE, &mode) == 0, filesec_set_property(security, FILESEC_ACL, &list) == 0 else {
            return -1
        }
        var fd = openx_np(path, flags, security)
        if fd < 0, [ENOTSUP, EOPNOTSUPP].contains(errno) { fd = open(path, flags, 0o600) }  // a volume that keeps no lists
        guard fd >= 0 else { return -1 }
        var opened = stat(), there = stat()
        guard fstat(fd, &opened) == 0, fstatat(directory, made, &there, AT_SYMLINK_NOFOLLOW) == 0, FileIdentity(opened) == FileIdentity(there) else {
            close(fd)
            unlink(path)  // made in another folder than the one opened (its path switched): taken away
            errno = EAGAIN
            return -1
        }
        return fd
        #else
        return openat(directory, made, flags, 0o600)
        #endif
    }

    #if canImport(Darwin)
    /// The Mac's access list of one entry: every account (the group everyone, by its UUID) denied reading and writing.
    static let keepEveryoneOut = "!#acl 1\ngroup:ABCDEFAB-CDEF-ABCD-EFAB-CDEF0000000C:everyone:12:deny:read,write,append\n"
    #endif
}
#endif
