import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Issue58Tests {
    static let texts: [(text: String, words: [String])] = [
        ("\tmake test", ["make", "test"]),
        ("name\tvalue", ["name", "value"]),
        ("echo hi\u{1B}", ["echo", "hi"]),
        ("\u{03}sleep 1", ["sleep", "1"]),
        ("exit\u{04}", ["exit"]),
    ]

    private func host(items: [String] = [], terminal: Bool, pastes: Bool = false, config: Config = .default) -> FakeHost {
        var services = SessionServices(loadSettings: { config })
        services.pastesInTerminal = { pastes }
        let composer = Composer()
        composer.setInputMode(.english)
        let host = FakeHost(services: services, composer: composer)
        host.terminal = terminal
        host.clipboard = items.first.map { .text($0) } ?? .none
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboardHistory = items.enumerated().map { index, text in
            ClipboardHistoryItem(text: text, copiedAt: host.clipboardNow.addingTimeInterval(-Double(index + 1) * 60))
        }
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    private func commits(_ host: FakeHost, from: Int) -> [String] {
        host.outputs.dropFirst(from).compactMap { output -> String? in
            switch output {
            case let .commit(text), let .commitAfterKey(text), let .typeOut(text): return text
            default: return nil
            }
        }
    }

    private func shown(_ text: String) -> String { text.unicodeScalars.map { $0.escaped(asASCII: true) }.joined() }

    private func controls(_ text: String) -> [Unicode.Scalar] {
        text.unicodeScalars.filter { $0.properties.generalCategory == .control }
    }

    @Test func aClipboardRowWithATabOrAControlCharacterReachesATerminalWithoutIt() async throws {
        try await withInterfaceLanguage("en") {
            for (text, words) in Self.texts {
                let h = host(items: [text, "an older copy"], terminal: true)
                #expect(h.press(FakeHost.controlV))
                #expect(h.panel?.rows.first?.text.contains(words[0]) == true, "\(shown(text)): the row \(h.panel?.rows.map(\.text) ?? [])")
                let before = h.outputs.count
                h.press(FakeHost.enter)
                let put = commits(h, from: before).joined()
                #expect(!put.isEmpty, "\(shown(text)): nothing went in")
                #expect(controls(put).isEmpty, "\(shown(text)) went into the terminal as \(shown(put)): the shell gets its control characters")
                #expect(put.split(whereSeparator: \.isWhitespace).map(String.init) == words,
                        "\(shown(text)) went into the terminal as \(shown(put))")
                #expect(controls(h.document).isEmpty, "\(shown(text)): the terminal has \(shown(h.document))")
            }
        }
    }

    @Test func anOlderRowWithATabReachesATerminalWithoutIt() async throws {
        try await withInterfaceLanguage("en") {
            let h = host(items: ["git status", "\tmake test"], terminal: true)
            #expect(h.press(FakeHost.controlV))
            h.press(FakeHost.down)
            let before = h.outputs.count
            h.press(FakeHost.enter)
            let put = commits(h, from: before).joined()
            #expect(controls(put).isEmpty, "the Makefile line went into the terminal as \(shown(put))")
            #expect(put.split(whereSeparator: \.isWhitespace) == ["make", "test"], "\(shown(put))")
        }
    }

    @Test func aSnippetWithATabReachesATerminalWithoutIt() async throws {
        try await withInterfaceLanguage("en") {
            for (text, words) in [("name\tvalue", ["name", "value"]), ("\tmake test", ["make", "test"])] {
                var config = Config.default
                config.uiLanguage = "en"
                config.customCommands = [CustomCommand(name: "tsv", type: .snippet, text: text)]
                let h = host(terminal: true, config: config)
                h.composer.setInputMode(.english)
                let before = h.outputs.count
                h.press(FakeHost.at)
                h.type("tsv")
                h.press(FakeHost.enter)
                let put = commits(h, from: before).joined()
                #expect(!put.isEmpty, "@tsv (\(shown(text))): nothing went in")
                #expect(controls(put).isEmpty, "@tsv (\(shown(text))) went into the terminal as \(shown(put))")
                #expect(put.split(whereSeparator: \.isWhitespace).map(String.init) == words, "@tsv went in as \(shown(put))")
                #expect(controls(h.document).isEmpty, "@tsv: the terminal has \(shown(h.document))")
            }
        }
    }

    @Test func outsideATerminalATabGoesInAsCopied() async throws {
        try await withInterfaceLanguage("en") {
            let h = host(items: ["\tmake test"], terminal: false)
            #expect(h.press(FakeHost.controlV))
            let before = h.outputs.count
            h.press(FakeHost.enter)
            #expect(commits(h, from: before) == ["\tmake test"], "\(commits(h, from: before).map(shown))")

            var config = Config.default
            config.uiLanguage = "en"
            config.customCommands = [CustomCommand(name: "tsv", type: .snippet, text: "name\tvalue")]
            let s = host(terminal: false, config: config)
            s.composer.setInputMode(.english)
            s.press(FakeHost.at)
            s.type("tsv")
            s.press(FakeHost.enter)
            #expect(s.document == "name\tvalue", "\(shown(s.document))")
        }
    }
}
