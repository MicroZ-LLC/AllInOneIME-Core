import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct CleaningCase: Sendable, CustomTestStringConvertible {
    let input: String
    let output: String?
    let kind: PasteCleaning.Kind?

    var testDescription: String { input.debugDescription }

    static func formatting(_ input: String, _ output: String) -> CleaningCase { CleaningCase(input: input, output: output, kind: .formatting) }
    static func tracking(_ input: String, _ output: String) -> CleaningCase { CleaningCase(input: input, output: output, kind: .tracking) }
    static func untouched(_ input: String) -> CleaningCase { CleaningCase(input: input, output: nil, kind: nil) }

    var expected: PasteCleaning.Cleaned? {
        guard let output, let kind else { return nil }
        return PasteCleaning.Cleaned(text: output, kind: kind)
    }

    static let inlineCode = formatting("`npm **x**` 和 **粗**", "npm **x** 和 粗")

    static let table: [CleaningCase] = [
        formatting("**重点**：明天", "重点：明天"),
        formatting("# 标题", "标题"),
        formatting("~~旧~~ *新* __x__", "旧 新 x"),
        formatting("见 [文档](https://a.com/x?utm_source=b)", "见 文档 (https://a.com/x)"),
        inlineCode,
        formatting("```\nx = 2 ** 3  # cube\n```", "x = 2 ** 3  # cube"),
        tracking("https://a.com/p?id=3&utm_source=x&fbclid=y#top", "https://a.com/p?id=3#top"),
        tracking("https://a.com/p?gclid=1", "https://a.com/p"),
        untouched("https://a.com/?ref=abc&si=9"),
        untouched("5*3*2"), untouched("snake_case_name"), untouched("C# and F#"), untouched("#标签"), untouched("2 ** 3 ** 4"),
        untouched("def f(*args, **kwargs):\n    return 2 ** 3"),
        untouched("# comment\nkey=value"),
    ]

    static let marks: [CleaningCase] = [
        formatting("### 周报\n- **完成** 登录", "周报\n- 完成 登录"),
        formatting("这是**重点**内容", "这是重点内容"),
        formatting("***很重要***", "很重要"),
        formatting("_斜体_ and *italic*", "斜体 and italic"),
        formatting("## 标题\n正文", "标题\n正文"),
        formatting("###### 小标题", "小标题"),
        formatting("# 标题\n\n正文", "标题\n\n正文"),
        formatting("# 标题\n看 **这里**", "标题\n看 这里"),
        formatting("![图](https://a.com/i.png)", "图 (https://a.com/i.png)"),
        formatting("运行 `make test` 即可", "运行 make test 即可"),
        formatting("- **a**\n  - b\n1. c\n* d\n> **e**", "- a\n  - b\n1. c\n* d\n> e"),
        formatting("| **a** | b |\n|---|---|\n| 1 | 2 |", "| a | b |\n|---|---|\n| 1 | 2 |"),
        formatting("**a**\n\n---\n\n    b", "a\n\n---\n\n    b"),
        formatting("**看** https://a.com/a_b_c?q=__x__", "看 https://a.com/a_b_c?q=__x__"),
    ]

    static let notMarkdown: [CleaningCase] = [
        "hello", "", "   ", "**没有结束", "a ** b ** c", "** 两边有空格 **", "a * b * c", "2*3 and 4*5", "x_1 + y_2", "file_name_v2.txt",
        "*.swift and *.md", "ls ~/Documents", "大约 ~5 到 ~10 分钟", "见 [1] 和 [2]", "数组 a[i] = 0", "(见附件) [草稿]",
        "- 一\n- 二", "1. 一\n2. 二", "* 一\n* 二", "> 引用", "| a | b |\n|---|---|\n| 1 | 2 |", "---", "第一行\n\n    缩进的行",
        "#1 优先级", "问题 #42", "#话题# 很热", "# 说明\n下面是内容", "****", "```\n```", "price: $5 * 2 = $10",
    ].map(untouched)

    static let code: [CleaningCase] = [
        "#!/bin/sh\necho **x**\n# done",
        "int main() {\n    char **argv;\n    return 0;\n}",
        "const x = a ** b ** 2\nconsole.log(`${x}`)",
        "import os\nprint(__name__)",
        "class A:\n    def __init__(self):\n        return None",
        "#include <stdio.h>\nint **p;",
        "let x = `**a**`\nvar y = 2",
        "# **install**\nPATH=/usr/bin\nexport A=`which ls`",
        "a = 1;\nb = `*c*`;\n// see https://a.com/?utm_source=x",
    ].map(untouched)

    static let links: [CleaningCase] = [
        tracking("看 https://a.com/x?utm_source=wx 这个", "看 https://a.com/x 这个"),
        tracking("https://a.com/?b=%20x&utm_medium=m&a=1+2&utm_anything=z", "https://a.com/?b=%20x&a=1+2"),
        tracking("https://a.com/?utm_source=a&id=1", "https://a.com/?id=1"),
        tracking("一 https://a.com/?fbclid=1\n二 https://b.com/?k=v&gclid=2", "一 https://a.com/\n二 https://b.com/?k=v"),
        tracking("http://a.com/a_b_?q=**x**&spm=1.2", "http://a.com/a_b_?q=**x**"),
    ]

    static let linksLeft: [CleaningCase] = [
        "https://a.com/p?id=3", "https://a.com/?fbclid_x=1", "https://a.com/?xutm_source=1", "https://a.com/?q=utm_source",
        "https://a.com/?q=fbclid", "https://a.com/utm_source=1", "https://a.com/p#utm_source=1", "utm_source=wx",
        "https://a.com/?ref=a&si=b&source=c&from=d&utm=e", "https://en.wikipedia.org/wiki/_foo_", "https://a.com/**/x",
        "https://a.com/~a~~b~~", "https://a.com/p?utm_source=wx看看", "www.a.com is fine",
    ].map(untouched)
}

