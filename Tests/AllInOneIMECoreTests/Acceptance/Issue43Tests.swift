import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Issue43Tests {
    final class Settings: @unchecked Sendable {
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
        }
    }

    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    func host(_ history: [String] = [], clipboard: String? = nil, settings: Settings = Settings(), terminal: Bool = true,
              pastes: Bool = true) -> FakeHost {
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.pastesInTerminal = { pastes }
        let host = FakeHost(services: services)
        host.app = terminal ? "com.apple.Terminal" : "com.example.editor"
        host.terminal = terminal
        host.clipboardNow = Self.now
        host.clipboardHistory = history.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: Self.now - 300 - Double($0) * 60) }
        host.clipboard = (clipboard ?? history.first).map(ClipboardContent.text) ?? .none
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    func snippet(_ name: String, _ text: String) -> CustomCommand {
        var definition = CustomCommand(name: name, type: .snippet)
        definition.text = text
        return definition
    }

    func settings(_ snippets: [CustomCommand] = [], typeOut: Bool = false) -> Settings {
        let settings = Settings()
        settings.config.customCommands = snippets
        settings.config.typeOut = typeOut
        return settings
    }

    func run(_ name: String, in host: FakeHost) {
        host.composer.setInputMode(.english)
        host.press(FakeHost.at)
        host.type(name)
        host.press(FakeHost.enter)
    }

    func hasCR(_ text: String) -> Bool { text.unicodeScalars.contains("\r") }

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    @Test func aBareCRFromClipboardHistoryGoesInAsAPasteInATerminal() async {
        await inEnglish {
            let host = host(["echo one\recho two"])
            host.press(FakeHost.controlV)
            host.press(FakeHost.enter)
            #expect(host.document == "echo one\necho two", "\(host.document.debugDescription)")
            #expect(!hasCR(host.document), "no CR reaches the shell: \(host.document.debugDescription)")
        }
    }

    @Test func aCRLFFromClipboardHistoryGoesInAsAPasteInATerminal() async {
        await inEnglish {
            let host = host(["echo one\r\necho two"])
            host.press(FakeHost.controlV)
            host.press(FakeHost.enter)
            #expect(host.document == "echo one\necho two", "\(host.document.debugDescription)")
            #expect(!hasCR(host.document), "no CR reaches the shell: \(host.document.debugDescription)")
        }
    }

    @Test func severalEntriesWithABareCRGoInAsOnePasteInATerminal() async {
        await inEnglish {
            let host = host(["echo three", "echo one\recho two"])
            host.press(FakeHost.controlV)
            host.press(FakeHost.shiftDown)
            host.press(FakeHost.enter)
            #expect(host.document == "echo one\necho two\necho three", "\(host.document.debugDescription)")
            #expect(!hasCR(host.document), "no CR reaches the shell: \(host.document.debugDescription)")
        }
    }

    @Test func aBareCRElsewhereIsAsBefore() async {
        await inEnglish {
            let cannot = host(["echo one\recho two"], pastes: false)
            cannot.press(FakeHost.controlV)
            cannot.press(FakeHost.enter)
            #expect(cannot.document == "echo one echo two", "\(cannot.document.debugDescription)")
            let editor = host(["one\rtwo"], terminal: false)
            editor.press(FakeHost.controlV)
            editor.press(FakeHost.enter)
            #expect(editor.document == "one\rtwo", "\(editor.document.debugDescription)")
        }
    }

    @Test(arguments: [false, true])
    func aSnippetsClipboardWithABareCRGoesInAsAPasteInATerminal(_ typeOut: Bool) async {
        await inEnglish {
            let host = host(clipboard: "echo one\recho two", settings: settings([snippet("clip", "{clipboard}")], typeOut: typeOut))
            run("clip", in: host)
            #expect(host.document == "echo one\necho two", "\(host.document.debugDescription)")
            #expect(!hasCR(host.document), "no CR reaches the shell: \(host.document.debugDescription)")
            if typeOut { #expect(host.typedOut == ["echo one\necho two"], "\(host.typedOut.map(\.debugDescription))") }
        }
    }

    @Test(arguments: [false, true])
    func aSnippetWithABareCRGoesInAsAPasteInATerminal(_ typeOut: Bool) async {
        await inEnglish {
            let host = host(settings: settings([snippet("two", "echo one\recho two")], typeOut: typeOut))
            run("two", in: host)
            #expect(host.document == "echo one\necho two", "\(host.document.debugDescription)")
            #expect(!hasCR(host.document), "no CR reaches the shell: \(host.document.debugDescription)")
            if typeOut { #expect(host.typedOut == ["echo one\necho two"], "\(host.typedOut.map(\.debugDescription))") }
        }
    }
}
