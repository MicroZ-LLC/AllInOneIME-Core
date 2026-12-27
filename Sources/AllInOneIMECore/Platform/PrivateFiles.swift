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

extension SystemFileOps {
    static func writeFollowingLinks(_ data: Data, to url: URL, stagingIn staging: URL? = nil, readFrom source: LinkTarget? = nil) throws {
        let linked = try linkedFile(url)
        if let source, (linked ?? url).path != source.path { throw linkError(url, tooMany: false) }
        #if !os(Windows)
        if let source, let folder = source.folder {
            let file = linked ?? url
            let directory = try openFolder(of: file, as: folder)
            defer { close(directory) }
            if let read = source.file, try entry(file, in: directory).map(FileIdentity.init) != read {
                throw linkError(url, tooMany: false)
            }
            return try replace(
                file, with: data, mode: replacementMode(for: file, keeping: linked != nil, in: directory),
                madeIn: file.deletingLastPathComponent(), in: directory, keepingAccess: linked != nil, over: source.file,
                making: source.file == nil)
        }
        #endif
        guard let linked else { return try SystemFileOps().writePrivate(data, to: url, stagingIn: staging) }
        #if os(Windows)
        try writeUserOnly(data, over: linked, madeIn: linked.deletingLastPathComponent())
        #else
        try replace(
            linked, with: data, mode: replacementMode(for: linked, keeping: true), madeIn: linked.deletingLastPathComponent(),
            keepingAccess: true)
        #endif
    }

    static func readFollowingLinks(_ url: URL, as expected: LinkTarget? = nil) throws -> (data: Data, file: LinkTarget) {
        var file = LinkTarget(try linkedFile(url) ?? url)
        let data = try file.read()
        if let expected, !file.isPlace(of: expected) { throw linkError(url, tooMany: false) }
        return (data, file)
    }

    public struct LinkTarget: Sendable {
        let url: URL
        var path: String { url.path }
        #if os(Windows)
        private(set) var found = false
        #else
        private(set) var folder: FileIdentity?
        private(set) var file: FileIdentity?
        var found: Bool { file != nil }
        #endif

        init(_ url: URL) {
            self.url = url
            #if !os(Windows)
            var info = stat()
            folder = stat(url.deletingLastPathComponent().path, &info) == 0 ? FileIdentity(info) : nil
            #endif
        }

        mutating func read() throws -> Data {
            #if os(Windows)
            let data = try Data(contentsOf: url)
            found = true
            return data
            #else
            let directory = try SystemFileOps.openFolder(of: url, as: folder, reading: true)
            defer { close(directory) }
            let fd = openat(directory, url.lastPathComponent, O_RDONLY | O_NOFOLLOW)
            guard fd >= 0 else { throw SystemFileOps.readError(errno, url) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var info = stat(), held = stat()
            guard fstat(fd, &info) == 0, fstat(directory, &held) == 0 else { throw SystemFileOps.readError(errno, url) }
            (folder, file) = (FileIdentity(held), FileIdentity(info))
            return try handle.readToEnd() ?? Data()
            #endif
        }

        func isPlace(of other: LinkTarget) -> Bool {
            #if os(Windows)
            return path == other.path
            #else
            return path == other.path && (folder == other.folder || (other.folder == nil && !other.found))
            #endif
        }
    }

    static func linkedFile(_ url: URL) throws -> URL? {
        var path = url.path, hops = 0
        while let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
            guard hops < 32 else { throw linkError(url, tooMany: true) }
            #if os(Windows)
            let absolute = (target as NSString).isAbsolutePath
            #else
            let absolute = target.hasPrefix("/")
            #endif
            path = absolute ? target : ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(target)
            hops += 1
        }
        return hops == 0 ? nil : URL(fileURLWithPath: path)
    }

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

    static func replacementMode(for url: URL, keeping: Bool, in directory: Int32 = AT_FDCWD) throws -> mode_t {
        guard let info = try entry(url, in: directory) else { return 0o600 }
        guard info.st_mode & 0o170_000 == 0o100_000 else { return 0o600 }
        return info.st_mode & (keeping ? 0o777 : 0o600)
    }

