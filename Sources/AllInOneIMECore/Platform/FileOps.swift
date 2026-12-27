import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(WinSDK)
import WinSDK
#endif

public protocol FileOps: Sendable {
    func swap(_ source: URL, into destination: URL, exists: Bool) throws
    func recoverInterruptedSwaps(in folder: URL)
    func writePrivate(_ data: Data, to url: URL, stagingIn staging: URL?) throws
    func modificationDate(atPath path: String) -> Date?
    func trash(_ url: URL) throws
    func isQuarantined(_ url: URL) -> Bool
}

extension FileOps {
    public func writePrivate(_ data: Data, to url: URL) throws { try writePrivate(data, to: url, stagingIn: nil) }
}

public struct FileInUseError: Error, Equatable, LocalizedError {
    public var path: String
    public var code: Int

    public init(path: String, code: Int) {
        self.path = path
        self.code = code
    }

    public var errorDescription: String? {
        "\((path as NSString).lastPathComponent) is in use by another program or can't be moved (error \(code))"
    }
}

public struct SystemFileOps: FileOps {
    public init() {}

    public func swap(_ source: URL, into destination: URL, exists: Bool) throws {
        #if canImport(Darwin)
        let result = source.withUnsafeFileSystemRepresentation { from in
            destination.withUnsafeFileSystemRepresentation { to in
                renamex_np(from, to, UInt32(exists ? RENAME_SWAP : RENAME_EXCL))
            }
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        #elseif canImport(Glibc) || canImport(Musl) || canImport(Android)
        guard let renameat2 = CFunctions.renameat2 else { throw POSIXError(.ENOSYS) }
        let (atCurrentDirectory, noReplace, exchange): (Int32, UInt32, UInt32) = (-100, 1, 2)
        let result = source.withUnsafeFileSystemRepresentation { from in
            destination.withUnsafeFileSystemRepresentation { to in
                renameat2(atCurrentDirectory, from, atCurrentDirectory, to, exists ? exchange : noReplace)
            }
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        #elseif os(Windows)
        guard exists else { return try Self.move(source, to: destination) }
        let aside = Self.swapAside(for: destination)
        let linked =
            Self.isPlainFile(source) && Self.isPlainFile(destination)
            && Self.path(aside, { new in Self.path(destination) { CreateHardLinkW(new, $0, nil) } })
        if !linked {
            var wait = 0.1
            while true {
                do {
                    try Self.move(destination, to: aside)
                    break
                } catch let error as CocoaError {
                    guard let code = (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.code,
                        [ERROR_ACCESS_DENIED, ERROR_SHARING_VIOLATION, ERROR_LOCK_VIOLATION].map({ Int($0) }).contains(code)
                    else { throw error }
                    guard wait < 1 else { throw FileInUseError(path: destination.path, code: code) }
                    Thread.sleep(forTimeInterval: wait)
                    wait *= 2
                }
            }
        }
        do {
            try Self.move(source, to: destination, replacing: linked)
        } catch {
            if linked { _ = Self.path(aside) { DeleteFileW($0) } } else { try? Self.move(aside, to: destination) }
            throw error
        }
        try? Self.move(aside, to: source)
        #else
        let files = FileManager.default
        guard exists else { return try files.moveItem(at: source, to: destination) }
        let aside = Self.swapAside(for: destination)
        try files.moveItem(at: destination, to: aside)
        do {
            try files.moveItem(at: source, to: destination)
        } catch {
            try? files.moveItem(at: aside, to: destination)
            throw error
        }
        try? files.moveItem(at: aside, to: source)
        #endif
    }

    public func recoverInterruptedSwaps(in folder: URL) {
        #if !(canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android))
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let item = folder.appendingPathComponent(name)
            if Self.trashedName(name) != nil {
                try? files.removeItem(at: item)
                continue
            }
            guard let original = Self.swappedName(name) else { continue }
            let destination = folder.appendingPathComponent(original)
            if (try? files.attributesOfItem(atPath: destination.path)) != nil {
                let trash = Self.trashName(for: destination)
                if (try? Self.renameExclusively(item, to: trash)) != nil { try? files.removeItem(at: trash) }
            } else {
                try? Self.renameExclusively(item, to: destination)
            }
        }
        #endif
    }

    public static func swapAside(for destination: URL) -> URL {
        destination.deletingLastPathComponent().appendingPathComponent(".\(destination.lastPathComponent).swap-\(UUID().uuidString)")
    }

    public static func swappedName(_ name: String) -> String? { originalName(name, marker: ".swap-") }

    static func trashName(for destination: URL) -> URL {
        destination.deletingLastPathComponent().appendingPathComponent(".\(destination.lastPathComponent).trash-\(UUID().uuidString)")
    }

    static func trashedName(_ name: String) -> String? { originalName(name, marker: ".trash-") }

    private static func originalName(_ name: String, marker text: String) -> String? {
        guard name.hasPrefix("."), let marker = name.range(of: text, options: .backwards),
            marker.lowerBound > name.index(after: name.startIndex), UUID(uuidString: String(name[marker.upperBound...])) != nil
        else { return nil }
        return String(name[name.index(after: name.startIndex)..<marker.lowerBound])
    }

    private static func renameExclusively(_ from: URL, to: URL) throws {
        #if os(Windows)
        try move(from, to: to)
        #else
        try FileManager.default.moveItem(at: from, to: to)
        #endif
    }

    @discardableResult
    public static func removeIfEmpty(_ url: URL) -> Bool {
        #if os(Windows)
        return path(url) { RemoveDirectoryW($0) }
        #else
        return url.withUnsafeFileSystemRepresentation { $0.map { rmdir($0) == 0 } ?? false }
        #endif
    }

    public func writePrivate(_ data: Data, to url: URL, stagingIn staging: URL?) throws {
        if let staging {
            #if os(Windows)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            #else
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            #endif
        }
        #if os(Windows)
        try Self.writeUserOnly(data, over: url, madeIn: staging ?? url.deletingLastPathComponent())
        #else
        try Self.writePrivatePOSIX(data, to: url, stagingIn: staging)
        #endif
    }

    public func modificationDate(atPath path: String) -> Date? {
        #if os(Windows)
        let handle = path.withCString(encodedAs: UTF16.self) {
            CreateFileW(
                $0, DWORD(FILE_READ_ATTRIBUTES), DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE), nil,
                DWORD(OPEN_EXISTING), DWORD(FILE_FLAG_BACKUP_SEMANTICS), nil)
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else { return nil }
        defer { CloseHandle(handle) }
        var time = FILETIME()
        guard GetFileTime(handle, nil, nil, &time) else { return nil }
        let ticks = Int64(UInt64(time.dwHighDateTime) << 32 | UInt64(time.dwLowDateTime)) - 116_444_736_000_000_000
        return Date(timeIntervalSince1970: TimeInterval(ticks / 10_000_000) + TimeInterval(ticks % 10_000_000) / 1e7)
        #else
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        #if canImport(Darwin)
        let time = info.st_mtimespec
        #else
        let time = info.st_mtim
        #endif
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1e9)
        #endif
    }

    public func trash(_ url: URL) throws {
        #if canImport(Darwin)
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        #elseif os(Windows)
        try WindowsRecycleBin.trash(url)
        #else
        try FileManager.default.removeItem(at: url)
        #endif
    }

    public func isQuarantined(_ url: URL) -> Bool {
        #if canImport(Darwin)
        return url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
        }
        #else
        return false
        #endif
    }
}

