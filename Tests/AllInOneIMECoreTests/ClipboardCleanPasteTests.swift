import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct PasteCleaningEdgeTests {
    @Test(arguments: [
        "src/**/*.ts and test/**/*.ts", "2**10 and 3**4", "\\*not italic\\*", "handlers[name](args)", "a[0](x, y)",
        "请看 https://a.com/?id=1。", "``` 没有配对\n# 原样",
    ])
    func leftAlone(_ text: String) {
        #expect(PasteCleaning.cleaned(text) == nil)
    }

    @Test(arguments: [
        ("**a**\r\n## b\r\n", "a\r\nb\r\n"),
        ("(see https://a.com/?utm_source=x) **ok**.", "(see https://a.com/) ok."),
        ("**https://a.com/?utm_source=x**", "https://a.com/"),
        ("看 https://a.com/?utm_source=x，然后", "看 https://a.com/，然后"),
        ("[https://a.com/?fbclid=1](https://a.com/?fbclid=1)", "https://a.com/"),
        ("## 标题 ##", "标题"),
    ])
    func cleanedTo(_ input: String, _ output: String) {
        #expect(PasteCleaning.cleaned(input)?.text == output)
    }

    @Test func manyUnpairedMarksStayQuick() {
        let text = String(repeating: "a *b [c `d ", count: 5_000)
        let time = ContinuousClock().measure { _ = PasteCleaning.cleaned(text) }
        #expect(time < .seconds(2), "\(time)")
    }
}

@Suite struct ClipboardCleanWordsTests {
    @Test(arguments: ["%@ remove formatting", "%@ remove tracking", "%@ show original", "Text without formatting",
                      "Link without tracking", "Original"])
    func everyLanguageHasTheWords(_ key: String) throws {
        let catalog = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Localizable.xcstrings")
        let tables = try StringCatalog.tables(from: Data(contentsOf: catalog))
        for language in StringCatalogCheck.languages where language != "en" && language != "zh-Hans" {
            #expect(tables[language]?[key]?.isEmpty == false, "\(language): \(key)")
        }
    }
}

@Suite(.serialized, MacTerms())
struct ClipboardCleanReleaseTests {
    private func change(down: Bool, at time: Double) -> ModifierChange {
        ModifierChange(key: .modifier(.option, .left),
                       modifiers: down ? [.option, Modifiers.side(.left, of: .option)] : [], timestamp: time)
    }

    private func opened() -> FakeHost {
        let services = SessionServices(loadSettings: { .default })
        let composer = Composer()
        composer.setInputMode(.english)
        let host = FakeHost(services: services, composer: composer)
        host.clipboard = .text("**a**")
        host.keepClipboardHistory()
        host.focus()
        #expect(host.press(FakeHost.controlV))
        return host
    }

    @Test func theReleaseOfAPressTakenUnderThePanelIsTakenAfterItCloses() {
        let h = opened()
        #expect(h.modifiers(change(down: true, at: 1)))
        h.press(KeyEvent(keyCode: 0, characters: "å", charactersIgnoringModifiers: "a", modifiers: .option))
        #expect(h.panel == nil)
        #expect(h.modifiers(change(down: false, at: 1.1)))
    }

    @Test func withThePanelClosedOptionIsNotTaken() {
        let h = opened()
        h.press(FakeHost.escape)
        #expect(!h.modifiers(change(down: true, at: 1)))
        #expect(!h.modifiers(change(down: false, at: 1.1)))
    }
}
