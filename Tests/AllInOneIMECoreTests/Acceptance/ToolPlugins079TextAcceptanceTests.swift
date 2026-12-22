import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("ToolPlugins079: @case", .enabled(if: Available.javaScript))
struct ToolPlugins079CaseAcceptanceTests {
    static let rows: [(String, String)] = [
        ("hello world", "Hello World"), ("HELLO WORLD", "Hello World"), ("hello_world", "Hello World"),
        ("hello-world", "Hello World"), ("helloWorld", "Hello World"),
        ("title hello world", "Hello World"), ("标题 hello world", "Hello World"),
        ("upper hello World", "HELLO WORLD"), ("大写 hello World", "HELLO WORLD"),
        ("lower Hello WORLD", "hello world"), ("小写 Hello WORLD", "hello world"),
        ("sentence hello WORLD", "Hello world"), ("句首 hello WORLD", "Hello world"),
        ("camel hello world", "helloWorld"), ("驼峰 hello world", "helloWorld"), ("camel Hello_world-again", "helloWorldAgain"),
        ("pascal hello world", "HelloWorld"), ("pascal hello_world", "HelloWorld"),
        ("snake helloWorld fooBar", "hello_world_foo_bar"), ("snake HelloWorld", "hello_world"),
        ("snake foo-bar_baz qux", "foo_bar_baz_qux"), ("snake HTTPServer", "http_server"),
        ("snake parseHTTPResponse", "parse_http_response"), ("snake userID", "user_id"),
        ("kebab helloWorld fooBar", "hello-world-foo-bar"), ("kebab HTTPServer", "http-server"),
        ("constant helloWorld", "HELLO_WORLD"), ("constant HTTPServer", "HTTP_SERVER"),
        ("camel HTTPServer", "httpServer"),
    ]

    @Test(arguments: rows)
    func converts(_ input: String, _ expected: String) throws {
        for language in [Language.english, .chinese] {
            #expect(try Tool079.run("case", input, language: language) == expected, "\(input) \(language)")
        }
    }

    @Test func acronymInPascalStaysOneWord() throws {
        #expect(["HttpServer", "HTTPServer"].contains(try Tool079.run("case", "pascal http_server")))
    }

    @Test(arguments: ["你好世界", "你好，世界。", "こんにちは", "안녕하세요", "مرحبا بالعالم", "😀👍"])
    func otherScriptsStay(_ text: String) throws {
        for word in ["", "upper ", "lower ", "title ", "snake ", "大写 "] {
            #expect(try Tool079.run("case", word + text, language: .chinese) == text, "\(word)\(text)")
        }
    }

    @Test func chineseBesideLatin() throws {
        #expect(try Tool079.run("case", "upper 中文 abc") == "中文 ABC")
        #expect(try Tool079.run("case", "大写 abc 中文", language: .chinese) == "ABC 中文")
    }

    @Test(arguments: ["", "   "])
    func emptyIsAUsageLine(_ input: String) {
        Tool079.expectError("case", input)
        Tool079.expectError("case", input, language: .chinese)
    }
}

