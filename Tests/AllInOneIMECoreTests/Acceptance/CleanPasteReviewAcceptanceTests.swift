import Foundation
import Testing
@testable import AllInOneIMECore

struct CleanPasteReviewAcceptanceTests {
    private func shown(_ text: String) -> String { PasteCleaning.cleaned(text)?.text ?? text }

    @Test(arguments: [
        "https://a.com/?utm_source=x,https://b.com/",
        "https://a.com/?utm_source=x,123,foo",
        "https://a.com/?id=1&utm_source=x,https://b.com/?id=2&k=3",
        "https://a.com/?utm_source=x;https://b.com/",
        "https://a.com/?utm_source=x)and(more",
        "https://a.com/?fbclid=abc&utm_source=x,1",
        "https://a.com/?utm_source=x,y&id=1#part",
        "https://a.com/?gclid=a=b",
        "https://a.com/?utm_source=a/b",
        "https://a.com/?utm_source=a:b",
    ])
    func aTrackingValueWithOtherCharactersLeavesTheAddressAsItIs(_ text: String) {
        #expect(shown(text) == text)
        #expect(PasteCleaning.withoutTracking(text) == text)
    }

    @Test(arguments: [
        ("https://a.com/?id=3&utm_source=wx-home.page_1~a%20b+C", "https://a.com/?id=3"),
        ("https://a.com/?utm_source=x&fbclid=AbC-1_2", "https://a.com/"),
        ("https://a.com/?ids=1,2;3&utm_source=wx", "https://a.com/?ids=1,2;3"),
        ("https://a.com/?utm_source&id=1#top", "https://a.com/?id=1#top"),
        ("see https://a.com/?utm_source=x, then go", "see https://a.com/, then go"),
        ("(https://a.com/?utm_source=x) and more", "(https://a.com/) and more"),
        ("https://a.com/?utm_source=x https://b.com/", "https://a.com/ https://b.com/"),
        ("https://a.com/?utm_source=x,y https://b.com/?id=1&utm_source=z end",
         "https://a.com/?utm_source=x,y https://b.com/?id=1 end"),
        ("**x** https://a.com/?utm_source=x,https://b.com/", "x https://a.com/?utm_source=x,https://b.com/"),
    ])
    func ordinaryTrackingIsStillRemovedAndNothingAfterALinkIsLost(_ text: String, _ clean: String) {
        #expect(shown(text) == clean)
    }

    @Test func aLabelThatIsItsOwnTargetGivesTheAddressOnce() {
        let result = shown("[https://x.com/](https://x.com)")
        #expect(["https://x.com", "https://x.com/"].contains(result), "\(result)")
        let tail = shown("[https://x.com/](https://x.com) tail")
        #expect(["https://x.com tail", "https://x.com/ tail"].contains(tail), "\(tail)")
    }

    @Test(arguments: [
        ("[https://x.com?utm_source=a](https://y.com?b=1) tail", "https://x.com (https://y.com?b=1) tail"),
        ("[https://x.com](https://y.com)", "https://x.com (https://y.com)"),
        ("[see https://x.com](https://y.com) tail", "see https://x.com (https://y.com) tail"),
        ("[at https://x.com now](https://y.com/?utm_source=q)", "at https://x.com now (https://y.com/)"),
    ])
    func aLabelWithAnotherAddressKeepsItsTarget(_ text: String, _ clean: String) {
        #expect(shown(text) == clean)
    }

    @Test(arguments: [
        "[https://x.com](https://y.com)",
        "[see https://x.com](https://y.com)",
        "[a `b](https://x.com) c` d",
    ])
    func laterLinksOnTheLineAreStillCleaned(_ first: String) {
        let result = shown(first + " then [b](https://z.com/?utm_source=q) and https://w.com/?id=1&fbclid=2 end")
        #expect(result.hasSuffix(" then b (https://z.com/) and https://w.com/?id=1 end"), "\(result)")
    }

    @Test func aLinkClosedInsideACodeSpanIsLeftAsItIs() {
        let text = "[a `b](https://x.com) c` d"
        let result = shown(text)
        #expect([text, "[a b](https://x.com) c d"].contains(result), "\(result)")
    }

    @Test(arguments: [
        ("[doc](https://x.com) tail", "doc (https://x.com) tail"),
        ("[the `x` flag](https://x.com)", "the x flag (https://x.com)"),
        ("[`code`](https://x.com) and `more`", "code (https://x.com) and more"),
        ("[https://x.com](https://x.com) tail", "https://x.com tail"),
    ])
    func ordinaryMarkdownLinksAreStillCleaned(_ text: String, _ clean: String) {
        #expect(shown(text) == clean)
    }

    @Test(arguments: [
        "arr[0](a.b)",
        "x[1](2.5)",
        "call handlers[i](event.target) now",
        "table_[0](self.value)",
        "m[i][0](a.b)",
    ])
    func aCallThroughAnIndexStaysAsItIs(_ text: String) {
        #expect(shown(text) == text)
    }

    @Test(arguments: [
        ("**run** arr[0](a.b)", "run arr[0](a.b)"),
        ("arr[0](a.b) is in [doc](a.md)", "arr[0](a.b) is in doc (a.md)"),
        ("see [doc](a.md)", "see doc (a.md)"),
        ("([doc](a.md))", "(doc (a.md))"),
        ("**[doc](a.md)**", "doc (a.md)"),
        ("见[文档](https://x.com)", "见文档 (https://x.com)"),
        ("- [1](https://x.com)", "- 1 (https://x.com)"),
    ])
    func linksNextToCodeAndTextAreStillCleaned(_ text: String, _ clean: String) {
        #expect(shown(text) == clean)
    }
}
