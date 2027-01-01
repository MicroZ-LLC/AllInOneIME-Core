#if os(Windows)
import Foundation
import WinSDK

public enum WindowsPrograms {
    public enum Kind: Equatable {
        case program
        case batch
        case powerShell
        case python
        case windowsScript
        case shell
        case shebang([String])
    }

    public struct Invocation: Equatable {
        public var application: String
        public var commandLine: String
    }

    public static func find(_ program: String, path: String?, directory: URL? = nil, expandingTilde: Bool = false) -> URL? {
        guard !program.isEmpty, !program.contains("\0") else { return nil }
        let extensions = executableExtensions()
        if program.contains(where: CorePaths.isSeparator) || hasDrive(program) {
            var text = program
            if expandingTilde, text == "~" || text.hasPrefix("~/") || text.hasPrefix(#"~\"#) {
                text = CorePaths.home.path + text.dropFirst()
            }
            let rooted = CorePaths.isAbsolute(text) || hasDrive(text) || text.first.map(CorePaths.isSeparator) == true
            guard let directory, !rooted else { return runnable(URL(fileURLWithPath: text), extensions) }
            return runnable(directory.appendingPathComponent(text), extensions)
        }
        func named(_ name: String, in folders: [String]) -> URL? {
            folders.lazy.compactMap {
                runnable(URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent(name), extensions)
            }.first
        }
        let all = folders(inPath: path)
        guard ["python", "python3"].contains(program.lowercased()) else { return named(program, in: all) }
        let installed = all.filter { !isStoreAliases($0) }
        return named(program, in: installed) ?? named("python", in: installed) ?? named("py", in: all) ?? pythonLauncher()
            ?? named(program, in: all)
    }

    private static func isStoreAliases(_ folder: String) -> Bool {
        folder.replacingOccurrences(of: "\\", with: "/").lowercased().contains("/microsoft/windowsapps")
    }

    private static func pythonLauncher() -> URL? {
        let root = variable("SystemRoot", in: ProcessInfo.processInfo.environment) ?? #"C:\Windows"#
        let local = variable("LOCALAPPDATA", in: ProcessInfo.processInfo.environment)
        let places =
            [URL(fileURLWithPath: root).appendingPathComponent("py.exe")]
            + (local.map { [URL(fileURLWithPath: $0).appendingPathComponent("Programs/Python/Launcher/py.exe")] } ?? [])
        return places.first { kind(of: $0) == .program }
    }

    static func folders(inPath path: String?) -> [String] {
        var folders: [String] = []
        for entry in (path ?? "").split(separator: ";") {
            var part = ""
            for character in entry where character != "\"" {
                if character == ":", !isDrivePrefix(part) {
                    folders.append(part)
                    part = ""
                } else {
                    part.append(character)
                }
            }
            folders.append(part)
        }
        return folders.filter(isFullyQualified)
    }

    static func isFullyQualified(_ folder: String) -> Bool {
        let start = Array(folder.prefix(3))
        guard start.count == 3 else { return false }
        if start[0].isASCII, start[0].isLetter, start[1] == ":", CorePaths.isSeparator(start[2]) { return true }
        return CorePaths.isSeparator(start[0]) && CorePaths.isSeparator(start[1]) && !CorePaths.isSeparator(start[2])
    }

    static func executableExtensions(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> [String] {
        let text = variable("PATHEXT", in: environment) ?? ".COM;.EXE;.BAT;.CMD"
        return text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { $0.count > 1 && $0.hasPrefix(".") }
    }

    public static func variable(_ name: String, in environment: [String: String]) -> String? {
        environment[name] ?? environment.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    private static func runnable(_ url: URL, _ extensions: [String]) -> URL? {
        let known = ["exe", "com", "bat", "cmd", "ps1", "py", "pyw", "sh"] + extensions.map { String($0.dropFirst()) }
        let hasExtension = known.contains(url.pathExtension.lowercased())
        if hasExtension, kind(of: url) != nil { return url }
        let folder = url.deletingLastPathComponent(), name = url.lastPathComponent
        for suffix in extensions {
            let candidate = folder.appendingPathComponent(name + suffix)
            if kind(of: candidate) != nil { return candidate }
        }
        return !hasExtension && kind(of: url) != nil ? url : nil
    }

    private static func hasDrive(_ text: String) -> Bool {
        let start = Array(text.prefix(2))
        return start.count == 2 && start[0].isASCII && start[0].isLetter && start[1] == ":"
    }

    private static func isDrivePrefix(_ part: String) -> Bool {
        var letters = Substring(part)
        if part.hasPrefix(#"\\?\"#) || part.hasPrefix(#"\\.\"#) { letters = letters.dropFirst(4) }
        return letters.count == 1 && letters.first!.isASCII && letters.first!.isLetter
    }

    public static func kind(of url: URL) -> Kind? {
        guard !CorePaths.isDeviceName(Substring(url.lastPathComponent)) else { return nil }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue else { return nil }
        let suffix = url.pathExtension.lowercased()
        switch suffix {
        case "exe", "com": return .program
        case "bat", "cmd": return .batch
        case "ps1": return .powerShell
        case "py", "pyw": return .python
        default: break
        }
        let head = Self.head(of: url)
        if let words = shebang(head) { return .shebang(words) }
        switch suffix {
        case "vbs", "vbe", "js", "jse", "wsf", "wsh": return .windowsScript
        case "sh": return .shell
        default: return head.starts(with: [0x4D, 0x5A]) ? .program : nil
        }
    }

    static func shebang(_ head: Data) -> [String]? {
        var line = String(decoding: head.prefix { $0 != 0x0A && $0 != 0x0D }, as: UTF8.self)
        if line.hasPrefix("\u{FEFF}") { line.removeFirst() }
        guard line.hasPrefix("#!") else { return nil }
        let words = line.dropFirst(2).split(whereSeparator: \.isWhitespace).map(String.init)
        return words.isEmpty ? nil : words
    }

    private static func head(of url: URL) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 512)) ?? Data()
    }

