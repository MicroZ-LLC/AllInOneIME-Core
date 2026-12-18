import Foundation
import Testing
@testable import AllInOneIMECore
#if os(Linux)
import Glibc
#endif
#if os(macOS)
import OSLog
#endif

// Row 6 of the 0.7.9 quality plan, round 2: the independent review of Core #15, finding 4. A part of a log message marked
// `\(private: …)` (`CoreLog.Message`) is never written where the log is public: `CoreLog.listen` hears it as `<private>`,
// and so do standard error (the sink off Apple's platforms, read back from file descriptor 2 on Linux) and Apple's log
// (`os.Logger`, `privacy: .private`: read back with `OSLogStore` of this process, which shows a private part as
// `<private>` as `log show` does); the public parts stay as they are. DiagnosticsPublicLogSourceTests checks how the
// callers mark parts.
//
// Each test's secret is a marker of its own, so a message another test logs meanwhile is told apart.

/// One test's messages, logged through a `CoreLog` of its own and heard by `CoreLog.listen`.
final class DXPrivateLog: @unchecked Sendable {
    let log = CoreLog(subsystem: "com.allinoneime.tests", category: "private-log")
    let marker: String
    private let heardLines = Locked<[String]>(initialState: [])
    private var stop: (@Sendable () -> Void)?

    init(_ marker: String) {
        self.marker = marker
        let lines = heardLines
        stop = CoreLog.listen { message in lines.withLock { $0.append(message) } }
    }

    deinit { stop?() }

    /// What was heard with `marker` in it (the public text of each message carries it).
    var heard: [String] { heardLines.withLock { lines in lines.filter { $0.contains(marker) } } }
}

struct DiagnosticsPrivateLogTests {
    static let secret = "sk-DXPRIV-0123456789secret"

    @Test func onePrivatePartIsHeardAsPrivate() {
        let rig = DXPrivateLog("DXPL01")
        rig.log.error("DXPL01 request failed: \(private: Self.secret) (kept)")
        #expect(rig.heard == ["DXPL01 request failed: <private> (kept)"])
    }

    @Test func severalPrivatePartsEachHeardAsPrivate() {
        let rig = DXPrivateLog("DXPL02")
        rig.log.notice("DXPL02 a \(private: Self.secret + "-1") b \(private: Self.secret + "-2") c \(private: Self.secret + "-3") d")
        #expect(rig.heard == ["DXPL02 a <private> b <private> c <private> d"])
    }

    @Test func aPrivatePartFirstAndLast() {
        let rig = DXPrivateLog("DXPL03")
        rig.log.info("\(private: Self.secret) DXPL03 middle \(private: Self.secret)")
        #expect(rig.heard == ["<private> DXPL03 middle <private>"])
    }

    /// An empty private part is still marked: nothing in the message says whether a part was empty.
    @Test func anEmptyPrivatePart() {
        let rig = DXPrivateLog("DXPL04")
        rig.log.debug("DXPL04 before \(private: "") after")
        #expect(rig.heard == ["DXPL04 before <private> after"])
    }

    /// A message with no private part is heard as it is, interpolations and all (both overloads).
    @Test func noPrivatePartIsUnchanged() {
        let rig = DXPrivateLog("DXPL05")
        let count = 3
        let message: CoreLog.Message = "DXPL05 message \(count) of <kind> \("open")"
        rig.log.error(message)
        rig.log.error("DXPL05 plain text \(count)")
        #expect(rig.heard == ["DXPL05 message 3 of <kind> open", "DXPL05 plain text 3"])
    }

    /// Whatever the value's type: an error's description is private too.
    @Test func anErrorDescriptionIsPrivate() {
        struct Failure: Error, CustomStringConvertible { var description: String { DiagnosticsPrivateLogTests.secret } }
        let rig = DXPrivateLog("DXPL06")
        rig.log.error("DXPL06 failed: \(private: Failure())")
        #expect(rig.heard == ["DXPL06 failed: <private>"])
        #expect(!rig.heard.contains { $0.contains("DXPRIV") })
    }

    #if os(macOS)
    /// Apple's log as `log show` reads it: the secret is not in it, `<private>` is. (Past the first private part
    /// `OSLog.swift` makes all the rest one private part: a message is fixed when compiled.)
    @Test func applesLogHasPrivateNotTheSecret() throws {
        let start = Date().addingTimeInterval(-1)
        let log = CoreLog(subsystem: "com.allinoneime.tests.private-log", category: "private-log")
        log.error("DXPL08 public \(private: Self.secret) tail")
        log.error("DXPL08 a \(private: Self.secret) b \(private: Self.secret) c")
        log.error("DXPL08 plain \(8)")
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let entries = try store.getEntries(at: store.position(date: start),
                                           matching: NSPredicate(format: "subsystem == %@", "com.allinoneime.tests.private-log"))
        let written = entries.compactMap { ($0 as? OSLogEntryLog)?.composedMessage }.filter { $0.contains("DXPL08") }
        #expect(written == ["DXPL08 public <private> tail", "DXPL08 a <private> b <private>", "DXPL08 plain 8"])
        #expect(!written.contains { $0.contains("DXPRIV") })
    }
    #endif

    #if os(Linux)
    /// Off Apple's platforms the sink is standard error: what it writes, read back from file descriptor 2.
    @Test func standardErrorHasPrivateNotTheSecret() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("dxpl-\(UUID().uuidString).log").path
        let file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        try #require(file >= 0)
        defer { unlink(path) }
        let saved = dup(2)
        dup2(file, 2)
        let log = CoreLog(subsystem: "com.allinoneime.tests", category: "private-log")
        log.error("DXPL07 a \(private: Self.secret) b \(private: Self.secret) c")
        log.error("DXPL07 plain")
        dup2(saved, 2)
        close(saved)
        close(file)
        let written = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map(String.init)
            .filter { $0.contains("DXPL07") }
        #expect(written == ["com.allinoneime.tests [private-log] error: DXPL07 a <private> b <private> c",
                            "com.allinoneime.tests [private-log] error: DXPL07 plain"])
    }
    #endif
}
