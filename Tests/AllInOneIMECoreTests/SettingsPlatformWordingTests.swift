import Foundation
import Testing
@testable import AllInOneIMECore

extension SettingsServiceTests {
    static func wordingConfig(_ language: String, actionKey: String = "enter") -> String {
        #"{"uiLanguage": "\#(language)", "inputLanguages": ["en", "zh"], "actionKey": "\#(actionKey)", "#
            + #""customCommands": [{"name": "py", "type": "run", "argv": ["python3", "-c", "{input}"]}]}"#
    }

    func wordingDocument(_ platform: SettingsPlatform, _ text: String) throws -> String {
        let (service, url) = try service(text, platform: platform)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(service.document()), as: UTF8.self)
    }

    static let macOnlyWords = ["⏎", "⌥", "⌘", "⌃", "your Mac", "this Mac", "zsh", "~/", "keychain", "in Terminal", "Return",
                          "Mac 上", "钥匙串", "⏎ 回车"]

    @Test func windowsDocumentNamesWindowsKeysAndPlaces() async throws {
        for language in ["en", "zh-Hans", "fr", "ja", "de", "es", "ko", "pt-BR", "zh-Hant"] {
            for key in ["enter", "space", "optionTap"] {
                let windows = try await withInterfaceLanguage(language) { try wordingDocument(.windows, Self.wordingConfig(language, actionKey: key)) }
                    .replacingOccurrences(of: #""id":"[^"]*""#, with: "", options: .regularExpression)
                for mac in Self.macOnlyWords where language == "en" || mac.unicodeScalars.contains(where: { !$0.isASCII }) || mac == "zsh"
                    || mac == "~/" {
                    #expect(!windows.contains(mac), "\(language), \(key): \(Self.found(mac, in: windows))")
                }
                #expect(windows.contains("cmd /c {input}") && windows.contains(#"%USERPROFILE%\\.config\\allinoneime\\extensions"#),
                        "\(language), \(key)")
                #expect(windows.contains("Enter"), "\(language), \(key)")
                #expect(windows.contains(#"%APPDATA%\\AllInOneIME\\jargon.txt"#), "\(language), \(key)")
                if let drive = windows.range(of: #"(?<![A-Za-z])[A-Za-z]:/"#, options: .regularExpression) {
                    Issue.record("\(language), \(key): \(Self.found(String(windows[drive]), in: windows))")
                }
            }
        }
        let english = try await withInterfaceLanguage("en") { try wordingDocument(.windows, Self.wordingConfig("en")) }
        for text in ["\"Enter\"", "Enter runs a command typed with @", "this PC", "Run in a terminal", "in a terminal window",
                     "write cmd /c {input}", "Enter inserts it"] {
            #expect(english.contains(text), "\(text)")
        }
    }

    @Test func windowsTraditionalChineseSaysATerminalWindow() throws {
        let data = try Data(contentsOf: InterfaceTextTests.root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try #require(catalog["strings"] as? [String: [String: Any]])
        func traditional(_ key: String) -> String {
            let zh = (entries[key]?["localizations"] as? [String: Any])?["zh-Hant"] as? [String: Any]
            return (zh?["stringUnit"] as? [String: Any])?["value"] as? String ?? ""
        }
        let windowsKeys = entries.keys.filter { key in
            (key.contains(" a terminal") || key.contains("terminal window") || key.contains("(bedrock and Enter"))
                && !key.hasPrefix("Now and then")
        }
        #expect(windowsKeys.count == 10, "\(windowsKeys.sorted())")
        for key in windowsKeys {
            #expect(traditional(key).contains("終端機視窗") && !traditional(key).contains("「終端機」"), "\(key): \(traditional(key))")
        }
        #expect(traditional("Run in a terminal") == "在終端機視窗執行")
        for key in ["Run in Terminal", "open %@ in Terminal", "Opened Claude Code in Terminal", "Running in Terminal"] {
            #expect(traditional(key).contains("「終端機」"), "\(key): \(traditional(key))")
        }
    }

    static func found(_ found: String, in text: String) -> String {
        guard let range = text.range(of: found) else { return found }
        let start = text.index(range.lowerBound, offsetBy: -80, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: 40, limitedBy: text.endIndex) ?? text.endIndex
        return "…" + text[start..<end] + "…"
    }

    @Test func theMacsDocumentIsAsItWas() async throws {
        let mac = try await withInterfaceLanguage("en") { try wordingDocument(.mac, Self.wordingConfig("en")) }
        for text in ["⏎ Return", "Return runs a command typed with @", "Programs run on your Mac", "Run in Terminal", "It opens in Terminal",
                     "write zsh -c {input}", "⏎ inserts it", "~/.config/allinoneime/extensions"] {
            #expect(mac.contains(text), "\(text)")
        }
        #expect(!mac.contains("%USERPROFILE%") && !mac.contains("cmd /c"))
    }

    @Test func theWindowsDocumentsPathsAreWindows() async throws {
        func document(_ platform: SettingsPlatform, _ text: String = "{}") async throws -> (SettingsDocument, URL) {
            let (service, url) = try service(text, platform: platform)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            return (await withInterfaceLanguage("en") { service.document() }, url)
        }
        let (windows, url) = try await document(.windows)
        #expect(windows.field("jargonFile")?.placeholder == #"%APPDATA%\AllInOneIME\jargon.txt"#)
        #expect(windows.field("configFile")?.value == .string(CorePaths.windowsWritten(url.path)))
        let (mac, macURL) = try await document(.mac)
        #expect(mac.field("jargonFile")?.placeholder == "~/.config/allinoneime/jargon.txt")
        #expect(mac.field("configFile")?.value == .string(macURL.path))
        let (broken, brokenURL) = try await document(.windows, "{ not JSON")
        let error = try #require(broken.loadError)
        #expect(error.contains(CorePaths.windowsWritten(brokenURL.path)), "\(error)")
        let (macBroken, macBrokenURL) = try await document(.mac, "{ not JSON")
        #expect(macBroken.loadError?.contains(macBrokenURL.path) == true, "\(macBroken.loadError ?? "")")
    }

    @Test func aPathAsWindowsWritesIt() {
        #expect(CorePaths.windowsWritten("C:/Users/Li Ming/AppData/Roaming/AllInOneIME/config.json")
                == #"C:\Users\Li Ming\AppData\Roaming\AllInOneIME\config.json"#)
        #expect(CorePaths.windowsWritten("//server/share/config.json") == #"\\server\share\config.json"#)
        #expect(CorePaths.windowsWritten(#"D:\Notes"#) == #"D:\Notes"#)
        #expect(CorePaths.windowsWritten("/tmp/x/config.json") == "/tmp/x/config.json")
        #expect(CorePaths.windowsWritten("~/.config/allinoneime/jargon.txt") == "~/.config/allinoneime/jargon.txt")
        let environment = ["AppData": #"C:\Users\Li Ming\AppData\Roaming"#]
        #expect(CorePaths.windowsExpanded(#"%APPDATA%\AllInOneIME\jargon.txt"#, environment: environment)
                == #"C:\Users\Li Ming\AppData\Roaming\AllInOneIME\jargon.txt"#)
        #expect(CorePaths.windowsExpanded(#"%NOSUCH%\x %"#, environment: environment) == #"%NOSUCH%\x %"#)
        #if os(Windows)
        var config = Config.default
        config.jargonFile = #"%APPDATA%\AllInOneIME\jargon.txt"#
        #expect(config.jargonURL.standardizedFileURL.path.lowercased() == JargonLibrary.defaultURL.standardizedFileURL.path.lowercased())
        #endif
        #if os(macOS)
        #expect(ExtensionStore.abbreviated(JargonLibrary.defaultURL.path) == "~/.config/allinoneime/jargon.txt")
        #endif
    }

    @Test func aFolderAsWindowsWritesIt() {
        #expect(ExtensionStore.windowsShown("~/.config/allinoneime/extensions") == #"%USERPROFILE%\.config\allinoneime\extensions"#)
        #expect(ExtensionStore.windowsShown("~") == "%USERPROFILE%")
        #expect(ExtensionStore.windowsShown(#"D:\Scripts"#) == #"D:\Scripts"#)
        let home = #"C:\Users\Li Ming"#
        let environment = ["USERPROFILE": home, "AppData": #"C:\Users\Li Ming\AppData\Roaming"#]
        func typed(_ path: String) -> String { ExtensionStore.typedOnWindows(path, home: home, environment: environment) }
        #expect(typed(#"%USERPROFILE%\.config\allinoneime\extensions"#) == ExtensionStore.defaultFolder)
        #expect(typed(#"%appdata%\AllInOneIME\scripts"#) == "~/AppData/Roaming/AllInOneIME/scripts", "a name in any case")
        #expect(typed(#"c:\users\li ming\Scripts"#) == "~/Scripts", "the home in any case")
        #expect(typed("C:/Users/Li Ming") == "~")
        #expect(typed(#"D:\Scripts"#) == #"D:\Scripts"#)
        #expect(typed(#"%NOSUCH%\x"#) == #"%NOSUCH%\x"#, "a name it lacks stays")
        #expect(typed(#"C:\Users\Li Mingo\x"#) == #"C:\Users\Li Mingo\x"#, "another folder that begins the same")
    }

    @Test func aFolderInTheHomeFolderIsKeptFromItAndRemovedHoweverItIsWritten() throws {
        let (service, url) = try service(#"{"extensionFolders": []}"#, platform: .windows)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let name = "aio-wording-\(UUID().uuidString)"
        let folder = (NSHomeDirectory() as NSString).appendingPathComponent(name)
        guard case .success = service.performNow(SettingsAction(field: "extensions.folders", name: "add", value: .string(folder))) else {
            Issue.record("not added")
            return
        }
        #expect(try Config.load(from: url).extensionFolders == ["~/" + name])
        let item = try #require(service.document().field("extensions.folders")?.items?.first)
        #expect(item.id == "~/" + name && item.title == #"%USERPROFILE%\"# + name)
        guard case .success = service.performNow(SettingsAction(field: "extensions.folders", name: "remove", item: folder)) else {
            Issue.record("not removed")
            return
        }
        #expect(try Config.load(from: url).extensionFolders.isEmpty)
    }

    @Test func theKeyStoreIsNamedForThePlatform() async {
        let windows = Platform(terms: .windows)
        let saved = await withInterfaceLanguage("en") { Platform.$override.withValue(windows) { SettingsStore.couldntSaveKey } }
        #expect(saved == "Couldn't save to the Credential Manager: ")
        let mac = await withInterfaceLanguage("en") { Platform.$override.withValue(Platform(terms: .mac)) { SettingsStore.couldntSaveKey } }
        #expect(mac == "Couldn't save to the keychain: ")
    }
}