@Suite struct PasteCleaningAcceptanceTests {
    @Test(arguments: CleaningCase.table)
    func theSpecsTable(_ row: CleaningCase) {
        #expect(PasteCleaning.cleaned(row.input) == row.expected)
    }

    @Test(arguments: CleaningCase.marks)
    func marksGoAndTheRestStays(_ row: CleaningCase) {
        #expect(PasteCleaning.cleaned(row.input) == row.expected)
    }

    @Test(arguments: CleaningCase.notMarkdown)
    func ordinaryTextIsNotTouched(_ row: CleaningCase) {
        #expect(PasteCleaning.cleaned(row.input) == nil)
        #expect(PasteCleaning.withoutMarkdown(row.input) == row.input || row.input == "```\n```")
    }

    @Test(arguments: CleaningCase.code)
    func codeWithoutAFenceIsLeftWhole(_ row: CleaningCase) {
        #expect(PasteCleaning.cleaned(row.input) == nil)
        #expect(PasteCleaning.isCode(row.input))
    }

    @Test(arguments: CleaningCase.links)
    func trackingParametersGoAndTheRestKeepsItsBytes(_ row: CleaningCase) {
        #expect(PasteCleaning.cleaned(row.input) == row.expected)
        #expect(PasteCleaning.withoutTracking(row.input) == row.output)
    }

    @Test(arguments: CleaningCase.linksLeft)
    func unknownParametersAndPathsStay(_ row: CleaningCase) {
        #expect(PasteCleaning.cleaned(row.input) == nil)
        #expect(PasteCleaning.withoutTracking(row.input) == row.input)
    }

    @Test func cleaningTwiceFindsNothingMore() {
        for row in CleaningCase.table where row.output != nil && row.input != CleaningCase.inlineCode.input {
            let once = PasteCleaning.cleaned(row.input)
            #expect(once != nil, "\(row.testDescription)")
            #expect(once.flatMap { PasteCleaning.cleaned($0.text) } == nil, "\(row.testDescription)")
        }
    }

    @Test func ourOwnShortList() {
        let tracked = ["utm_source", "utm_anything", "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid",
                       "ttclid", "igshid", "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "spm", "vd_source"]
        for name in tracked { #expect(PasteCleaning.isTracking(name[...]), "\(name)") }
        for name in ["ref", "si", "id", "utm", "source", "from", "fbclid2", "gclidx", "my_utm_source", "q", "v", "t", "s", ""] {
            #expect(!PasteCleaning.isTracking(name[...]), "\(name)")
        }
    }

    static var isRelease: Bool { !_isDebugAssertConfiguration() }

    @Test(.enabled(if: isRelease))
    func aHundredThousandCharactersWithinTenMilliseconds() {
        let block = "## 标题\n**粗** 和 *斜* `code` [a](https://a.com/?utm_source=x) snake_case 5*3\n"
        let text = String(repeating: block, count: 100_000 / block.count + 1)
        var result: PasteCleaning.Cleaned?
        let time = ContinuousClock().measure { result = PasteCleaning.cleaned(text) }
        #expect(result != nil)
        #expect(time < .milliseconds(10), "\(time)")
    }
}
