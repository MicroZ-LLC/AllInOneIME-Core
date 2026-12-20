import Foundation

public protocol ProcessLauncher: Sendable {
    var canLaunch: Bool { get }
    var environment: [String: String] { get }
    var loginEnvironment: [String: String] { get }
    func isRunnable(_ program: URL) -> Bool
    func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess
}

public enum ProcessIO {
    case inherit
    case null
    case pipe(Pipe)
    case file(FileHandle)
}

public struct LaunchSpec {
    public var executable: URL
    public var arguments: [String]
    public var environment: [String: String]?
    public var directory: URL?
    public var standardInput: ProcessIO
    public var standardOutput: ProcessIO
    public var standardError: ProcessIO
    public var onExit: (@Sendable (any LaunchedProcess) -> Void)?

    public init(executable: URL, arguments: [String] = [], environment: [String: String]? = nil, directory: URL? = nil,
                standardInput: ProcessIO = .inherit, standardOutput: ProcessIO = .inherit, standardError: ProcessIO = .inherit,
                onExit: (@Sendable (any LaunchedProcess) -> Void)? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.directory = directory
        self.standardInput = standardInput
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.onExit = onExit
    }
}

public protocol LaunchedProcess: AnyObject, Sendable {
    var processIdentifier: Int32 { get }
    var isRunning: Bool { get }
    var treeIsRunning: Bool { get }
    var terminationStatus: Int32 { get }
    func waitUntilExit()
    @discardableResult func terminate() -> Bool
    @discardableResult func kill() -> Bool
}

public enum ProcessLaunchError: Error, LocalizedError, Equatable {
    case unsupported

    public var errorDescription: String? {
        switch self {
        case .unsupported: return "Programs can't be started on this platform"
        }
    }
}

public struct NoProcessLauncher: ProcessLauncher {
    public init() {}
    public var canLaunch: Bool { false }
    public var environment: [String: String] { ProcessInfo.processInfo.environment }
    public var loginEnvironment: [String: String] { [:] }
    public func isRunnable(_ program: URL) -> Bool { false }
    public func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess { throw ProcessLaunchError.unsupported }
}
