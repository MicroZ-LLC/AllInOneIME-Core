import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum PluginHost {
    public struct Invocation: Equatable, Sendable {
        public var directory: String
        public var language: Language?
        public var preferences: Bool

        public init(directory: String, language: Language? = nil, preferences: Bool = false) {
            self.directory = directory
            self.language = language
            self.preferences = preferences
        }
    }

    public static let preferencesFlag = "--with-preferences"
    public static let randomByteCount = 512

    static func randomBytes(for manifest: PluginManifest) -> [UInt8]? {
        guard manifest.random == true else { return nil }
        var generator = SystemRandomNumberGenerator()
        return (0..<randomByteCount).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }

    public struct RunInput: Codable, Equatable, Sendable {
        public var input: String
        public var preferences: [String: String]

        public init(input: String, preferences: [String: String]) {
            self.input = input
            self.preferences = preferences
        }
    }

    public static func invocation(_ arguments: [String]) -> Invocation? {
        guard let directory = arguments.first else { return nil }
        var language: Language?
        if let index = arguments.dropFirst().firstIndex(of: "--language"), index + 1 < arguments.count {
            language = Language(rawValue: arguments[index + 1]).flatMap { $0 == .chinese || $0 == .english ? $0 : nil }
        }
        return Invocation(directory: directory, language: language, preferences: arguments.dropFirst().contains(preferencesFlag))
    }

    public static func run(directory path: String, language: Language? = nil, preferences: Bool = false,
                           appVersion: String = AppVersion.string) -> Int32 {
        func fail(_ message: String) -> Int32 {
            FileHandle.standardError.write(Data((message + "\n").utf8))
            return 1
        }
        let manifest: PluginManifest, source: Data
        switch script(in: path, appVersion: appVersion) {
        case let .success(found): (manifest, source) = found
        case let .failure(failure): return fail(failure.message)
        }
        let read = FileHandle.standardInput.readDataToEndOfFile()
        var input = String(decoding: read, as: UTF8.self)
        var values: [String: String]?
        if preferences {
            guard let given = try? JSONDecoder().decode(RunInput.self, from: read) else { return fail("No input on standard input") }
            (input, values) = (given.input, given.preferences)
        }
        input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let text = try PluginScript.evaluate(source: String(decoding: source, as: UTF8.self), input: input,
                                                 fetcher: URLSessionFetcher(hosts: manifest.hosts), language: language,
                                                 random: randomBytes(for: manifest), preferences: values)
            FileHandle.standardOutput.write(Data(text.utf8))
            return 0
        } catch {
            return fail((error as? LocalizedError)?.errorDescription ?? "\(error)")
        }
    }

    static func script(in path: String, appVersion: String) -> Result<(manifest: PluginManifest, source: Data), CompletionFailure> {
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("plugin.json")),
              let manifest = try? JSONDecoder().decode(PluginManifest.self, from: data) else {
            return .failure("The plugin has no readable plugin.json")
        }
        if let problem = manifest.problem(appVersion: appVersion) { return .failure(.init("Plugin \(manifest.name): \(problem)")) }
        guard manifest.type == .script, let script = manifest.script,
              let source = try? Data(contentsOf: directory.appendingPathComponent(script)),
              source.count <= PluginManifest.maxScriptBytes else {
            return .failure(.init("Plugin \(manifest.name): no script, or larger than \(PluginManifest.maxScriptBytes / 1024) KB"))
        }
        return .success((manifest, source))
    }
}

public enum PluginRunner {
    public static func command(for plugin: InstalledPlugin, executable: String, language: Language? = nil) -> CustomCommand {
        let preferences = !plugin.manifest.preferences.isEmpty
        return CustomCommand(name: plugin.name, type: .run,
                             argv: [executable, "--run-plugin", plugin.directory.path] + (language.map { ["--language", $0.rawValue] } ?? [])
                                 + (preferences ? [PluginHost.preferencesFlag] : []),
                             stdin: CustomCommand.placeholder, ascii: plugin.manifest.narrowsInput && !preferences,
                             timeoutSeconds: plugin.manifest.timeout)
    }

    public static func standardInput(_ input: String, preferences: [String: String]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(PluginHost.RunInput(input: input, preferences: preferences))).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    public static func run(_ plugin: InstalledPlugin, input: String, language: Language? = nil,
                           preferences: (@Sendable () -> [String: String])? = nil,
                           executable: String = Bundle.main.executablePath ?? CommandLine.arguments[0])
        -> AsyncThrowingStream<ConversionUpdate, Error> {
        let command = command(for: plugin, executable: executable, language: language)
        guard !plugin.manifest.preferences.isEmpty else { return CommandRunner.run(command, input: input) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let values = PluginPreference.values(for: plugin, set: preferences?() ?? [:])
                    let text = plugin.manifest.narrowsInput ? CustomCommand.halfWidth(input) : input
                    for try await update in CommandRunner.run(command, input: standardInput(text, preferences: values)) {
                        continuation.yield(update)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
