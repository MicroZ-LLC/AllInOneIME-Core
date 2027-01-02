#if os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
import WinSDK
@testable import AllInOneIMECore

struct WindowsPlatformTests {
    final class Folder {
        let url = TestScratch.temporary("windows-platform-\(UUID().uuidString)", isDirectory: true)
        init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }

        @discardableResult
        func file(_ name: String, _ text: String) throws -> URL {
            let file = url.appendingPathComponent(name)
            try Data(text.utf8).write(to: file)
            return file
        }
    }

    func run(_ file: URL, _ arguments: [String] = [], environment: [String: String]? = nil, directory: URL? = nil) throws -> (String, Int32) {
        let output = Pipe()
        let process = try WindowsProcessLauncher().launch(LaunchSpec(executable: file, arguments: arguments, environment: environment,
                                                                     directory: directory, standardInput: .null,
                                                                     standardOutput: .pipe(output), standardError: .pipe(output)))
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n"), process.terminationStatus)
    }

    @Test func theUsersLanguagesAreWindowsOwn() {
        var count: ULONG = 0, size: ULONG = 0
        #expect(GetUserPreferredUILanguages(DWORD(MUI_LANGUAGE_NAME), &count, nil, &size))
        var buffer = [WCHAR](repeating: 0, count: Int(size))
        #expect(GetUserPreferredUILanguages(DWORD(MUI_LANGUAGE_NAME), &count, &buffer, &size))
        let windows = buffer.split(separator: 0).map { String(decoding: $0, as: UTF16.self) }
        #expect(!windows.isEmpty)
        #expect(WindowsUserLanguages().preferred == windows)
        #expect(Platform().userLanguages.preferred == windows)
        #expect(Config.fresh(preferring: windows) == Config.fresh)
    }

    @Test func commandLinesReadBackAsGiven() throws {
        let arguments = ["", "plain", "a b", "tab\there", #"a"b"#, #"a\"#, #"a\\"#, #"a\\"b"#, #"\""#, #"""#, #""""#, #"C:\Program Files\"#,
                         #"\\server\share\"#, "中文 空格", "trailing\\ \\", "%PATH%", "a&b|c<d>e^f"]
        let line = try WindowsCommandLine.make([#"C:\Program Files\tool.exe"#] + arguments)
        var count: Int32 = 0
        let parsed = line.withCString(encodedAs: UTF16.self) { CommandLineToArgvW($0, &count) }
        defer { LocalFree(parsed) }
        let read = (0..<Int(count)).map { String(decodingCString: parsed![$0]!, as: UTF16.self) }
        #expect(read == [#"C:\Program Files\tool.exe"#] + arguments)
        #expect(throws: WindowsLaunchError.self) { try WindowsCommandLine.make(["tool.exe", "a\0b"]) }
    }

    @Test func batchFilesRunNothingInTheirArguments() throws {
        let folder = try Folder()
        let script = try folder.file("args.bat", "@echo off\r\necho(%1\r\necho(%2\r\necho(%3\r\necho(%4\r\n")
        let (output, status) = try run(script, ["a&echo INJECTED", "%PATH%", "x|y>z", #"say "hi""#])
        let lines = output.split(separator: "\n").map(String.init)
        #expect(status == 0)
        #expect(lines == [#""a&echo INJECTED""#, #""%PATH%""#, #""x|y>z""#, #""say ""hi""""#], "\(output)")
        #expect(throws: WindowsLaunchError.self) { try run(script, ["one\ntwo"]) }
    }

    @Test func environmentAndDirectory() throws {
        let folder = try Folder()
        let script = try folder.file("where.bat", "@echo off\r\ncd\r\necho %ALLINONEIME_TEST%\r\necho %SystemRoot%\r\n")
        let (output, _) = try run(script, environment: ["ALLINONEIME_TEST": "given"], directory: folder.url)
        let lines = output.split(separator: "\n").map(String.init)
        #expect(lines.count == 3 && lines[1] == "given" && !lines[2].hasPrefix("%"), "\(output)")
        #expect(lines.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path } == folder.url.standardizedFileURL.path)
    }

    @Test func programsAreFoundAsWindowsFindsThem() throws {
        let folder = try Folder()
        let batch = try folder.file("planted.bat", "@echo planted\r\n")
        let script = try folder.file("tool.ps1", "Write-Output tool\r\n")
        try folder.file("notes.txt", "text")
        let path = #"C:\nowhere;"# + "\"" + WindowsPrograms.windowsPath(folder.url) + "\""
        #expect(WindowsPrograms.find("planted", path: path)?.standardizedFileURL == batch.standardizedFileURL)
        #expect(WindowsPrograms.find("PLANTED.BAT", path: path) != nil)
        #expect(WindowsPrograms.find("tool.ps1", path: path)?.standardizedFileURL == script.standardizedFileURL)
        #expect(WindowsPrograms.find("tool", path: path) == nil, "PATHEXT has no .ps1")
        #expect(WindowsPrograms.find("notes.txt", path: path) == nil)
        #expect(WindowsPrograms.find("planted", path: nil) == nil)
        #expect(WindowsPrograms.find(WindowsPrograms.windowsPath(batch), path: nil) != nil)
        #expect(WindowsPrograms.find(#".\planted.bat"#, path: nil, directory: folder.url) != nil)
        #expect(WindowsPrograms.folders(inPath: #"C:\a;;"C:\b c";C:/d:C:/e"#) == [#"C:\a"#, #"C:\b c"#, "C:/d", "C:/e"])
    }

    @Test func pythonIsTheInstalledOneNotTheStoresAlias() throws {
        let folder = try Folder()
        func add(_ name: String) throws -> String {
            let file = folder.url.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("MZ".utf8).write(to: file)
            return WindowsPrograms.windowsPath(file.deletingLastPathComponent())
        }
        let store = try add("Microsoft/WindowsApps/python3.exe"), installed = try add("Python313/python.exe")
        #expect(WindowsPrograms.find("python3", path: store + ";" + installed)?.lastPathComponent == "python.exe")
        #expect(WindowsPrograms.find("python3", path: store) != nil)
    }

    @Test func onlyFullyQualifiedPathFolders() throws {
        #expect(WindowsPrograms.folders(inPath: #".;bin;..\bin;C:bin;C:;\bin;/usr/bin;C:\a;C:/b;\\server\share\c;\\?\C:\d;"C:\e f";C:/g:/h"#)
                == [#"C:\a"#, "C:/b", #"\\server\share\c"#, #"\\?\C:\d"#, #"C:\e f"#, "C:/g"])
        let folder = try Folder()
        let bin = folder.url.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data("@echo planted\r\n".utf8).write(to: bin.appendingPathComponent("planted.bat"))
        let full = WindowsPrograms.windowsPath(bin)
        #expect(WindowsPrograms.find("planted", path: full) != nil)
        let rooted = String(full.dropFirst(2))
        #expect(WindowsPrograms.find("planted", path: rooted) == nil)
        #expect(WindowsPrograms.find("planted", path: rooted.replacingOccurrences(of: "\\", with: "/")) == nil)
    }

    @Test func devicesAndPercentPathsAreRefused() throws {
        let folder = try Folder()
        for name in ["NUL", "nul.exe", "CON.bat", "com1.cmd", "Aux.ps1", "conin$"] {
            #expect(WindowsPrograms.kind(of: folder.url.appendingPathComponent(name)) == nil, "\(name)")
        }
        #expect(WindowsPrograms.find("con", path: WindowsPrograms.windowsPath(folder.url)) == nil)
        let sub = folder.url.appendingPathComponent("100%PATH%", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let script = sub.appendingPathComponent("x.bat")
        try Data("@echo x\r\n".utf8).write(to: script)
        #expect(throws: WindowsLaunchError.self) { try run(script) }
        #expect(throws: WindowsLaunchError.self) { try WindowsCommandLine.batch(script: #"C:\Users\me\%TEMP%\x.bat"#, arguments: []) }
    }

    @Test func gitBashIsLookedForNearGitOnly() throws {
        let folder = try Folder()
        for name in ["Git/bin/bash.exe", "Git/mingw64/bin/git.exe", "Git/cmd/git.exe", "Git/a/b/c/git.exe"] {
            let file = folder.url.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("MZ".utf8).write(to: file)
        }
        let bash = folder.url.appendingPathComponent("Git/bin/bash.exe").standardizedFileURL.path
        func found(_ git: String) -> String? {
            let path = WindowsPrograms.windowsPath(folder.url.appendingPathComponent(git, isDirectory: true))
            return WindowsPrograms.gitBash(["PATH": path])?.standardizedFileURL.path
        }
        #expect(found("Git/cmd") == bash)
        #expect(found("Git/mingw64/bin") == bash)
        #expect(found("Git/a/b/c") != bash, "three folders up")
    }

    @Test func scriptsRunThroughTheirInterpreters() throws {
        let folder = try Folder()
        let arguments = ["a b", #"say "hi""#, ""]
        let ps1 = try folder.file("args.ps1", "Write-Output ($args -join '|')\r\n")
        #expect(try run(ps1, arguments).0.trimmingCharacters(in: .newlines) == #"a b|say "hi"|"#)
        if (try? WindowsPrograms.invocation(of: folder.file("probe.py", ""), arguments: [], environment: nil)) != nil {
            let py = try folder.file("args.py", "import sys\nprint('|'.join(sys.argv[1:]))\n")
            #expect(try run(py, arguments).0.trimmingCharacters(in: .newlines) == #"a b|say "hi"|"#)
        }
        if WindowsPrograms.gitBash(nil) != nil {
            let sh = try folder.file("args.sh", "printf '%s|' \"$@\"\n")
            let shebang = try folder.file("args", "#!/bin/sh\nprintf '%s|' \"$@\"\n")
            #expect(try run(sh, arguments).0 == #"a b|say "hi"||"#)
            #expect(try run(shebang, arguments).0 == #"a b|say "hi"||"#)
        }
        #expect(throws: WindowsLaunchError.self) { try run(folder.file("notes.txt", "text")) }
    }

    @Test(.enabled(if: WindowsPrograms.gitBash(nil) != nil, "no Git Bash"))
    func msysProgramsGetTheirArgumentsAsGiven() throws {
        let folder = try Folder()
        try folder.file("x", "read from the file\n")
        try folder.file("other.txt", "")
        let sh = try folder.file("args.sh", "printf '%s|' \"$@\"\n")
        let arguments = ["*", "~", "it's", "@x", "*.txt", "~/x", "o?her.txt", "[o]ther.txt", "{a,b}", "'quoted'", #"a\b"#]
        let (output, status) = try run(sh, arguments, directory: folder.url)
        #expect(status == 0)
        #expect(output == arguments.map { $0 + "|" }.joined())
        let line = try WindowsCommandLine.make(["tool.exe", "plain", "*"])
        #expect(line == #""tool.exe" "plain" "*""#)
    }

    @Test func windowsScriptsGetNoHostOptions() throws {
        let folder = try Folder()
        let vbs = try folder.file("args.vbs", "For Each a In WScript.Arguments\r\nWScript.Echo \"[\" & a & \"]\"\r\nNext\r\n")
        let (output, status) = try run(vbs, ["a b", "x//y", "/c", "*"])
        #expect(status == 0)
        #expect(output == "[a b]\n[x//y]\n[/c]\n[*]\n")
        #expect(throws: WindowsLaunchError.self) { try run(vbs, ["//E:jscript"]) }
        #expect(throws: WindowsLaunchError.self) { try run(vbs, ["a", "//T:1"]) }
    }

    @Test func batchFileExtensionsLoadAndRun() async throws {
        let folder = ScriptFolder()
        folder.add("t/extension.json", #"""
            {"schemaVersion": 1, "name": "t",
             "commands": [{"script": "hello.bat", "name": "hello"}, {"script": "other.CMD", "name": "other"}]}
            """#)
        folder.add("t/hello.bat", "@echo off\r\necho(%1\r\n")
        folder.add("t/other.CMD", "@echo other\r\n")
        let index = folder.load()
        #expect(index.skipped.isEmpty, "\(index.skipped)")
        #expect(index.commands.map(\.name) == ["hello", "other"])
        let hello = try #require(index.commands.first { $0.name == "hello" })
        var text = ""
        for try await update in CommandRunner.run(hello, arguments: ["it's & 100%"]) where update.isFinal { text = update.text }
        #expect(text.trimmingCharacters(in: .whitespacesAndNewlines) == #""it's & 100%""#)
        for name in ["hello.bat", "other.CMD"] {
            let file = folder.url.appendingPathComponent("t/\(name)")
            #expect(ScriptCommand.launch(for: file, firstLine: "@echo off", executable: false) == [file.path])
        }
    }

    @Test func stoppingEndsTheWholeTree() async throws {
        let folder = try Folder()
        try folder.file("late.bat", "@ping -n 3 127.0.0.1 >nul\r\n@echo late>\"%~dp0marker\"\r\n")
        let tree = try folder.file("tree.bat", "@start \"\" /b \"%~dp0late.bat\"\r\n@ping -n 30 127.0.0.1 >nul\r\n")
        let marker = folder.url.appendingPathComponent("marker")

        let alone = try WindowsProcessLauncher().launch(LaunchSpec(executable: tree, standardInput: .null, standardOutput: .null, standardError: .null))
        let deadline = Date().addingTimeInterval(15)
        while !FileManager.default.fileExists(atPath: marker.path), Date() < deadline { try await Task.sleep(for: .milliseconds(100)) }
        #expect(FileManager.default.fileExists(atPath: marker.path), "the child never wrote it: the test proves nothing")
        #expect(alone.kill())
        try await Self.ended(alone)
        try FileManager.default.removeItem(at: marker)

        let stopped = try WindowsProcessLauncher().launch(LaunchSpec(executable: tree, standardInput: .null, standardOutput: .null, standardError: .null))
        try await Task.sleep(for: .milliseconds(500))
        #expect(stopped.treeIsRunning)
        #expect(stopped.terminate())
        try await Self.ended(stopped)
        #expect(!stopped.treeIsRunning && !stopped.isRunning)
        try await Task.sleep(for: .seconds(3))
        #expect(!FileManager.default.fileExists(atPath: marker.path), "the child outlived the stop")
        #expect(!stopped.terminate() && !stopped.kill(), "nothing left to stop")
    }

    static func ended(_ process: any LaunchedProcess) async throws {
        let deadline = Date().addingTimeInterval(5)
        while process.treeIsRunning || process.isRunning, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test func endingIsReported() async throws {
        let folder = try Folder()
        let script = try folder.file("exit.bat", "@exit /b 7\r\n")
        let status = await withCheckedContinuation { continuation in
            do {
                _ = try WindowsProcessLauncher().launch(LaunchSpec(executable: script, standardInput: .null, standardOutput: .null,
                                                                   standardError: .null) { continuation.resume(returning: $0.terminationStatus) })
            } catch {
                continuation.resume(returning: -1)
            }
        }
        #expect(status == 7)
    }

    static let hasCredentialManager: Bool = {
        let store = APIKeys.Keychain.credentialManager(service: "AllInOneIME tests probe \(UUID().uuidString)",
                                                       folder: TestScratch.temporary(UUID().uuidString))
        guard store.write("probe", "probe", "", "", nil, nil) == .ok else { return false }
        _ = store.delete("probe")
        return true
    }()

    @Test(.enabled(if: hasCredentialManager, "no Credential Manager in this logon session (an SSH login with a key)"))
    func credentialManagerKeepsKeys() throws {
        let folder = try Folder()
        let service = "AllInOneIME tests \(UUID().uuidString)"
        let store = APIKeys.Keychain.credentialManager(service: service, folder: folder.url.appendingPathComponent("Secrets"))
        let account = "provider"
        defer { _ = store.delete(account) }

        #expect(store.attributes(account) == nil && store.read(account) == nil)
        #expect(store.kind == .legacy && store.accounts().isEmpty)
        #expect(try store.listedAccounts().isEmpty)
        let saved = Date(timeIntervalSince1970: 1_790_000_000.25)
        #expect(store.write(account, "sk-short-key-1234", "AllInOneIME: Test", "api.example.com", "1234", saved) == .ok)
        #expect(store.read(account) == "sk-short-key-1234")
        let first = try #require(store.attributes(account))
        #expect(first.comment == "api.example.com" && first.ending == "1234" && first.created != nil && first.modified != nil)
        #expect(first.label == "AllInOneIME: Test" && first.saved == saved && first.changed == saved)
        #expect(store.accounts() == [account])
        #expect(try store.listedAccounts() == [account])

        #expect(store.setComment(account, "other.example.com") == .ok)
        let second = try #require(store.attributes(account))
        #expect(second.comment == "other.example.com" && second.created == first.created && second.ending == "1234")
        #expect(store.read(account) == "sk-short-key-1234")

        let long = "sk-" + String(repeating: "abcdefghij", count: 400)
        #expect(store.write(account, long, "AllInOneIME: Test", "api.example.com", "ghij", nil) == .ok)
        #expect(store.read(account) == long)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.url.appendingPathComponent("Secrets").path)
        #expect(files.count == 1 && files[0].hasSuffix(".secret"))
        let sealed = try Data(contentsOf: folder.url.appendingPathComponent("Secrets/\(files[0])"))
        #expect(sealed.range(of: Data("abcdefghij".utf8)) == nil, "the key is in the file as it is")
        #expect(store.attributes(account)?.created == first.created)
        #expect(store.attributes(account)?.saved == saved, "a write without a save time keeps the one there")

        #expect(store.write(account, "sk-short-key-5678", "AllInOneIME: Test", "", "5678", saved.addingTimeInterval(60)) == .ok)
        #expect(store.attributes(account)?.saved == saved.addingTimeInterval(60))
        #expect(store.read(account) == "sk-short-key-5678")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.appendingPathComponent("Secrets").path).isEmpty)

        #expect(store.delete(account) == .ok)
        #expect(store.delete(account) == .notFound && store.setComment(account, "x") == .notFound)
        #expect(store.attributes(account) == nil && store.read(account) == nil && store.accounts().isEmpty)
        #expect(store.message(Int32(ERROR_NOT_FOUND))?.isEmpty == false)
    }

    @Test(.enabled(if: hasCredentialManager, "no Credential Manager in this logon session (an SSH login with a key)"))
    func secretFilesNoCredentialNamesAreRemoved() throws {
        let folder = try Folder()
        let secrets = folder.url.appendingPathComponent("Secrets", isDirectory: true)
        let store = APIKeys.Keychain.credentialManager(service: "AllInOneIME tests \(UUID().uuidString)", folder: secrets)
        defer { _ = store.delete("long"); _ = store.delete("short") }
        let long = "sk-" + String(repeating: "0123456789", count: 300)
        #expect(store.write("long", long, "AllInOneIME: Test", "", nil, nil) == .ok)
        let named = try #require(try FileManager.default.contentsOfDirectory(atPath: secrets.path).first)
        let hourAgo = Date().addingTimeInterval(-3600)
        let orphan = "\(UUID().uuidString).secret", young = "\(UUID().uuidString).secret"
        for (name, old) in [(orphan, true), (young, false), ("notes.txt", true), (named, true)] {
            let url = secrets.appendingPathComponent(name)
            if name != named { try Data("x".utf8).write(to: url) }
            if old { try FileManager.default.setAttributes([.modificationDate: hourAgo], ofItemAtPath: url.path) }
        }
        #expect(store.write("short", "sk-short-key", "AllInOneIME: Test", "", nil, nil) == .ok)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: secrets.path)) == [named, young, "notes.txt"])
        #expect(store.read("long") == long)
    }

    @Test func noCredentialManagerIsSaidPlainly() {
        let store = APIKeys.Keychain.credentialManager(service: "AllInOneIME tests \(UUID().uuidString)",
                                                       folder: TestScratch.temporary(UUID().uuidString))
        let message = store.message(Int32(ERROR_NO_SUCH_LOGON_SESSION)) ?? ""
        #expect(message.contains("Credential Manager") && message.contains("SSH"), "\(message)")
        if !Self.hasCredentialManager {
            #expect(store.write("probe", "probe", "", "", nil, nil) == .failed(Int32(ERROR_NO_SUCH_LOGON_SESSION)))
        }
    }

    @Test func credentialTextsAreCutBetweenCharacters() {
        let a = String(repeating: "a", count: 255)
        #expect(CredentialText.prefix(a + "中", utf8: 256) == a)
        #expect(CredentialText.prefix(a + "e\u{301}", utf8: 256) == a)
        #expect(CredentialText.prefix("中文标签", utf8: 7) == "中文")
        let b = String(repeating: "b", count: 254)
        #expect(CredentialText.prefix(b + "👍🏽", utf16: 255) == b)
        #expect(CredentialText.prefix(b + "x", utf16: 255) == b + "x")
        #expect(CredentialText.prefix("short", utf8: 256) == "short")
    }

    @Test func trashMovesToTheRecycleBin() throws {
        let folder = try Folder()
        let file = try folder.file("AllInOneIME-trash-test-\(UUID().uuidString).txt", "x")
        let sub = folder.url.appendingPathComponent("AllInOneIME-trash-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        try Data("y".utf8).write(to: sub.appendingPathComponent("inside.txt"))
        try SystemFileOps().trash(file)
        try SystemFileOps().trash(sub)
        #expect(!FileManager.default.fileExists(atPath: file.path) && !FileManager.default.fileExists(atPath: sub.path))
        #expect(throws: (any Error).self) { try SystemFileOps().trash(file) }
    }

    @Test func trashRefusesWhatTheRecycleBinWouldDelete() throws {
        let folder = try Folder()
        let file = try folder.file("AllInOneIME-trash-test-\(UUID().uuidString).txt", "x")
        let local = WindowsPrograms.windowsPath(file)
        guard local.dropFirst().hasPrefix(#":\"#) else { return }
        let shared = URL(fileURLWithPath: #"\\localhost\"# + local.prefix(1) + "$" + local.dropFirst(2))
        guard FileManager.default.fileExists(atPath: shared.path) else { return }
        #expect { try SystemFileOps().trash(shared) } throws: { ($0 as? CocoaError)?.code == .featureUnsupported }
        #expect(FileManager.default.fileExists(atPath: file.path), "deleted, not trashed")
    }
}
#endif