    static func entry(_ url: URL, in directory: Int32 = AT_FDCWD) throws -> stat? {
        var info = stat()
        guard fstatat(directory, name(url, in: directory), &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            guard errno == ENOENT else { throw writeError(errno, url) }
            return nil
        }
        return info
    }

    static func name(_ url: URL, in directory: Int32) -> String { directory == AT_FDCWD ? url.path : url.lastPathComponent }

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

    #if canImport(Darwin)
    static let searchOnly = O_SEARCH
    #else
    static let searchOnly: Int32 = 0o10_000_000
    #endif

    static func replace(
        _ destination: URL, with data: Data, mode: mode_t, madeIn folder: URL, in directory: Int32 = AT_FDCWD,
        keepingAccess keeping: Bool = false, over expected: FileIdentity? = nil, making: Bool = false
    ) throws {
        let temporary = folder.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        let (made, path) = (name(temporary, in: directory), name(destination, in: directory))
        let fd = makeStaged(made, in: directory)
        guard fd >= 0 else { throw Self.writeError(errno, temporary) }
        var failure = keeping ? keepAccessList(of: destination, in: directory, on: fd) : clearAccessList(fd)
        if failure == 0, fchmod(fd, mode) != 0 { failure = errno }
        data.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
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
            if identity(made, in: directory) == staged { unlinkat(directory, made, 0) }
            throw Self.writeError(failure, destination)
        }
    }

    static func commit(_ made: String, over path: String, in directory: Int32, expecting expected: FileIdentity?, making: Bool = false)
        -> Int32
    {
        let unsupported = [EINVAL, ENOTSUP, EOPNOTSUPP, ENOSYS]
        guard let expected else {
            guard making else { return renameat(directory, made, directory, path) == 0 ? 0 : errno }
            let placed = exchange(made, path, in: directory, swapping: false)
            guard unsupported.contains(placed) else { return placed == EEXIST ? EAGAIN : placed }
            return identity(path, in: directory) == nil ? commit(made, over: path, in: directory, expecting: nil) : EAGAIN
        }
        guard identity(path, in: directory) == expected else { return EAGAIN }
        let swapped = exchange(made, path, in: directory)
        if unsupported.contains(swapped) {
            return renameat(directory, made, directory, path) == 0 ? 0 : errno
        }
        guard swapped == 0 else { return swapped }
        guard identity(made, in: directory) == expected else {
            _ = exchange(made, path, in: directory)
            return EAGAIN
        }
        unlinkat(directory, made, 0)
        return 0
    }

    static func identity(_ name: String, in directory: Int32) -> FileIdentity? {
        var info = stat()
        return fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 ? FileIdentity(info) : nil
    }

    static func exchange(_ one: String, _ other: String, in directory: Int32, swapping: Bool = true) -> Int32 {
        #if canImport(Darwin)
        return renameatx_np(directory, one, directory, other, UInt32(swapping ? RENAME_SWAP : RENAME_EXCL)) == 0 ? 0 : errno
        #else
        guard let renameat2 = CFunctions.renameat2 else { return ENOSYS }
        return renameat2(directory, one, directory, other, swapping ? 2 : 1) == 0 ? 0 : errno
        #endif
    }

    static func keepAccessList(of destination: URL, in directory: Int32, on fd: Int32) -> Int32 {
        var there = stat()
        guard fstatat(directory, name(destination, in: directory), &there, AT_SYMLINK_NOFOLLOW) == 0 else {
            return errno == ENOENT ? clearAccessList(fd) : errno
        }
        guard there.st_mode & 0o170_000 == 0o100_000 else { return clearAccessList(fd) }
        let path = destination.path, none = [ENOENT, ENOTSUP, EOPNOTSUPP]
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
            guard read > 0 else { return read == 0 || errno == ERANGE ? EAGAIN : errno }
            list = Array(bytes.prefix(read))
        } else if size < 0, !(none + [ENODATA]).contains(errno) {
            return errno
        }
        #endif
        var now = stat()
        guard lstat(path, &now) == 0, FileIdentity(now) == FileIdentity(there) else { return EAGAIN }
        #if canImport(Darwin)
        guard let list else { return clearAccessList(fd) }
        return acl_set_fd_np(fd, list, ACL_TYPE_EXTENDED) == 0 ? 0 : errno
        #else
        if let list { return list.withUnsafeBytes { set(fd, key, $0.baseAddress, $0.count, 0) } == 0 ? 0 : errno }
        return remove(fd, key) == 0 || (none + [ENODATA]).contains(errno) ? 0 : errno
        #endif
    }

    static func clearAccessList(_ fd: Int32) -> Int32 {
        #if canImport(Darwin)
        guard let list = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) else { return 0 }
        acl_free(UnsafeMutableRawPointer(list))
        guard let empty = acl_init(0) else { return errno }
        defer { acl_free(UnsafeMutableRawPointer(empty)) }
        return acl_set_fd_np(fd, empty, ACL_TYPE_EXTENDED) == 0 ? 0 : errno
        #else
        return 0
        #endif
    }

    static func narrowFolder(_ url: URL) {
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { return }
        defer { close(fd) }
        var info = stat()
        if fstat(fd, &info) == 0, info.st_mode & 0o077 != 0 { _ = fchmod(fd, info.st_mode & 0o700) }
    }

    static func narrowedInPlace(_ url: URL, holding data: Data) -> Bool {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & 0o170_000 == 0o100_000, info.st_nlink == 1, info.st_uid == geteuid(),
            Int(info.st_size) == data.count
        else { return false }
        let held = (try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: data.count + 1)) ?? Data()
        guard held == data, clearAccessList(fd) == 0 else { return false }
        return info.st_mode & 0o777 == 0o600 || fchmod(fd, 0o600) == 0
    }

    static func readError(_ code: Int32, _ url: URL) -> CocoaError {
        let kind: CocoaError.Code
        switch code {
        case EACCES, EPERM: kind = .fileReadNoPermission
        case ENOENT, ENOTDIR: kind = .fileReadNoSuchFile
        default: kind = .fileReadUnknown
        }
        return CocoaError(
            kind,
            userInfo: [
                NSFilePathErrorKey: url.path,
                NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO),
            ])
    }

    static func writeError(_ code: Int32, _ url: URL) -> CocoaError {
        let kind: CocoaError.Code
        switch code {
        case EACCES, EPERM: kind = .fileWriteNoPermission
        case EROFS: kind = .fileWriteVolumeReadOnly
        case ENOSPC, EDQUOT: kind = .fileWriteOutOfSpace
        case ENOENT, ENOTDIR: kind = .fileNoSuchFile
        default: kind = .fileWriteUnknown
        }
        return CocoaError(
            kind,
            userInfo: [
                NSFilePathErrorKey: url.path,
                NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO),
            ])
    }
}

