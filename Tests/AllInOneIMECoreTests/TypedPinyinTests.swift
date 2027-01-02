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

    private func mixed(_ text: String, before: String = "") -> MixedPinyin? {
        var typed = TypedPinyin()
        typed.typed(before + text)
        return typed.standing(in: before + text)?.mixed { PinyinSelection.isEnglish($0, dictionary: nil) }
    }

    @Test(arguments: [
        ("women mingtian kai meeting", "[women mingtian kai] meeting"), ("women mingtian kai meeting ba", "[women mingtian kai] meeting [ba]"),
        ("wo yao fa email gei ta", "[wo yao fa] email [gei ta]"), ("zhege bug wo lai xiu", "[zhege] bug [wo lai xiu]"),
        ("womenmingtian kai meeting ", "[womenmingtian kai] meeting "), ("wo xiang he coffee", "[wo xiang he] coffee"),
        ("zhege API bu neng yong", "[zhege] API [bu neng yong]"), ("mingtian 3 dian kai meeting", "[mingtian] 3 [dian kai] meeting"),
        ("jintian de meeting quxiao le", "[jintian de] meeting [quxiao le]"), ("na ge demo zenme yang", "[na ge] demo [zenme yang]"),
        ("zhege database hen da", "[zhege] database [hen da]"), ("women team zuijin hen mang", "[women] team [zuijin hen mang]"),
        ("wo men company hen da", "[wo men] company [hen da]"), ("wo wangle fa email", "[wo wangle fa] email"),
        ("ba zhege file fa gei wo", "[ba zhege] file [fa gei wo]"), ("bang wo review yixia PR", "[bang wo] review [yixia] PR"),
    ])
    func englishStaysAmongPinyin(text: String, expected: String) {
        let found = mixed(text)
        #expect(found?.letters == text && found?.written { "[" + $0.joined(separator: " ") + "]" } == expected)
    }

    @Test func englishBeforeTheFirstPinyinIsOutside() {
        #expect(mixed("meeting women mingtian kai")?.letters == "women mingtian kai")
        #expect(mixed("deadline shi mingtian ma")?.letters == "shi mingtian ma")
    }

    @Test(arguments: [
        "we can go to the meeting", "can you come to xiaoming home", "can you ask zhangwei about mingming", "are you xiaoming",
        "please make a change and send it", "the database is down again", "xiaoming can you help", "women mingtian kaih", "the women are here with xiaoming",
        "long song fan pen release", "ask zhangwei to send lihua the report",
    ])
    func mostlyEnglishIsNotMixed(text: String) {
        #expect(mixed(text) == nil && mixed(text + " x") == nil, "\(text)")
    }

    @Test func aRunThatCannotBeConvertedWritesNothing() {
        #expect(mixed("women mingtian kai meeting ba")?.written { $0 == ["ba"] ? nil : "x" } == nil)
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

    @Test(arguments: [
        ("women mingtian kai meetinzhege bug wo lai xiu", "zhege bug wo lai xiu", "zhege bug wo lai xiu"),
        ("teh zhege bug wo lai xiu", "the zhege bug wo lai xiu", "zhege bug wo lai xiu"),
        ("women mingtain kai meeting ba", "Sure. Women mingtian kai meeting ba", "women mingtian kai meeting ba"),
        ("lai xiu", "ask Wang Lei lai xiu", "lai xiu"), ("womingtiandao", "你好womingtiandao", "womingtiandao"),
        ("womingtiandao ba", "elsewhere.iandao ba", "ba"), ("womingtiandao", "elsewhere", nil),
    ])
    func theFieldsOwnTextIsRead(text: String, field: String, letters: String?) {
        var typed = TypedPinyin()
        typed.typed(text)
        #expect(typed.standing(in: field)?.letters == letters)
    }

    @Test(arguments: [
        ("zhangwei he xiaoming ", "lai ba"), ("wo mingtian dao ", "ba"), ("ask zhangwei about mingming ", "haode ma"),
        ("> zhangwei shuo mingtian lai ", "xing"), ("On Monday Zhang Wei wrote: nihao women mingtian jian ", "hao"),
        ("https://example.com/wo/mingtian/dao ", "kan yixia"), ("let womingtiandao = nihaoma ", "dui ma"), ("womingtiandao ", "xiexie ni"),
    ])
    func whatWasInTheFieldBeforeIsNotTaken(there: String, text: String) {
        for earlier in ["", "women jintian kai meeting ", "please send the report "] {
            var typed = TypedPinyin()
            typed.typed(earlier + text)
            let standing = typed.standing(in: there + text)
            #expect(standing?.letters == text && standing?.before == .blank, "\(earlier)\(there)\(text)")
        }
    }

    @Test func aPastedWordEndsWhatIsTaken() {
        var typed = TypedPinyin()
        typed.typed("wo yao qing  lai kai meeting".replacingOccurrences(of: "  ", with: " "))
        #expect(typed.standing(in: "wo yao qing zhangwei lai kai meeting")?.letters == "lai kai meeting")
    }

    @Test func aWordCutOffWhereTheReadTextBeginsIsLeftOut() {
        var typed = TypedPinyin()
        typed.typed("meeting zhege bug wo lai xiu")
        #expect(typed.standing(in: "你好lai xiu", isAllOfIt: false)?.letters == "lai xiu")
        #expect(typed.standing(in: "ommen zhege bug wo lai xiu", isAllOfIt: false)?.letters == "zhege bug wo lai xiu")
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