public struct FolderTrashFileOps: FileOps {
    public var folder: URL
    let system = SystemFileOps()

    public init(trash folder: URL) { self.folder = folder }

    public func swap(_ source: URL, into destination: URL, exists: Bool) throws {
        try system.swap(source, into: destination, exists: exists)
    }
    public func recoverInterruptedSwaps(in folder: URL) { system.recoverInterruptedSwaps(in: folder) }
    public func writePrivate(_ data: Data, to url: URL, stagingIn staging: URL?) throws {
        try system.writePrivate(data, to: url, stagingIn: staging)
    }
    public func modificationDate(atPath path: String) -> Date? { system.modificationDate(atPath: path) }
    public func isQuarantined(_ url: URL) -> Bool { system.isQuarantined(url) }

    public func trash(_ url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var name = url.lastPathComponent, n = 1
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) {
            n += 1
            name = "\(url.lastPathComponent) \(n)"
        }
        try FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(name))
    }
}

#if os(Windows)
extension SystemFileOps {
    private static func path<T>(_ url: URL, _ body: (UnsafePointer<WCHAR>) throws -> T) rethrows -> T {
        try url.withUnsafeFileSystemRepresentation { String(cString: $0!) }.withCString(encodedAs: UTF16.self, body)
    }

    static func writeUserOnly(_ data: Data, over destination: URL, madeIn folder: URL) throws {
        let temporary = folder.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        let handle = try Self.userOnly { security in
            Self.path(temporary) {
                CreateFileW($0, DWORD(GENERIC_WRITE), 0, &security, DWORD(CREATE_NEW), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
            }
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else { throw Self.lastError(temporary) }
        var written = data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                var n: DWORD = 0
                guard WriteFile(handle, bytes.baseAddress! + offset, DWORD(min(bytes.count - offset, 1 << 30)), &n, nil), n > 0 else {
                    return false
                }
                offset += Int(n)
            }
            return true
        }
        written = FlushFileBuffers(handle) && written
        CloseHandle(handle)
        do {
            guard written else { throw Self.lastError(temporary) }
            try Self.move(temporary, to: destination, replacing: true)
        } catch {
            _ = Self.path(temporary) { DeleteFileW($0) }
            throw error
        }
    }

