import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct TranslateModeWaitingPanelTests {
    static let shiftEnter = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)

    static var chineseOutput: Config {
        var config = Config.default
        config.setOrder([OutputLanguage.chinese])
        return config
    }

    static let configs: [(name: String, config: Config)] = [("default", .default), ("outputLanguage zh", chineseOutput)]

    func presenter(_ config: Config, _ language: String) -> PanelPresenter {
        PanelPresenter(config: config, language: language)
    }

    func composer() -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.commands = Command.builtins
        _ = c.setTranslateMode(TranslateMode.Session(target: .english))
        return c
    }

    func translatingNihao() -> Composer {
        let c = composer()
        for ch in "nihao" { _ = c.handleKeyDown(k(String(ch))) }
        _ = c.handleKeyDown(spaceKey)
        #expect(c.draft == "你好")
        _ = c.handleKeyDown(enterKey)
        if case .translating = c.phase {} else { Issue.record("⏎ starts the translation: \(c.phase)") }
        return c
    }

    @Test(arguments: [0, 1])
    func statusSaysTranslatingInChinese(_ index: Int) {
        let (name, config) = Self.configs[index]
        #expect(config.outputLanguage == (index == 0 ? .english : .chinese))
        let model = presenter(config, "zh-Hans").model(for: translatingNihao())
        guard case let .loading(text) = model.status else {
            Issue.record("[\(name)] status should be loading, is \(model.status)"); return
        }
        #expect(text == "AI 翻译中…", "[\(name)] \(text)")
        #expect(!text.contains("润色"), "[\(name)] \(text)")
    }

    @Test(arguments: [0, 1])
    func statusSaysTranslatingInEnglish(_ index: Int) {
        let (name, config) = Self.configs[index]
        let model = presenter(config, "en").model(for: translatingNihao())
        guard case let .loading(text) = model.status else {
            Issue.record("[\(name)] status should be loading, is \(model.status)"); return
        }
        #expect(text == "Translating…", "[\(name)] \(text)")
        #expect(!text.contains("Polishing"), "[\(name)] \(text)")
    }

    @Test(arguments: [0, 1])
    func footerNamesEscAndShiftReturnInChinese(_ index: Int) {
        let (name, config) = Self.configs[index]
        let footer = presenter(config, "zh-Hans").model(for: translatingNihao()).footer
        #expect(footer.contains("Esc"), "[\(name)] \(footer)")
        #expect(footer.contains("⇧⏎"), "[\(name)] \(footer)")
        #expect(!footer.contains("0 原文"), "[\(name)] \(footer)")
        #expect(footer != "生成中… · 0 原文 · Esc 返回", "[\(name)] \(footer)")
    }

    @Test(arguments: [0, 1])
    func footerNamesEscAndShiftReturnInEnglish(_ index: Int) {
        let (name, config) = Self.configs[index]
        let footer = presenter(config, "en").model(for: translatingNihao()).footer
        #expect(footer.contains("Esc"), "[\(name)] \(footer)")
        #expect(footer.contains("⇧⏎"), "[\(name)] \(footer)")
        #expect(!footer.contains("0 original"), "[\(name)] \(footer)")
        #expect(footer != "Generating… · 0 original · Esc back", "[\(name)] \(footer)")
    }

    @Test func escStopsAndKeepsTheDraft() {
        let c = translatingNihao()
        let esc = c.handleKeyDown(escKey)
        #expect(esc.effects.contains(.cancelConversion) && commits(esc).isEmpty)
        #expect(c.phase == .drafting && c.draft == "你好")
    }

    @Test func shiftReturnInsertsTheDraftAsTyped() {
        let c = translatingNihao()
        let asTyped = c.handleKeyDown(Self.shiftEnter)
        #expect(commits(asTyped) == ["你好"])
    }
}
