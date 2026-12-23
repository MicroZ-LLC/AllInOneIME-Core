import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum RunnableFile {
    public static func make(_ file: URL, permissions: Int = 0o755) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
        #if canImport(Glibc) || canImport(Musl)
        waitUntilNoForkedChildHoldsItOpenForWriting(file)
        #endif
    }

    #if canImport(Glibc) || canImport(Musl)
    private static let setLeaseCommand: Int32 = 1024
    private static let patience: TimeInterval = 60

    private static func waitUntilNoForkedChildHoldsItOpenForWriting(_ file: URL) {
        let descriptor = open(file.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        let deadline = Date().addingTimeInterval(patience)
        while fcntl(descriptor, setLeaseCommand, Int32(F_RDLCK)) != 0 {
            guard errno == EAGAIN, Date() < deadline else { return }
            usleep(1000)
        }
        _ = fcntl(descriptor, setLeaseCommand, Int32(F_UNLCK))
    }
    #endif
}