struct FileIdentity: Equatable, Sendable {
    let device: UInt64, inode: UInt64

    init(_ info: stat) {
        (device, inode) = (UInt64(truncatingIfNeeded: info.st_dev), UInt64(truncatingIfNeeded: info.st_ino))
    }
}

#if !canImport(Darwin)
enum CFunctions {
    typealias RenameAt2 = @convention(c) (Int32, UnsafePointer<CChar>?, Int32, UnsafePointer<CChar>?, UInt32) -> Int32
    typealias GetAttribute = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?, Int) -> Int
    typealias SetAttribute = @convention(c) (Int32, UnsafePointer<CChar>?, UnsafeRawPointer?, Int, Int32) -> Int32
    typealias RemoveAttribute = @convention(c) (Int32, UnsafePointer<CChar>?) -> Int32

    static let renameat2 = find("renameat2", as: RenameAt2.self)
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
    public static func createPrivateFolder(at url: URL) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: url.path) else { return }
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(Windows)
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        #else
        guard mkdir(url.path, 0o700) == 0 else {
            if errno == EEXIST { return }
            throw writeError(errno, url)
        }
        _ = chmod(url.path, 0o700)
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        let failure = fd < 0 ? errno : clearAccessList(fd)
        if fd >= 0 { close(fd) }
        guard failure == 0 else {
            rmdir(url.path)
            throw writeError(failure, url)
        }
        #endif
    }
}
