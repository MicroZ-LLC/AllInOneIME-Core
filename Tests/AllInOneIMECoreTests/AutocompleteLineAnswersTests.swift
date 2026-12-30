import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AutocompleteLineAnswersTests {
    static let link = "https://example.com/a"

    final class Shell {
        private let events = Locked<[SessionEvent]>(initialState: [])
        private(set) var ghost: String?
        private var heard = false
        private var before = ""
        private let line: AutocompleteLine

        init() {
            var config = Config.default
            config.uiLanguage = "en"
            config.autocompleteOnHere()
            let events = events, fixed = config
            line = AutocompleteLine(
                store: AutocompleteStore(), converter: CloudModel { _ in "" }.converter { fixed }, loadSettings: { fixed },
                inlineAnswerPlace: { .init(timeZone: .gmt, region: "CN") },
                adjust: {
                    $0.accountMail = { "li@example.com" }
                    $0.currencyRates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
                    $0.clipboardHistory = ClipboardHistoryServices(state: { .recording }, items: {
                        [ClipboardHistoryItem(text: AutocompleteLineAnswersTests.link, copiedAt: Platform.current.clock.now)]
                    })
                },
                deliver: { event in events.withLock { $0.append(event) } })
        }

        deinit { line.close() }

        private var field: AutocompleteLine.Field {
            let caret = before.utf16.count
            return .init(before: before, after: "", selection: caret..<caret)
        }

        func focus() -> Bool {
            (before, heard) = ("", false)
            take(line.focus(FieldInfo(app: "win:notepad.exe"), keepsNothing: false))
            return settles { heard }
        }

        func type(_ text: String) {
            #expect(focus(), "the sign-in is looked up")
            for character in text {
                let key = KeyEvent(keyCode: 0, characters: String(character))
                take(line.key(key, in: field).actions)
                before.append(character)
                take(line.typed(key, handled: false, inserted: String(character), composing: false))
            }
        }

        func settles(_ condition: () -> Bool) -> Bool {
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                let arrived = events.withLock { events in
                    defer { events = [] }
                    return events
                }
                heard = heard || !arrived.isEmpty
                for event in arrived { take(line.received(event)) }
                if condition() { return true }
                Thread.sleep(forTimeInterval: 0.01)
            }
            return false
        }

        private func take(_ actions: [AutocompleteLine.Action]) {
            for action in actions {
                switch action {
                case let .show(text): ghost = text
                case .hide: ghost = nil
                case let .read(id): take(line.read(field, id: id))
                default: break
                }
            }
        }
    }

    @Test func aShellGivesTheEmailTheLinkAndTheRates() async {
        await withInterfaceLanguage("en") {
            let shell = Shell()
            shell.type("my email is")
            #expect(shell.ghost == " li@example.com")
            shell.type("link:")
            #expect(shell.ghost == " " + Self.link)
            shell.type("300 USD")
            #expect(shell.settles { shell.ghost == " (≈ ¥2,100)" }, "\(shell.ghost ?? "nothing")")
        }
    }
}
