import Foundation

public struct GitProgram: GitRunning {
    private let isQuiet: Bool
    private let timeout: TimeInterval

    public init(quiet: Bool = false, timeout: TimeInterval = ExtensionSources.timeout) { (isQuiet, self.timeout) = (quiet, timeout) }

    public func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
        let processes = Platform.current.processes
        var environment = ExtensionSources.gitEnvironment(base: processes.environment, login: processes.loginEnvironment)
        if isQuiet { environment["GCM_INTERACTIVE"] = "never" }
        guard let program = Self.find(environment) else { throw ExtensionSourceError.gitNotInstalled }
        let (start, timeout) = (environment, timeout)
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(
                    with: Result { try Self.run(program, arguments, in: directory, environment: start, timeout: timeout, processes) })
            }
        }
    }

    static func find(_ environment: [String: String]) -> URL? {
        if let found = CommandRunner.resolve("git", path: CommandRunner.searchPath(environment)) { return found }
        #if os(Windows)
        let places = [("ProgramFiles", #"Git\cmd\git.exe"#), ("LOCALAPPDATA", #"Programs\Git\cmd\git.exe"#)]
        let programs = places.compactMap { variable, rest in
            WindowsPrograms.variable(variable, in: environment).map { URL(fileURLWithPath: $0 + "\\" + rest) }
        }
        return programs.first { FileManager.default.fileExists(atPath: $0.path) }
        #else
        return nil
        #endif
    }

    private static func run(
        _ program: URL, _ arguments: [String], in directory: URL?, environment: [String: String], timeout: TimeInterval,
        _ processes: any ProcessLauncher
    ) throws -> GitResult {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent("allinoneime-git-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: folder) }
        let files = ["output", "errors"].map(folder.appendingPathComponent)
        for file in files { try Data().write(to: file) }
        let handles = try files.map(FileHandle.init(forWritingTo:))
        defer { for handle in handles { try? handle.close() } }
        let over = DispatchSemaphore(value: 0)
        let process: any LaunchedProcess
        do {
            process = try processes.launch(
                LaunchSpec(
                    executable: program, arguments: arguments, environment: environment, directory: directory, standardInput: .null,
                    standardOutput: .file(handles[0]), standardError: .file(handles[1]), onExit: { _ in over.signal() }))
        } catch { throw ExtensionSourceError.git(error.localizedDescription) }
        guard over.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            if over.wait(timeout: .now() + 1) == .timedOut { process.kill() }
            throw ExtensionSourceError.timedOut(timeout)
        }
        let printed = files.map { String(decoding: (try? Data(contentsOf: $0)) ?? Data(), as: UTF8.self) }
        return GitResult(status: process.terminationStatus, output: printed[0], errors: printed[1])
    }
}
