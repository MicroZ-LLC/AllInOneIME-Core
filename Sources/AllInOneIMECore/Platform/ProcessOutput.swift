import Foundation

public enum ProcessOutput {
    public struct Result: Equatable, Sendable {
        public var status: Int32
        public var output: Data
        public var errors: Data

        public init(status: Int32, output: Data, errors: Data) {
            self.status = status
            self.output = output
            self.errors = errors
        }
    }

    public struct TimedOut: LocalizedError, Equatable, Sendable {
        public var program: String
        public var seconds: TimeInterval

        public init(program: String, seconds: TimeInterval) {
            self.program = program
            self.seconds = seconds
        }

        public var errorDescription: String? {
            let seconds = String(format: "%g", self.seconds)
            return tr("\(program) 超时（\(seconds) 秒），已停止", "\(program) timed out after \(seconds) seconds and was stopped")
        }
    }

    public struct Gathered: Equatable, Sendable {
        public var result: Result
        public var timedOut: Bool
    }

    static let pipesAfterExit: TimeInterval = 1
    static let pipesAfterKill: TimeInterval = 0.2

    public static func run(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil,
                           directory: URL? = nil, input: Data? = nil, timeout: TimeInterval,
                           processes: any ProcessLauncher = Platform.current.processes) throws -> Result {
        let gathered = try gather(executable, arguments, environment: environment, directory: directory, input: input,
                                  timeout: timeout, processes: processes)
        guard !gathered.timedOut else { throw TimedOut(program: executable.lastPathComponent, seconds: timeout) }
        return gathered.result
    }

    public final class Cancellation: Sendable {
        fileprivate let wake = DispatchSemaphore(value: 0)
        public init() {}
        public func cancel() { wake.signal() }
    }

    public static func gather(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil,
                              directory: URL? = nil, input: Data? = nil, timeout: TimeInterval,
                              processes: any ProcessLauncher = Platform.current.processes,
                              cancellation: Cancellation? = nil, started: ((any LaunchedProcess) -> Void)? = nil) throws -> Gathered {
        let out = Pipe(), errors = Pipe(), feed = input.map { _ in Pipe() }
        let ended = DispatchSemaphore(value: 0)
        let launched = try processes.launch(LaunchSpec(executable: executable, arguments: arguments, environment: environment,
                                                       directory: directory, standardInput: feed.map(ProcessIO.pipe) ?? .null,
                                                       standardOutput: .pipe(out), standardError: .pipe(errors),
                                                       onExit: { _ in
                                                           ended.signal()
                                                           cancellation?.wake.signal()
                                                       }))
        started?(launched)
        if let feed, let input { write(input, to: feed.fileHandleForWriting) }
        let output = PipeReader(out.fileHandleForReading), said = PipeReader(errors.fileHandleForReading)
        let deadline = DispatchTime.now() + max(timeout, 0)
        _ = cancellation?.wake.wait(timeout: deadline)
        let exited = ended.wait(timeout: cancellation == nil ? deadline : .now()) == .success
        let endedAtLast = exited || stop(launched, ended: ended)
        let pipes = DispatchTime.now() + (exited ? pipesAfterExit : pipesAfterKill)
        _ = output.done.wait(timeout: pipes)
        _ = said.done.wait(timeout: pipes)
        let result = Result(status: endedAtLast ? launched.terminationStatus : -1, output: output.take(), errors: said.take())
        return Gathered(result: result, timedOut: !exited)
    }

    private static func stop(_ launched: any LaunchedProcess, ended: DispatchSemaphore) -> Bool {
        launched.terminate()
        if ended.wait(timeout: .now() + 0.5) == .success {
            if launched.treeIsRunning { launched.kill() }
            return true
        }
        if launched.treeIsRunning { launched.kill() }
        return ended.wait(timeout: .now() + 0.2) == .success
    }

    private static func write(_ data: Data, to handle: FileHandle) {
        Thread.detachNewThread {
            try? handle.write(contentsOf: data)
            try? handle.close()
        }
    }
}

private final class PipeReader: @unchecked Sendable {
    let done = DispatchSemaphore(value: 0)
    private let data = Locked<Data?>(initialState: Data())

    init(_ handle: FileHandle) {
        Thread.detachNewThread { [self] in
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                data.withLock { $0?.append(chunk) }
            }
            done.signal()
        }
    }

    func take() -> Data {
        data.withLock { stored in
            defer { stored = nil }
            return stored ?? Data()
        }
    }
}