@Suite("ToolPlugins079: @json", .enabled(if: Available.javaScript))
struct ToolPlugins079JSONAcceptanceTests {
    static let rows: [(String, String, String)] = [
        (#"{"a":1,"b":[1,2]}"#, "{\n  \"a\": 1,\n  \"b\": [\n    1,\n    2\n  ]\n}", #"{"a":1,"b":[1,2]}"#),
        ("{ \"b\" : true ,\n\t\"a\" : null }", "{\n  \"b\": true,\n  \"a\": null\n}", #"{"b":true,"a":null}"#),
        (#"{"2":0,"10":0,"1":0}"#, "{\n  \"2\": 0,\n  \"10\": 0,\n  \"1\": 0\n}", #"{"2":0,"10":0,"1":0}"#),
        (#"{"k":1,"k":2}"#, "{\n  \"k\": 1,\n  \"k\": 2\n}", #"{"k":1,"k":2}"#),
        (#"{"a":{},"b":[]}"#, "{\n  \"a\": {},\n  \"b\": []\n}", #"{"a":{},"b":[]}"#),
        (#"{"s":"a {b}, [c]: \"d\"  e"}"#, "{\n  \"s\": \"a {b}, [c]: \\\"d\\\"  e\"\n}", #"{"s":"a {b}, [c]: \"d\"  e"}"#),
        (#"["\u4e2d\/\n","中文😀","\\"]"#, "[\n  \"\\u4e2d\\/\\n\",\n  \"中文😀\",\n  \"\\\\\"\n]", #"["\u4e2d\/\n","中文😀","\\"]"#),
    ]

    static let numbers = ["12345678901234567890", "-12345678901234567890", "9007199254740993", "1.0", "1.50", "0.1000", "-0",
                          "-0.0", "1e5", "1E+05", "2.5e-7", "1e400", "3.14159265358979323846264338327950288"]

    @Test(arguments: rows)
    func indentsAndMinifies(_ input: String, _ pretty: String, _ small: String) throws {
        #expect(try Tool079.run("json", input) == pretty)
        #expect(try Tool079.run("json", pretty) == pretty)
        #expect(try Tool079.run("json", "min " + pretty) == small)
        #expect(try Tool079.run("json", "压缩 " + pretty, language: .chinese) == small)
    }

    @Test(arguments: numbers)
    func numbersStayAsTyped(_ number: String) throws {
        #expect(try Tool079.run("json", number) == number)
        #expect(try Tool079.run("json", "{\"n\":\(number)}") == "{\n  \"n\": \(number)\n}")
        #expect(try Tool079.run("json", "min [ \(number) , \(number) ]") == "[\(number),\(number)]")
    }

    @Test(arguments: [#""a b""#, "true", "false", "null", "0", "{}", "[]"])
    func topLevelValues(_ value: String) throws {
        #expect(try Tool079.run("json", value) == value)
        #expect(try Tool079.run("json", "min " + value) == value)
    }

    static let invalid = [#"{"a":1,}"#, "[1,]", "[1 2]", #"{"a" 1}"#, "{a:1}", "{'a':1}", "[01]", "[1.]", "[.5]", "[+1]",
                          #"{"a":1} x"#, "{} {}", #""abc"#, #"{"a":"#, "[", "]", "NaN", "[Infinity]", "tru", "undefined",
                          "\"a\nb\"", #""\x41""#, "[1] // no", "hello"]

    @Test(arguments: invalid)
    func invalidSaysWhere(_ input: String) {
        for (language, word) in [(Language.english, ""), (.chinese, ""), (.english, "min "), (.chinese, "压缩 ")] {
            let message = Tool079.expectError("json", word + input, language: language)
            #expect(message.contains { $0.isNumber }, "\(input): \(message)")
        }
    }

    @Test func thePositionFollowsTheMistake() {
        #expect(Tool079.expectError("json", "[1 2]") != Tool079.expectError("json", "[111111111, 222222222 3]"))
    }

    @Test(arguments: ["", "  "])
    func emptyIsAUsageLine(_ input: String) {
        Tool079.expectError("json", input)
        Tool079.expectError("json", input, language: .chinese)
    }
}

@Suite("ToolPlugins079: @base64", .enabled(if: Available.javaScript))
struct ToolPlugins079Base64AcceptanceTests {
    static let pairs: [(String, String)] = [
        ("hello", "aGVsbG8="), ("hello world", "aGVsbG8gd29ybGQ="), ("中文", "5Lit5paH"),
        ("👨‍👩‍👧 ok 中", "8J+RqOKAjfCfkanigI3wn5GnIG9rIOS4rQ=="), ("?>?>~~~", "Pz4/Pn5+fg=="), ("a  b", "YSAgYg=="),
        ("dog", "ZG9n"), ("decoder ring", "ZGVjb2RlciByaW5n"),
    ]

    @Test(arguments: pairs)
    func roundTrips(_ text: String, _ encoded: String) throws {
        #expect(try Tool079.run("base64", text) == encoded)
        for word in ["decode", "d", "解码"] {
            #expect(try Tool079.run("base64", "\(word) \(encoded)") == text, "\(word)")
        }
    }

    @Test func longTextIsOneLine() throws {
        let text = String(repeating: "a", count: 300)
        #expect(try Tool079.run("base64", text) == String(repeating: "YWFh", count: 100))
    }

    static let lenient: [(String, String)] = [
        ("aGVsbG8", "hello"), ("aGVsbG8gd29ybGQ", "hello world"), ("Pz4_Pn5-fg==", "?>?>~~~"), ("Pz4_Pn5-fg", "?>?>~~~"),
        ("8J-RqOKAjfCfkanigI3wn5GnIG9rIOS4rQ", "👨‍👩‍👧 ok 中"), ("aGVsbG8g\nd29ybGQ=", "hello world"),
        ("aGVsbG8g\r\nd29y\r\nbGQ=\r\n", "hello world"), ("YQpi", "a\nb"),
    ]

    @Test(arguments: lenient)
    func decodesLoosely(_ encoded: String, _ text: String) throws {
        #expect(try Tool079.run("base64", "decode " + encoded) == text)
    }

    @Test(arguments: ["!!!!", "aGVsbG8*", "中文", "a", "aGVsb", "aG=VsbG8=", "////", "/w==", "wIA=", "7aCA", "5Lg="])
    func refuses(_ encoded: String) {
        Tool079.expectError("base64", "decode " + encoded)
        Tool079.expectError("base64", "解码 " + encoded, language: .chinese)
    }

    @Test(arguments: ["", "  "])
    func emptyIsAUsageLine(_ input: String) {
        Tool079.expectError("base64", input)
        Tool079.expectError("base64", input, language: .chinese)
    }
}

@Suite("ToolPlugins079: @lorem", .enabled(if: Available.javaScript))
struct ToolPlugins079LoremAcceptanceTests {
    static func paragraphs(_ text: String) -> [String] {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func sentences(_ text: String) -> Int { text.filter { ".!?。！？".contains($0) }.count }

    @Test func oneParagraph() throws {
        for language in [Language.english, .chinese] {
            let text = try Tool079.run("lorem", "", language: language)
            #expect(text.hasPrefix("Lorem ipsum dolor sit amet"), "\(text)")
            #expect(Self.paragraphs(text).count == 1 && Self.sentences(text) >= 2, "\(text)")
        }
    }

    @Test(arguments: 1...10)
    func severalParagraphs(_ count: Int) throws {
        let text = try Tool079.run("lorem", "\(count)")
        #expect(Self.paragraphs(text).count == count, "\(text)")
        #expect(text.hasPrefix("Lorem ipsum dolor sit amet"))
    }

    @Test(arguments: [("1 sentences", 1), ("3 sentences", 3), ("12 sentences", 12), ("5句", 5)])
    func sentenceCount(_ input: String, _ count: Int) throws {
        for language in [Language.english, .chinese] {
            let text = try Tool079.run("lorem", input, language: language)
            #expect(Self.sentences(text) == count, "\(text)")
        }
    }

    @Test(arguments: [("5 words", 5), ("20 words", 20), ("100 words", 100), ("30词", 30)])
    func wordCount(_ input: String, _ count: Int) throws {
        let text = try Tool079.run("lorem", input)
        #expect(text.split(whereSeparator: \.isWhitespace).count == count, "\(text)")
    }

    @Test(arguments: ["zh", "中文"])
    func chineseFiller(_ input: String) throws {
        for language in [Language.english, .chinese] {
            let text = try Tool079.run("lorem", input, language: language)
            #expect(Tool079.hasHan(text) && text.count >= 30, "\(text)")
            #expect(!text.contains { $0.isASCII && $0.isLetter }, "\(text)")
        }
    }

    @Test(arguments: ["0", "11", "1000000", "-1", "abc"])
    func refuses(_ input: String) {
        Tool079.expectError("lorem", input)
        Tool079.expectError("lorem", input, language: .chinese)
    }
}
