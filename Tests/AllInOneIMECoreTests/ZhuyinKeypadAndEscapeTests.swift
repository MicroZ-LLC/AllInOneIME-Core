import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(MacTerms())
struct ZhuyinKeypadAndEscapeTests {
    static let keypad: [String: UInt16] = ["1": 0x53, "2": 0x54, "5": 0x57, "0": 0x52, ".": 0x41]

    private func key(_ text: String) -> KeyEvent { KeyEvent(keyCode: Self.keypad[text] ?? 0x53, characters: text) }

    private func host() -> FakeHost { OneAtZhuyinFluencyTests().field(OneAtZhuyinFluencyTests.FluencyBopomofoEngine()) }

    @Test func withNothingComposedTheAppGetsTheKeypadsDigits() {
        let host = host()
        #expect(!host.press(key("5")) && !host.composer.engineState.isComposing)
    }

    @Test func afterAWordTheKeypadPutsTheWordInThenItsDigits() {
        let host = host()
        host.type("su3cl3")
        #expect(host.press(key("1")))
        #expect(host.document == "你好1" && !host.composer.engineState.isComposing, "\(host.document)")
    }

    @Test func theMainKeyboardsDigitsStillTypeBopomofo() {
        let host = host()
        host.type("5")
        #expect(host.composer.engineState.preedit == "ㄓ" && host.document.isEmpty)
    }

    @Test func afterTheMagicKeyTheKeypadTypesDigitsIntoTheLine() {
        let host = host()
        host.type("@su3cl3")
        for digit in ["1", "2", ".", "0"] { host.press(key(digit)) }
        #expect(host.composer.draft == "@你好12.0" && host.document.isEmpty, "\(host.composer.draft)")
    }

    @Test func escAfterTheMagicKeyLeavesTheWordsNotTheKeys() {
        for typed in ["@su3cl3", "@su3cl3 "] {
            let host = host()
            host.type(typed)
            host.press(FakeHost.escape)
            #expect(host.document == "@你好" && host.panel == nil, "\(typed): \(host.document)")
        }
    }
}
