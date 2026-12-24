import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TriggerPunctuationInsertedTests {
    typealias Rig = TriggerPunctuationAfterOwnCommitAcceptanceTests.Rig
    typealias Field = TriggerPunctuationAfterOwnCommitAcceptanceTests.Field
    typealias Base = TriggerPunctuationAcceptanceTests

    static let silent: [Field] = [.terminal, .unreadable, .caretOnly]

    @Test(arguments: silent)
    func afterASnippetsCaretMovedBackTheMagicKeyOpensTheList(field: Field) throws {
        let rig = Rig(field, trigger: "!")
        rig.world.config.customCommands = [CustomCommand(name: "sig", type: .snippet, text: "{cursor} —— 张三")]
        rig.magicKey()
        rig.type("sig")
        rig.press(FakeHost.enter)
        #expect(rig.document == " —— 张三" && rig.idle, "\(field): \(rig.state)")
        #expect(rig.host.outputs.contains(.moveCaret(back: 6, after: " —— 张三")), "\(field): \(rig.host.outputs.suffix(4))")
        rig.host.caretOffset = 0
        rig.magicKey()
        #expect(rig.listOpen && rig.document == " —— 张三", "\(field) |—— 张三 !: \(rig.state)")
    }

    @Test(arguments: silent)
    func afterASnippetWithoutACursorTheMagicKeyIsThePunctuation(field: Field) {
        let rig = Rig(field, trigger: "!")
        rig.world.config.customCommands = [CustomCommand(name: "sig", type: .snippet, text: "—— 张三")]
        rig.magicKey()
        rig.type("sig")
        rig.press(FakeHost.enter)
        #expect(rig.document == "—— 张三" && rig.idle, "\(field): \(rig.state)")
        rig.magicKey()
        #expect(rig.document == "—— 张三！" && rig.idle, "\(field) —— 张三!: \(rig.state)")
    }

    static func told(_ key: KeyEvent, in rig: Rig, selected: Range<Int>) -> FieldContext {
        let text = (rig.document as NSString).substring(with: NSRange(location: selected.lowerBound, length: selected.count))
        var told = FieldContext()
        while true {
            let missing = rig.host.session.fieldWants(for: key, given: told).subtracting(told.read)
            if missing.isEmpty { return told }
            told.read.formUnion(missing)
            if missing.contains(.selectedRange) { told.selectedRange = selected }
            if missing.contains(.selection) { told.selection = Composer.Selection(text: text, range: selected) }
            if missing.contains(.passwordField) { told.field = FieldInfo(app: rig.host.app) }
        }
    }

    @Test(arguments: Base.punctuationTriggers)
    func aSelectionWinsOverChineseTheInputMethodPutIn(trigger: String) {
        let rig = Rig(.unreadable, trigger: trigger)
        rig.pinyin("nihao")
        #expect(rig.document == "你好", "\(rig.state)")
        let key = Base.key(trigger)
        let told = Self.told(key, in: rig, selected: 0..<2)
        #expect(told.read.contains(.selectedRange), "where the selection is is read with the key: \(told.read)")
        rig.host.selection = 0..<2
        rig.host.press(key, with: told)
        #expect(rig.listOpen && rig.document == "你好", "你好 selected, \(trigger): \(rig.state)")
        #expect(rig.host.composer.selection?.text == "你好", "the command works on the selection: \(rig.state)")
    }

    @Test(arguments: Base.punctuationTriggers)
    func aSelectionToldWithTheKeyOpensTheList(trigger: String) {
        let rig = Rig(.unreadable, trigger: trigger)
        rig.pinyin("nihao")
        let told = FieldContext(read: [.secure, .selectedRange, .beforeCaret], selectedRange: 0..<2, beforeCaret: .unknown)
        rig.host.selection = 0..<2
        rig.host.press(Base.key(trigger), with: told)
        #expect(rig.listOpen && rig.document == "你好", "你好 selected, \(trigger): \(rig.state)")
    }

    @Test func noSelectionKeepsThePunctuation() {
        let rig = Rig(.unreadable, trigger: "!")
        rig.pinyin("nihao")
        let key = Base.key("!")
        let told = Self.told(key, in: rig, selected: 2..<2)
        rig.host.press(key, with: told)
        #expect(rig.document == "你好！" && rig.idle, "\(rig.state)")
    }

    @Test func aTerminalReadsNothingMoreForTheMagicKey() {
        let rig = Rig(.terminal, trigger: "!")
        rig.pinyin("nihao")
        let wants = rig.host.session.fieldWants(for: Base.key("!"), given: FieldContext(read: [.secure]))
        #expect(!wants.contains(.selectedRange) && !wants.contains(.beforeCaret), "\(wants)")
    }
}
