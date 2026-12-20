import AllInOneIMECore
import Foundation
#if os(Windows)
import WinSDK
#endif

final class RimeStartTrail: @unchecked Sendable {
    static let finished: Set<String> = ["started", "ended at exit"]
    static let deploymentStart = "deploy start"
    static let deploymentEnds: Set<String> = ["deploy success", "deploy failure"]

    private let queue = DispatchQueue(label: "AllInOneIME.rimeStartTrail")
    private var handle: FileHandle?
    private let pid: Int32
    private let isRunning: @Sendable (Int32) -> Bool
    private var log: CoreLog { RimeService.log }

    init(pid: Int32 = ProcessInfo.processInfo.processIdentifier,
         isRunning: @escaping @Sendable (Int32) -> Bool = RimeStartTrail.isRunning) {
        self.pid = pid
        self.isRunning = isRunning
    }

    static func fileName(pid: Int32) -> String { "rime-start-\(pid).txt" }

    static func pid(ofFileName name: String) -> Int32? {
        guard name.hasPrefix("rime-start-"), name.hasSuffix(".txt") else { return nil }
        return Int32(name.dropFirst("rime-start-".count).dropLast(".txt".count))
    }

    func begin(in folder: URL) {
        perform { [self] in
            endTrails(in: folder)
            try? handle?.close()
            handle = Self.makeAnew(folder.appendingPathComponent(Self.fileName(pid: pid)))
            if handle == nil { log.error("librime's start trail not written (\(Self.fileName(pid: pid)))") }
        }
    }

    func step(_ step: String) {
        log.notice("librime: \(step)")
        let time = ISO8601DateFormatter.string(from: Date(), timeZone: TimeZone(identifier: "UTC") ?? .current,
                                               formatOptions: [.withInternetDateTime, .withFractionalSeconds])
        let line = Data("\(time) pid \(pid) \(step)\n".utf8)
        perform { [self] in
            do { try handle?.write(contentsOf: line) } catch { handle = nil }
        }
    }

    func flush() {
        queue.sync {}
    }

    private func perform(_ work: @escaping @Sendable () -> Void) {
        if Thread.isMainThread { queue.async(execute: work) } else { queue.sync(execute: work) }
    }

    private func endTrails(in folder: URL) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            guard let owner = Self.pid(ofFileName: name), owner == pid || !isRunning(owner) else { continue }
            let file = folder.appendingPathComponent(name)
            if let text = try? String(contentsOf: file, encoding: .utf8), let step = Self.unfinished(text) {
                log.error("the last start of librime ended during \"\(step)\" (\(name)): a crash or a kill there")
            }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func makeAnew(_ url: URL) -> FileHandle? {
        #if os(Windows)
        guard FileManager.default.createFile(atPath: url.path, contents: nil), let handle = FileHandle(forWritingAtPath: url.path)
        else { return nil }
        _ = try? handle.seekToEnd()
        return handle
        #else
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_APPEND | O_CLOEXEC, 0o644)
        return descriptor < 0 ? nil : FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        #endif
    }

    static func isRunning(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        #if os(Windows)
        guard let process = OpenProcess(DWORD(PROCESS_QUERY_LIMITED_INFORMATION), false, DWORD(pid)) else {
            return Int32(bitPattern: GetLastError()) == ERROR_ACCESS_DENIED
        }
        defer { CloseHandle(process) }
        var code: DWORD = 0
        guard GetExitCodeProcess(process, &code) else { return true }
        return code == DWORD(STILL_ACTIVE)
        #else
        return kill(pid, 0) == 0 || errno == EPERM
        #endif
    }

    static func unfinished(_ text: String) -> String? {
        var step: String?
        var deploying = false
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3)
            guard parts.count == 4, parts[1] == "pid" else { continue }
            let name = String(parts[3])
            if name == deploymentStart {
                deploying = true
            } else if deploymentEnds.contains(name) {
                deploying = false
            } else {
                step = name
            }
        }
        if let step, !finished.contains(step) { return step }
        return deploying ? deploymentStart : nil
    }
}
