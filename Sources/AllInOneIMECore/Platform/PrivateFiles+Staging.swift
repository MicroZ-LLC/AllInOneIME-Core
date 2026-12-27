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
    static func makeStaged(_ made: String, in directory: Int32) -> Int32 {
        let flags = O_WRONLY | O_CREAT | O_EXCL
        #if canImport(Darwin)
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
        if fd < 0, [ENOTSUP, EOPNOTSUPP].contains(errno) { fd = open(path, flags, 0o600) }
        guard fd >= 0 else { return -1 }
        var opened = stat(), there = stat()
        guard fstat(fd, &opened) == 0, fstatat(directory, made, &there, AT_SYMLINK_NOFOLLOW) == 0,
            FileIdentity(opened) == FileIdentity(there)
        else {
            close(fd)
            unlink(path)
            errno = EAGAIN
            return -1
        }
        return fd
        #else
        return openat(directory, made, flags, 0o600)
        #endif
    }

    #if canImport(Darwin)
    static let keepEveryoneOut = "!#acl 1\ngroup:ABCDEFAB-CDEF-ABCD-EFAB-CDEF0000000C:everyone:12:deny:read,write,append\n"
    #endif
}
#endif
