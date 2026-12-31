import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct TypedPinyinTests {
    private func found(_ text: String, before: String = "", backspaces: Int = 0) -> String? {
        var typed = TypedPinyin()
        typed.typed(text)
        for _ in 0..<backspaces { typed.backspace() }
        return typed.standing(in: before + text.dropLast(backspaces))?.pinyin { PinyinSelection.isEnglish($0, dictionary: nil) }
    }

    @Test(arguments: ["womingtiandao", "womingtiandao ", "wo mingtian dao", "women mingtian dao", "women mingtian dao ", "xi'an hen hao",
                      "zhangwei mingtian qu", "wo men qu chi fan", "he ta shuo yixia", "kankan zhege", "wo de erzi", "wodeerzi", "woesile"])
    func pinyinFromTheStart(text: String) {
        #expect(found(text) == text)
    }

    @Test(arguments: [("duibuqi wo wangle", true), ("wangle", false), ("mingtian wangle database", false)])
    func anEnglishWordAmongPinyin(text: String, whole: Bool) {
        var typed = TypedPinyin()
        typed.typed(text)
        let read = typed.standing(in: text)?.pinyin { $0 == "wangle" || PinyinSelection.isEnglish($0, dictionary: nil) }
        #expect((read == text) == whole)
    }

    @Test(arguments: [
        ("thanks womingtiandao", "womingtiandao"), ("ok, womingtiandao", "womingtiandao"), ("release womingtiandao", "womingtiandao"),
        ("I am in the office womingtiandao ", "womingtiandao "), ("Hi. xiexie ni bangwo", "xiexie ni bangwo"),
    ])
    func pinyinAfterEnglish(text: String, letters: String) {
        #expect(found(text) == letters)
    }

    @Test(arguments: ["", "nihao", "haode", "women", "language", "database release", "he can name", "you can change the name",
                      "Womingtiandao", "Wang Lei", "WOMINGTIANDAO", "womingtiand", "womingtiandao1", "womingtiandao.",
                      "foo.womingtiandao", "@womingtiandao", "wo_mingtiandao", "womingtiandao  ", "xiaoming can you",
                      "make a change", "ask xiaomi", "hahaha", "ha ha ha", "hehehehe", "la la la", "hee hee", "wooo", "he can use wo",
                      "liquorice", "realone", "xiaomi database release"])
    func notOffered(text: String) {
        #expect(found(text) == nil, "\(text)")
    }

    @Test func whatIsBeforeTheCaretDecides() {
        #expect(found("womingtiandao", before: "a") == nil)
        #expect(found("womingtiandao", before: "你") == "womingtiandao")
        #expect(found("womingtiandao", before: " ") == "womingtiandao")
        #expect(found("women mingtian dao", before: "\n") == "women mingtian dao")
        #expect(found("women mingtian dao", before: "x ") == "mingtian dao")
    }

    @Test func theFieldHasTheLettersBeforeItsCaret() {
        var typed = TypedPinyin()
        typed.typed("wo mingtian dao ")
        #expect(typed.standing(in: "Hi wo mingtian dao\u{A0}") != nil)
        #expect(typed.standing(in: "Wo mingtian dao ") != nil, "the system capitalized the sentence")
        #expect(typed.standing(in: "Hi wo mingtian da") == nil)
        #expect(typed.standing(in: "") == nil)
        #expect(typed.standing(in: "Hiwo mingtian dao ") == nil)
    }

    @Test func backspaceAndMoving() {
        #expect(found("womingtiandaoo", backspaces: 1) == "womingtiandao")
        #expect(found("womingtiandao", backspaces: 20) == nil)
        var typed = TypedPinyin()
        typed.typed("womingtiandao")
        typed.moved()
        #expect(typed == TypedPinyin())
    }

    @Test func aLongRunIsGivenUp() {
        #expect(found(String(repeating: "wo", count: 60)) == nil)
    }
}