    private static func move(_ from: URL, to: URL, replacing: Bool = false) throws {
        let moved = path(from) { old in path(to) { MoveFileExW(old, $0, replacing ? DWORD(MOVEFILE_REPLACE_EXISTING) : 0) } }
        guard moved else { throw lastError(to) }
    }

    private static func isPlainFile(_ url: URL) -> Bool {
        let attributes = path(url) { GetFileAttributesW($0) }
        return attributes != INVALID_FILE_ATTRIBUTES && attributes & DWORD(FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) == 0
    }

    private static func userOnly<T>(_ body: (inout SECURITY_ATTRIBUTES) throws -> T) throws -> T {
        var token: HANDLE?
        guard OpenProcessToken(GetCurrentProcess(), DWORD(TOKEN_QUERY), &token), let token else { throw lastError(nil) }
        defer { CloseHandle(token) }
        var size: DWORD = 0
        _ = GetTokenInformation(token, TokenUser, nil, 0, &size)
        let user = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<TOKEN_USER>.alignment)
        defer { user.deallocate() }
        var sid: LPWSTR?
        guard GetTokenInformation(token, TokenUser, user, size, &size),
            ConvertSidToStringSidW(user.assumingMemoryBound(to: TOKEN_USER.self).pointee.User.Sid, &sid), let sid
        else { throw lastError(nil) }
        defer { LocalFree(sid) }
        var descriptor: PSECURITY_DESCRIPTOR?
        let rules = "D:P(A;;FA;;;\(String(decodingCString: sid, as: UTF16.self)))"
        guard
            rules.withCString(
                encodedAs: UTF16.self,
                {
                    ConvertStringSecurityDescriptorToSecurityDescriptorW($0, DWORD(SDDL_REVISION_1), &descriptor, nil)
                })
        else { throw lastError(nil) }
        defer { LocalFree(descriptor) }
        var security = SECURITY_ATTRIBUTES(
            nLength: DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size), lpSecurityDescriptor: descriptor,
            bInheritHandle: false)
        return try body(&security)
    }

    private static func lastError(_ url: URL?) -> CocoaError {
        let code = GetLastError()
        let kind: CocoaError.Code
        switch Int32(bitPattern: code) {
        case ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND: kind = .fileNoSuchFile
        case ERROR_FILE_EXISTS, ERROR_ALREADY_EXISTS: kind = .fileWriteFileExists
        case ERROR_ACCESS_DENIED, ERROR_SHARING_VIOLATION: kind = .fileWriteNoPermission
        case ERROR_DISK_FULL, ERROR_HANDLE_DISK_FULL: kind = .fileWriteOutOfSpace
        default: kind = .fileWriteUnknown
        }
        var info: [String: Any] = [NSUnderlyingErrorKey: NSError(domain: "Win32", code: Int(code))]
        if let url { info[NSFilePathErrorKey] = url.path }
        return CocoaError(kind, userInfo: info)
    }
}
#endif
