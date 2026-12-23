import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct MagicKeyPasteAnywhereTests {
    final class Settings: @unchecked Sendable {
        var config: Config
        init(trigger: String) {
            config = .default
            config.uiLanguage = "en"
            config.commandTrigger = trigger
            config.setOrder([Language.chinese, .english])
        }
    }

    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    func host(trigger: String, history: [String] = ["gamma", "beta"]) -> FakeHost {
        let settings = Settings(trigger: trigger)
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        host.clipboardNow = Self.now
        host.clipboardHistory = history.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: Self.now - 300 - Double($0) * 60) }
        host.clipboard = .text(history[0])
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    func key(_ trigger: String) -> KeyEvent {
        trigger == "@" ? FakeHost.at : KeyEvent(keyCode: 0, characters: trigger)
    }

    func reads(_ outputs: ArraySlice<SessionOutput>) -> [Int] {
        outputs.compactMap { if case let .readClipboard(id) = $0 { id } else { nil } }
    }

    func triggerAlonePlusControlVOpensHistory(_ trigger: String) async {
        await withInterfaceLanguage("en") {
            let host = host(trigger: trigger)
            host.press(key(trigger))
            #expect(host.composer.draft == trigger && host.document.isEmpty, "\(host.composer.draft) \(host.document.debugDescription)")
            let before = host.outputs.count
            #expect(host.press(FakeHost.controlV), "the paste key is taken after the lone \(trigger)")
            #expect(reads(host.outputs[before...]).count == 1 && reads(host.outputs[before...]).allSatisfy { $0 < 0 },
                    "\(Array(host.outputs[before...]))")
            #expect(host.panel?.rows.map(\.text) == ["gamma", "beta"], "\(host.panel?.rows.map(\.text) ?? [])")
            #expect(host.document.isEmpty, "nothing reaches the app: \(host.document.debugDescription)")
            #expect(host.composer.draft == trigger, "\(host.composer.draft)")
        }
    }

    func pickedTextLandsInTheRequest(_ trigger: String) async {
        await withInterfaceLanguage("en") {
            let host = host(trigger: trigger)
            host.press(key(trigger))
            host.press(FakeHost.controlV)
            host.press(FakeHost.enter)
            #expect(host.composer.draft == trigger + "gamma", "\(host.composer.draft.debugDescription)")
            #expect(host.document.isEmpty, "the picked text stays out of the app: \(host.document.debugDescription)")
            #expect(host.panel?.rows.map(\.text) != ["gamma", "beta"])
        }
    }

    @Test func atSignAloneThenControlVOpensClipboardHistoryInTheCommand() async { await triggerAlonePlusControlVOpensHistory("@") }

    @Test func tildeAloneThenControlVOpensClipboardHistoryInTheCommand() async { await triggerAlonePlusControlVOpensHistory("~") }

    @Test func atSignAloneThenControlVPickPutsTheTextAfterTheTrigger() async { await pickedTextLandsInTheRequest("@") }

    @Test func tildeAloneThenControlVPickPutsTheTextAfterTheTrigger() async { await pickedTextLandsInTheRequest("~") }

    @Test func controlTriggerWithTextTypedStillOpensClipboardHistoryInTheCommand() async {
        for trigger in ["@", "~"] {
            await withInterfaceLanguage("en") {
                let host = host(trigger: trigger)
                host.press(key(trigger))
                host.type("ab")
                let before = host.outputs.count
                #expect(host.press(FakeHost.controlV))
                #expect(reads(host.outputs[before...]).count == 1, "\(Array(host.outputs[before...]))")
                #expect(host.document.isEmpty, "\(host.document.debugDescription)")
                host.press(FakeHost.enter)
                #expect(host.composer.draft.hasPrefix(trigger) && host.composer.draft.hasSuffix("gamma"), "\(host.composer.draft.debugDescription)")
            }
        }
    }

    @Test func withoutAPanelControlVStillOpensTheHistoryOutsideACommand() async {
        await withInterfaceLanguage("en") {
            let host = host(trigger: "@")
            let before = host.outputs.count
            #expect(host.press(FakeHost.controlV))
            #expect(reads(host.outputs[before...]).count == 1, "\(Array(host.outputs[before...]))")
            #expect(host.panel?.rows.map(\.text) == ["gamma", "beta"] && host.composer.draft.isEmpty && host.document.isEmpty)
        }
    }
}