    public static func invocation(of file: URL, arguments: [String], environment: [String: String]?) throws -> Invocation {
        guard let kind = kind(of: file) else { throw WindowsLaunchError.notRunnable(file.path) }
        let path = windowsPath(file)
        switch kind {
        case .program:
            return try standard([path] + arguments)
        case .batch:
            return Invocation(
                application: systemProgram("cmd.exe"), commandLine: try WindowsCommandLine.batch(script: path, arguments: arguments))
        case .powerShell:
            return try standard(try powerShell(path, file: file, core: false, environment: environment) + arguments)
        case .python:
            return try standard(try python(file, words: [], environment: environment) + arguments)
        case .windowsScript:
            guard !arguments.contains(where: { $0.hasPrefix("//") }) else {
                throw WindowsLaunchError.invalidArgument(
                    "an argument starting with // to a Windows Script Host script (cscript's own options)")
            }
            return try standard([systemProgram("cscript.exe"), "//NoLogo", path] + arguments)
        case .shell:
            return try standard(try bash(file, words: [], environment: environment) + arguments)
        case let .shebang(words):
            return try standard(try interpreted(file, words: words, environment: environment) + arguments)
        }
    }

    private static func standard(_ argv: [String]) throws -> Invocation {
        Invocation(application: argv[0], commandLine: try WindowsCommandLine.make(argv))
    }

    private static func interpreted(_ file: URL, words: [String], environment: [String: String]?) throws -> [String] {
        var words = words
        var name = programName(words[0])
        if name == "env" {
            words.removeFirst()
            while let first = words.first, first.hasPrefix("-") || first.contains("=") { words.removeFirst() }
            guard let first = words.first else { throw WindowsLaunchError.notRunnable(file.path) }
            name = programName(first)
        }
        let options = Array(words.dropFirst())
        switch name {
        case "sh", "bash", "dash", "ksh":
            return try bash(file, words: options, environment: environment)
        case _ where name.hasPrefix("python"):
            return try python(file, words: options, environment: environment)
        case "pwsh", "powershell":
            guard file.pathExtension.lowercased() == "ps1" else { throw WindowsLaunchError.notRunnable(file.path) }
            return try powerShell(windowsPath(file), file: file, core: name == "pwsh", environment: environment)
        default:
            if let program = onPath(name, environment: environment) ?? gitTool(name, environment: environment) {
                return [windowsPath(program)] + options + [windowsPath(file)]
            }
            if file.pathExtension.lowercased() == "sh" { return try bash(file, words: [], environment: environment) }
            throw WindowsLaunchError.interpreterNotFound(script: file.lastPathComponent, interpreter: name)
        }
    }

    private static func bash(_ file: URL, words: [String], environment: [String: String]?) throws -> [String] {
        guard let bash = gitBash(environment) else {
            throw WindowsLaunchError.interpreterNotFound(script: file.lastPathComponent, interpreter: "Git Bash")
        }
        return [windowsPath(bash)] + words + [windowsPath(file).replacingOccurrences(of: "\\", with: "/")]
    }

    private static func python(_ file: URL, words: [String], environment: [String: String]?) throws -> [String] {
        if let py = onPath("py", environment: environment) ?? pythonLauncher() {
            return [windowsPath(py), windowsPath(file)]
        }
        guard let python = onPath("python", environment: environment) ?? onPath("python3", environment: environment) else {
            throw WindowsLaunchError.interpreterNotFound(script: file.lastPathComponent, interpreter: "Python")
        }
        return [windowsPath(python)] + words + [windowsPath(file)]
    }

