#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct HookedLauncher: ProcessLauncher {
    var beforeTheLaunchReturns: @Sendable () -> Void = {}
    var beforeTheEndIsTold: @Sendable () -> Void = {}

    var canLaunch: Bool { true }
    var environment: [String: String] { AuditChild.environment }
    var loginEnvironment: [String: String] { AuditChild.environment }
    func isRunnable(_ program: URL) -> Bool { true }

    func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
        var hooked = spec
        hooked.onExit = { [beforeTheEndIsTold, tellTheEnd = spec.onExit] process in
            beforeTheEndIsTold()
            tellTheEnd?(process)
        }
        let process = try FoundationProcessLauncher().launch(hooked)
        beforeTheLaunchReturns()
        return process
    }
}

private struct SignalFolder: Sendable {
    enum Signal: String {
        case holder, ended, printed, reading, result, go, received, done, release
    }

    let url: URL

    init() throws {
        url = TestScratch.temporary("command-input-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ signal: Signal) -> URL { url.appendingPathComponent(signal.rawValue) }
    func has(_ signal: Signal) -> Bool { FileManager.default.fileExists(atPath: file(signal).path) }
    func give(_ signal: Signal) { FileManager.default.createFile(atPath: file(signal).path, contents: Data()) }

    func block(until signal: Signal) {
        let deadline = Date().addingTimeInterval(60)
        while !has(signal), Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    }

    var holder: Int32? { AuditChild.pids(in: file(.holder)).first }
    var holderLives: Bool { holder.map(AuditChild.running) ?? false }

    func remove() {
        AuditChild.endAll(listedIn: file(.holder))
        try? FileManager.default.removeItem(at: url)
    }
}

struct CommandRunnerInputTests {
    static let largeInput = 1024 * 1024
    static let moreThanAPipeHolds = 100_000
    static let outputLimit = 1000

    static let waitFor = #"wait_for() { n=0; while [ ! -e "$1" ] && [ $n -lt 6000 ]; do sleep 0.05; n=$((n+1)); done; }"#

    static let holdOutsideTheGroup = """
        \(waitFor)
        hold='echo $$ > "$1/holder.new"; mv "$1/holder.new" "$1/holder"; n=0
        while [ ! -e "$1/release" ] && [ $n -lt 6000 ]; do sleep 0.05; n=$((n+1)); done'
        exec 3<&0
        if command -v setsid >/dev/null 2>&1; then
            setsid sh -c "$hold" sh "$1" <&3 >/dev/null 2>&1 &
        else
            set -m
            sh -c "$hold" sh "$1" <&3 >/dev/null 2>&1 &
        fi
        wait_for "$1/holder"
        """

    static func pattern(_ count: Int) -> String {
        String(decoding: (0..<count).map { UInt8(97 + $0 % 26) }, as: UTF8.self)
    }

    private static func argv(_ script: String, _ signals: SignalFolder) -> [String] {
        ["sh", "-c", script, "sh", signals.url.path]
    }

    private static func start(_ script: String, input: Int, timeout: Double, _ signals: SignalFolder, _ launcher: HookedLauncher,
                              result: Locked<Result<String, Error>?>) -> Task<Void, Never> {
        Task {
            await Platform.$override.withValue(Platform(processes: launcher)) {
                let ended: Result<String, Error>
                do {
                    ended = .success(try await CommandRunner.output(argv(script, signals), stdin: pattern(input), timeout: timeout,
                                                                    maxOutput: outputLimit, environment: AuditChild.environment))
                } catch {
                    ended = .failure(error)
                }
                result.withLock { $0 = ended }
                signals.give(.result)
            }
        }
    }

    private static func expectStopReportedWhileTheInputIsHeld(_ expected: CommandRunner.RunError, script: String, timeout: Double,
                                                              _ signals: SignalFolder, _ launcher: HookedLauncher) async {
        let result = Locked<Result<String, Error>?>(initialState: nil)
        let command = start(script, input: moreThanAPipeHolds, timeout: timeout, signals, launcher, result: result)
        let reported = await Timing.eventually { result.withLock { $0 } != nil }
        #expect(signals.holderLives, "the helper ended before the check, so the test proves nothing")
        #expect(reported, "the stopped command reported nothing while its helper held the input")
        signals.give(.release)
        await command.value
        let outcome = result.withLock { $0 }
        #expect(throws: expected) { try outcome?.get() }
    }

    @Test func tooMuchOutputIsReportedWhileAHelperThatOutlivesTheCommandHoldsItsInput() async throws {
        let signals = try SignalFolder()
        defer { signals.remove() }
        let script = """
            \(Self.waitFor)
            exec 3<&0
            dd bs=1000 count=1 of=/dev/null 2>/dev/null
            (wait_for "$1/ended"; head -c 200000 /dev/zero; : > "$1/printed"; wait_for "$1/release") <&3 &
            echo $! > "$1/holder"
            exit 0
            """
        let launcher = HookedLauncher(beforeTheEndIsTold: {
            signals.give(.ended)
            signals.block(until: .printed)
        })
        await Self.expectStopReportedWhileTheInputIsHeld(.tooMuchOutput, script: script, timeout: Double(Timing.longSleep), signals, launcher)
    }

    @Test func theTimeLimitIsReportedWhileAHelperOutsideTheGroupHoldsTheInput() async throws {
        let signals = try SignalFolder()
        defer { signals.remove() }
        let script = """
            \(Self.holdOutsideTheGroup)
            dd bs=1000 count=1 of=/dev/null 2>/dev/null <&3
            exec sleep \(Timing.longSleep)
            """
        let launcher = HookedLauncher(beforeTheLaunchReturns: { signals.block(until: .holder) })
        await Self.expectStopReportedWhileTheInputIsHeld(.timedOut(2), script: script, timeout: 2, signals, launcher)
    }

    @Test(arguments: [20, largeInput])
    func aBackgroundChildGetsAllOfItsInputWhenTheCommandEndsBeforeItsWriterExists(bytes: Int) async throws {
        let signals = try SignalFolder()
        defer { signals.remove() }
        let script = """
            \(Self.waitFor)
            exec 3<&0
            (wait_for "$1/go"; cat <&3 > "$1/received"; : > "$1/done") >/dev/null 2>&1 &
            echo $! > "$1/holder"
            exit 0
            """
        let launcher = HookedLauncher(beforeTheLaunchReturns: {
            signals.block(until: .result)
            Thread.sleep(forTimeInterval: 0.3)
        })
        let result = Locked<Result<String, Error>?>(initialState: nil)
        await Self.start(script, input: bytes, timeout: Double(Timing.longSleep), signals, launcher, result: result).value
        #expect(throws: Never.self) { try result.withLock { $0 }?.get() }
        signals.give(.go)
        #expect(await Timing.eventually { signals.has(.done) }, "the background child never came to the end of its input")
        let received = try Data(contentsOf: signals.file(.received))
        #expect(received == Data(Self.pattern(bytes).utf8), "the background child received \(received.count) of \(bytes) bytes")
    }

    private static func resultOfReading(_ input: String, script: String, _ signals: SignalFolder) async throws -> String {
        try await Platform.$override.withValue(Platform(processes: launcherThatWaitsForTheReader(signals))) {
            try await CommandRunner.output(argv(script, signals), stdin: input, timeout: Double(Timing.longSleep),
                                           maxOutput: outputLimit, environment: AuditChild.environment)
        }
    }

    private static func resultOfAUsersCommand(_ input: String, script: String, _ signals: SignalFolder) async throws -> String {
        let command = CustomCommand(name: "reader", type: .run, argv: argv(script, signals), stdin: "{input}",
                                    timeoutSeconds: Double(Timing.longSleep))
        return try await Platform.$override.withValue(Platform(processes: launcherThatWaitsForTheReader(signals))) {
            var text = ""
            for try await update in CommandRunner.run(command, input: input, environment: AuditChild.environment) where update.isFinal {
                text = update.rawText
            }
            return text
        }
    }

    private static func launcherThatWaitsForTheReader(_ signals: SignalFolder) -> HookedLauncher {
        HookedLauncher(beforeTheLaunchReturns: {
            signals.block(until: .reading)
            Thread.sleep(forTimeInterval: 0.3)
        })
    }

    static let readOnce = #": > "$1/reading"; dd bs=1000000 count=1 2>/dev/null | wc -c"#

    static let decodeEachPiece = """
        : > "$1/reading"
        exec perl -e 'while (my $read = sysread(STDIN, my $piece, 1000000)) { $bytes += $read; $broken++ unless utf8::decode($piece); }
        printf "%d bytes, %d broken pieces", $bytes, $broken'
        """

    static let chineseText = "ok" + String(repeating: "\u{6C49}", count: 10_001)

    @Test func aProgramThatReadsOnceGetsAllOfItsInput() async throws {
        let signals = try SignalFolder()
        defer { signals.remove() }
        let printed = try await Self.resultOfReading(Self.pattern(40_000), script: Self.readOnce, signals)
        #expect(printed == "40000")
    }

    @Test func aUsersCommandThatReadsOnceGetsAllOfItsInput() async throws {
        let signals = try SignalFolder()
        defer { signals.remove() }
        let printed = try await Self.resultOfAUsersCommand(Self.pattern(40_000), script: Self.readOnce, signals)
        #expect(printed == "40000")
    }

    @Test func aProgramThatDecodesEachPieceSeesNoBrokenCharacter() async throws {
        #expect(Self.chineseText.utf8.count == 30_005)
        let signals = try SignalFolder()
        defer { signals.remove() }
        let printed = try await Self.resultOfReading(Self.chineseText, script: Self.decodeEachPiece, signals)
        #expect(printed == "30005 bytes, 0 broken pieces")
    }

    @Test func aUsersCommandThatDecodesEachPieceSeesNoBrokenCharacter() async throws {
        let signals = try SignalFolder()
        defer { signals.remove() }
        let printed = try await Self.resultOfAUsersCommand(Self.chineseText, script: Self.decodeEachPiece, signals)
        #expect(printed == "30005 bytes, 0 broken pieces")
    }
}
#endif
