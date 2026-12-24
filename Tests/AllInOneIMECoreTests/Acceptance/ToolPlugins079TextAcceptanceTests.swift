import Foundation
import Testing
@testable import AllInOneIMECore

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
