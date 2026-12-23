import Foundation

public struct AWSProcessRequest: Equatable, Sendable {
    public var arguments: [String]
    public var environment: [String: String]
    public var directory: URL
    public var timeout: TimeInterval

    public init(arguments: [String], environment: [String: String], directory: URL, timeout: TimeInterval) {
        self.arguments = arguments
        self.environment = environment
        self.directory = directory
        self.timeout = timeout
    }
}

public struct AWSProcessResult: Equatable, Sendable {
    public var status: Int32
    public var standardOutput: Data
    public var standardError: Data

    public init(status: Int32, standardOutput: Data, standardError: Data = Data()) {
        self.status = status
        self.standardOutput = standardOutput
        self.standardError = standardError
    }
}

public enum AWSProcessError: Error, Equatable, Sendable {
    case notFound(String)
    case timedOut(TimeInterval)
}

public enum AWSProcessRunner {
    private static let liveRunRegistry = RunRegistry()
    static func liveRuns(argvContaining token: String) -> Int { liveRunRegistry.count(argvContaining: token) }

    static let maxOutput = 1 << 20

    public static func resolve(_ program: String, path: String?, directory: URL) -> URL? {
        #if os(Windows)
        return WindowsPrograms.find(program, path: path, directory: directory)
        #else
        let fm = FileManager.default
        if program.contains("/") {
            let url = program.hasPrefix("/") ? URL(fileURLWithPath: program) : directory.appendingPathComponent(program)
            return fm.isExecutableFile(atPath: url.path) ? url : nil
        }
        for folder in (path ?? "").split(separator: ":") where !folder.isEmpty {
            let candidate = URL(fileURLWithPath: String(folder)).appendingPathComponent(program)
            if fm.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
        #endif
    }

    public static func run(_ request: AWSProcessRequest) async throws -> AWSProcessResult {
        guard let program = request.arguments.first,
              let url = resolve(program, path: CommandRunner.searchPath(request.environment), directory: request.directory) else {
            throw AWSProcessError.notFound(request.arguments.first ?? "")
        }
        let run = Run(argv: request.arguments)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                run.start(url, request, continuation)
            }
        } onCancel: {
            run.stop()
        }
    }

    private final class Run: @unchecked Sendable {
        private let lock = NSLock()
        private let processes = Platform.current.processes
        private var process: (any LaunchedProcess)?
        private var output = Data(), errors = Data()
        private var timedOut = false, finished = false, started = false, cancelled = false
        private var continuation: CheckedContinuation<AWSProcessResult, Error>?
        private var timeout: TimeInterval = 60
        private var openReads: [ObjectIdentifier: FileHandle] = [:]
        private let pipes = DispatchGroup()

        init(argv: [String]) {
            AWSProcessRunner.liveRunRegistry.add(self, argv: argv)
        }

        deinit {
            AWSProcessRunner.liveRunRegistry.remove(self)
        }

        private func capture(_ pipe: Pipe, isOutput: Bool) {
            pipes.enter()
            lock.lock()
            openReads[ObjectIdentifier(pipe.fileHandleForReading)] = pipe.fileHandleForReading
            lock.unlock()
            pipe.fileHandleForReading.readabilityHandler = { [self] handle in
                repeat {
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        lock.lock()
                        let wasReading = openReads.removeValue(forKey: ObjectIdentifier(handle)) != nil
                        lock.unlock()
                        if wasReading {
                            handle.readabilityHandler = nil
                            pipes.leave()
                        }
                        return
                    }
                    lock.lock()
                    if isOutput {
                        if output.count < AWSProcessRunner.maxOutput { output.append(chunk.prefix(AWSProcessRunner.maxOutput - output.count)) }
                    } else if errors.count < AWSProcessRunner.maxOutput {
                        errors.append(chunk.prefix(AWSProcessRunner.maxOutput - errors.count))
                    }
                    lock.unlock()
                } while handle.hasMoreToRead
            }
        }

        func start(_ url: URL, _ request: AWSProcessRequest, _ continuation: CheckedContinuation<AWSProcessResult, Error>) {
            lock.lock()
            self.continuation = continuation
            timeout = request.timeout
            let skip = cancelled
            lock.unlock()
            if skip { return finish(CancellationError()) }
            let stdout = Pipe(), stderr = Pipe()
            capture(stdout, isOutput: true)
            capture(stderr, isOutput: false)
            let spec = LaunchSpec(executable: url, arguments: Array(request.arguments.dropFirst()), environment: request.environment,
                                  directory: request.directory, standardInput: .null, standardOutput: .pipe(stdout),
                                  standardError: .pipe(stderr)) { [self] process in
                DispatchQueue.global().async { [self] in
                    _ = pipes.wait(timeout: .now() + 1)
                    finish(nil, status: process.terminationStatus)
                }
            }
            let process: any LaunchedProcess
            do {
                process = try processes.launch(spec)
            } catch {
                lock.lock()
                let reading = Array(openReads.values)
                openReads = [:]
                lock.unlock()
                for handle in reading {
                    handle.readabilityHandler = nil
                    pipes.leave()
                    try? handle.close()
                }
                return finish(AWSProcessError.notFound(request.arguments.first ?? ""))
            }
            lock.lock()
            if !finished { self.process = process }
            started = true
            let stopped = cancelled && !finished
            lock.unlock()
            if stopped { kill() }
            DispatchQueue.global().asyncAfter(deadline: .now() + max(request.timeout, 0.1)) { [weak self] in
                guard let self else { return }
                lock.lock()
                let running = !finished
                if running { timedOut = true }
                lock.unlock()
                if running { kill() }
            }
        }

        func stop() {
            lock.lock()
            cancelled = true
            let running = started && !finished
            lock.unlock()
            if running { kill() }
        }

        private func kill() {
            guard let process = lock.withLock({ process }) else { return }
            process.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { process.kill() }
        }

        private func finish(_ error: Error?, status: Int32 = 0) {
            lock.lock()
            guard !finished, let continuation else { return lock.unlock() }
            finished = true
            self.continuation = nil
            process = nil
            let (output, errors, timedOut, cancelled, timeout) = (output, errors, timedOut, cancelled, timeout)
            let leftOpen = Array(openReads.values)
            openReads = [:]
            lock.unlock()
            leftOpen.forEach { handle in
                handle.drainAndDrop()
                pipes.leave()
            }
            if let error { return continuation.resume(throwing: error) }
            if cancelled { return continuation.resume(throwing: CancellationError()) }
            if timedOut { return continuation.resume(throwing: AWSProcessError.timedOut(timeout)) }
            continuation.resume(returning: AWSProcessResult(status: status, standardOutput: output, standardError: errors))
        }
    }
}