    private static func powerShell(_ path: String, file: URL, core: Bool, environment: [String: String]?) throws -> [String] {
        let pwsh = core ? onPath("pwsh", environment: environment).map(windowsPath) : nil
        let shell = pwsh ?? systemProgram(#"WindowsPowerShell\v1.0\powershell.exe"#)
        return [shell, "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", path]
    }

    static func gitBash(_ environment: [String: String]?) -> URL? {
        if let root = gitRoot(environment) { return root.appendingPathComponent("bin/bash.exe") }
        let system = URL(fileURLWithPath: systemProgram(""), isDirectory: true).standardizedFileURL.path.lowercased()
        for path in searchPaths(environment) {
            for folder in folders(inPath: path) {
                let place = URL(fileURLWithPath: folder, isDirectory: true).standardizedFileURL
                let bash = place.appendingPathComponent("bash.exe")
                let lowercased = place.path.lowercased()
                guard !lowercased.hasPrefix(system), !lowercased.contains("/microsoft/windowsapps"), kind(of: bash) == .program else {
                    continue
                }
                return bash
            }
        }
        return nil
    }

    static func gitRoot(_ environment: [String: String]?) -> URL? {
        var roots: [URL] = []
        for path in searchPaths(environment) {
            guard
                let git = folders(inPath: path).lazy
                    .map({ URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent("git.exe") })
                    .first(where: { kind(of: $0) == .program })
            else { continue }
            var folder = git.deletingLastPathComponent()
            for _ in 0..<2 {
                folder = folder.deletingLastPathComponent()
                roots.append(folder)
            }
        }
        let own = ProcessInfo.processInfo.environment
        for variable in ["ProgramW6432", "ProgramFiles", "ProgramFiles(x86)"] {
            if let folder = Self.variable(variable, in: own) {
                roots.append(URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("Git"))
            }
        }
        if let local = variable("LOCALAPPDATA", in: own) {
            roots.append(URL(fileURLWithPath: local, isDirectory: true).appendingPathComponent("Programs/Git"))
        }
        return roots.first { kind(of: $0.appendingPathComponent("bin/bash.exe")) == .program }
    }

    private static func gitTool(_ name: String, environment: [String: String]?) -> URL? {
        guard let root = gitRoot(environment) else { return nil }
        let tool = root.appendingPathComponent("usr/bin/\(name).exe")
        return kind(of: tool) == .program ? tool : nil
    }

    private static func onPath(_ name: String, environment: [String: String]?) -> URL? {
        for path in searchPaths(environment) {
            if let found = find(name, path: path), kind(of: found) == .program { return found }
        }
        return nil
    }

    private static func searchPaths(_ environment: [String: String]?) -> [String] {
        let own = variable("PATH", in: ProcessInfo.processInfo.environment)
        return [environment.flatMap { variable("PATH", in: $0) }, own].compactMap { $0 }
    }

    private static func programName(_ word: String) -> String {
        var name = String(word.split(whereSeparator: CorePaths.isSeparator).last ?? Substring(word)).lowercased()
        if name.hasSuffix(".exe") { name.removeLast(4) }
        return name
    }

    static func systemProgram(_ name: String) -> String {
        var buffer = [WCHAR](repeating: 0, count: Int(MAX_PATH) + 1)
        let count = Int(GetSystemDirectoryW(&buffer, DWORD(buffer.count)))
        let folder =
            count > 0 && count < buffer.count
            ? String(decoding: buffer[..<count], as: UTF16.self)
            : (variable("SystemRoot", in: ProcessInfo.processInfo.environment) ?? #"C:\Windows"#) + #"\System32"#
        return name.isEmpty ? folder : folder + #"\"# + name
    }

    static func windowsPath(_ url: URL) -> String {
        url.withUnsafeFileSystemRepresentation { String(cString: $0!) }
    }
}

public enum WindowsLaunchError: Error, LocalizedError, Equatable {
    case notRunnable(String)
    case interpreterNotFound(script: String, interpreter: String)
    case invalidArgument(String)
    case system(String, UInt32)

    public var errorDescription: String? {
        switch self {
        case let .notRunnable(path): return "\((path as NSString).lastPathComponent) isn't a program or a script Windows can run"
        case let .interpreterNotFound(script, interpreter): return "\(script) needs \(interpreter), which isn't installed"
        case let .invalidArgument(reason): return "Can't start the program: \(reason)"
        case let .system(call, code): return "Can't start the program (\(call): error \(code))"
        }
    }
}
#endif
