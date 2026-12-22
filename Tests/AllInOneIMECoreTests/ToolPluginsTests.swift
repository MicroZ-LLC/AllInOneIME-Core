import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.enabled(if: Available.javaScript)) struct ToolPluginsTests {
    static let plugins = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Plugins")
    static let names = ["case", "json", "base64", "uuid", "password", "timestamp", "zone", "lorem"]

    static func source(_ name: String) throws -> String {
        try String(contentsOf: plugins.appendingPathComponent("\(name)/main.js"), encoding: .utf8)
    }

    static func manifest(_ name: String) throws -> PluginManifest {
        try JSONDecoder().decode(PluginManifest.self, from: Data(contentsOf: plugins.appendingPathComponent("\(name)/plugin.json")))
    }

    func run(_ name: String, _ input: String, _ language: Language = .english, random: [UInt8]? = nil) throws -> String {
        try PluginScript.evaluate(source: try Self.source(name), input: input, fetcher: StubFetcher(), language: language, random: random)
    }

    func seeded(_ seed: UInt64) -> [UInt8] {
        var state = seed
        return (0..<PluginHost.randomByteCount).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return UInt8(truncatingIfNeeded: state >> 56)
        }
    }

    @Test func manifests() throws {
        for name in Self.names {
            let manifest = try Self.manifest(name)
            #expect(manifest.name == name && manifest.problem(appVersion: "0.7.9") == nil, "\(name)")
            #expect(manifest.hosts.isEmpty && manifest.minAppVersion == "0.7.9" && manifest.version == "1.0.0", "\(name)")
            #expect(manifest.random == (["uuid", "password"].contains(name) ? true : nil), "\(name)")
            #expect(IconToken.Color.named(manifest.color) != nil, "\(name)")
            #expect(try Self.source(name).utf8.count <= PluginManifest.maxScriptBytes)
            #expect(try !Self.source(name).contains("Math.random"), "\(name)")
            let again = try JSONDecoder().decode(PluginManifest.self, from: JSONEncoder().encode(manifest))
            #expect(again.random == manifest.random)
        }
    }

    @Test func namesMayHaveDigitsAfterALetter() throws {
        #expect(PluginLibrary.isValidName("base64") && !PluginLibrary.isValidName("64base") && !PluginLibrary.isValidName("base-64"))
        let plugins = try Self.names.map {
            InstalledPlugin(manifest: try Self.manifest($0), directory: Self.plugins.appendingPathComponent($0), isLocal: true)
        }
        let catalog = Command.catalog([], plugins: plugins)
        for name in Self.names { #expect(catalog.contains { $0.name == name && $0.plugin != nil }, "\(name)") }
    }

    @Test func randomBytesOnlyWhenAsked() throws {
        #expect(PluginHost.randomBytes(for: try Self.manifest("case")) == nil)
        let first = try #require(PluginHost.randomBytes(for: try Self.manifest("uuid")))
        let second = try #require(PluginHost.randomBytes(for: try Self.manifest("uuid")))
        #expect(first.count == PluginHost.randomByteCount && first != second)
        let source = "function run(t, c) { return c.random ? c.random.length + ':' + c.random.join(',') : 'none' }"
        #expect(try PluginScript.evaluate(source: source, input: "", fetcher: StubFetcher(), random: [0, 7, 255]) == "3:0,7,255")
        #expect(try PluginScript.evaluate(source: source, input: "", fetcher: StubFetcher()) == "none")
    }

    @Test func changesCase() throws {
        let cases = [("hello world", "Hello World"), ("snake helloWorld fooBar", "hello_world_foo_bar"), ("snake HTTPServer", "http_server"),
                     ("camel user_name-id", "userNameId"), ("pascal hello world", "HelloWorld"), ("kebab Hello World", "hello-world"),
                     ("constant maxRetryCount", "MAX_RETRY_COUNT"), ("upper hello_world", "HELLO_WORLD"), ("LOWER ABC", "abc"),
                     ("sentence HELLO WORLD. BYE NOW", "Hello world. Bye now"), ("title the NASA report", "The NASA Report"),
                     ("snake URLs list", "urls_list"), ("驼峰 user name", "userName"), ("大写 abc 中文", "ABC 中文"),
                     ("title 中文内容", "中文内容"), ("snake 你好 helloWorld", "你好_hello_world"), ("title don't stop", "Don't Stop"),
                     ("title a b\nc d", "A B\nC D")]
        for (input, expected) in cases { #expect(try run("case", input) == expected, "\(input)") }
        #expect(throws: PluginScriptError.self) { try run("case", "") }
        #expect(throws: PluginScriptError.self) { try run("case", "snake") }
    }

    @Test func formatsJSON() throws {
        let text = #"{"b":12345678901234567890,"a":[1.0,1e5,-0,"x\n\u00e9 {,}",true,null],"e":{},"f":[]}"#
        #expect(try run("json", "min " + text) == text)
        #expect(try run("json", #"{ "b" : 1.0 , "a" : [ ] }"#) == "{\n  \"b\": 1.0,\n  \"a\": []\n}")
        #expect(try run("json", "压缩 [1,\n 2]") == "[1,2]")
        #expect(throws: PluginScriptError.failed("Invalid JSON at line 1, column 6: expected ':'")) { try run("json", #"{"a" 1}"#) }
        #expect(throws: PluginScriptError.failed("JSON 无效：第 2 行第 1 列，应为一个值")) { try run("json", "[1,\n]", .chinese) }
        for bad in ["", "min", "[01]", "[1] 2", "{a:1}", "\"a\u{1}\"", #""\x""#, "\"abc", String(repeating: "[", count: 10_000)] {
            #expect(throws: PluginScriptError.self, "\(bad.prefix(20))") { try run("json", bad) }
        }
    }

    @Test func encodesAndDecodes() throws {
        #expect(try run("base64", "hello") == "aGVsbG8=")
        for text in ["a", "ab", "abc", "你好，世界", "👨‍👩‍👧 ok", "é€𐍈"] {
            let encoded = try run("base64", text)
            #expect(encoded == Data(text.utf8).base64EncodedString(), "\(text)")
            #expect(try run("base64", "decode " + encoded) == text)
        }
        #expect(try run("base64", "d aGVs\nbG8") == "hello")
        #expect(try run("base64", "解码 Pz8-Pw") == "??>?")
        for bad in ["d !!!!", "d a", "d QQ=", "d ====", "d /w==", "d wK8=", "d 7aCA", "", "decode"] {
            #expect(throws: PluginScriptError.self, "\(bad)") { try run("base64", bad) }
        }
    }

    @Test func makesUUIDs() throws {
        let four = /[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}/
        var seen = Set<String>()
        for seed in 0..<100 {
            let lines = try run("uuid", "20", random: seeded(UInt64(seed))).split(separator: "\n")
            #expect(lines.count == 20)
            for line in lines {
                #expect(line.wholeMatch(of: four) != nil, "\(line)")
                seen.insert(String(line))
            }
        }
        #expect(seen.count == 2000)
        #expect(try run("uuid", "", random: [UInt8](repeating: 255, count: 16)) == "ffffffff-ffff-4fff-bfff-ffffffffffff")
        #expect(try run("uuid", "7", random: seeded(1)).split(separator: "\n").count == 7)
        #expect(try run("uuid", "大写", random: [UInt8](repeating: 171, count: 16)) == "ABABABAB-ABAB-4BAB-ABAB-ABABABABABAB")
        let before = Int64(Date().timeIntervalSince1970 * 1000)
        let seven = try run("uuid", "v7", random: seeded(2))
        let time = try #require(Int64(seven.replacingOccurrences(of: "-", with: "").prefix(12), radix: 16))
        #expect(time >= before - 5 && time <= Int64(Date().timeIntervalSince1970 * 1000) + 5 && seven.dropFirst(14).first == "7")
        for bad in ["0", "21", "x"] { #expect(throws: PluginScriptError.self) { try run("uuid", bad, random: seeded(3)) } }
        #expect(throws: PluginScriptError.failed("No secure random bytes")) { try run("uuid", "") }
        #expect(throws: PluginScriptError.failed("No secure random bytes")) { try run("uuid", "2", random: [UInt8](repeating: 1, count: 16)) }
    }

    @Test func makesPasswords() throws {
        var seen = Set<String>()
        for seed in 0..<2000 {
            let length = [8, 20, 64][seed % 3], simple = seed % 2 == 0
            let password = try run("password", "\(length) \(simple ? "simple" : "")", random: seeded(UInt64(seed)))
            #expect(password.count == length)
            #expect(password.contains(where: \.isUppercase) && password.contains(where: \.isLowercase) && password.contains(where: \.isNumber))
            #expect(password.contains { !$0.isLetter && !$0.isNumber } == !simple, "\(password)")
            if simple { #expect(!password.contains(where: "0O1lI".contains), "\(password)") }
            seen.insert(password)
        }
        #expect(seen.count == 2000)
        #expect(try run("password", "", random: PluginHost.randomBytes(for: try Self.manifest("password"))).count == 20)
        for bad in ["7", "65", "words", "单词", "abc"] { #expect(throws: PluginScriptError.self) { try run("password", bad, random: seeded(1)) } }
        #expect(throws: PluginScriptError.self) { try run("password", "") }
        #expect(throws: PluginScriptError.self) { try run("password", "", random: [1, 2, 3]) }
        #expect(throws: PluginScriptError.self) { try run("password", "", random: [UInt8](repeating: 255, count: 512)) }
    }

    @Test func readsTimestamps() throws {
        #expect(try run("timestamp", "2026-12-22T15:00:00Z") == "1797951600")
        #expect(try run("timestamp", "ms 2026-12-22T15:00:00.250+08:00") == "1797922800250")
        #expect(try run("timestamp", "毫秒 2026-12-22 15:00Z") == "1797951600000")
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.dateFormat = "yyyy-MM-dd HH:mm:ss xxx"
        let stamp = local.string(from: Date(timeIntervalSince1970: 1_797_951_600))
        #expect(try run("timestamp", "1797951600") == stamp)
        #expect(try run("timestamp", "1797951600000") == stamp)
        #expect(try run("timestamp", "1797951600000000") == stamp)
        #expect(try run("timestamp", "1797951600123").contains(":00.123 "))
        #expect(try run("timestamp", "-1797951600000001").contains(".999999 "))
        #expect(try run("timestamp", String(stamp.prefix(19))) == "1797951600")
        #expect(try run("timestamp", "-86400").hasPrefix("19"))
        let now = try #require(Int(try run("timestamp", "")))
        #expect(abs(now - Int(Date().timeIntervalSince1970)) <= 2)
        #expect(try run("timestamp", "ms").count == 13)
        for bad in ["2026-02-30", "2026-13-01", "2026-12-22 24:00", "tomorrow", "12345678901234567"] {
            #expect(throws: PluginScriptError.self, "\(bad)") { try run("timestamp", bad) }
        }
    }

    @Test func convertsTimeZones() throws {
        #expect(try run("zone", "2026-12-22 3pm beijing la") == "15:00 Beijing = 23:00 Los Angeles (-1 day)")
        #expect(try run("zone", "12月22日 下午3点 北京 洛杉矶", .chinese) == "15:00 北京 = 23:00 洛杉矶 (-1天)")
        #expect(try run("zone", "下午3点北京到洛杉矶", .chinese).hasPrefix("15:00 北京 = "))
        #expect(try run("zone", "2026-07-01 15:00 london new york") == "15:00 London = 10:00 New York")
        #expect(try run("zone", "2026-07-01 9:30am utc+8 sydney") == "09:30 UTC+8 = 11:30 Sydney")
        #expect(try run("zone", "2026-03-07 12:00 UTC New York") == "12:00 UTC = 07:00 New York")
        #expect(try run("zone", "2026-03-09 12:00 UTC New York") == "12:00 UTC = 08:00 New York")
        #expect(try run("zone", "2026-10-26 12:00 utc london") == "12:00 UTC = 12:00 London")
        #expect(try run("zone", "2026-07-01 12:00 utc auckland") == "12:00 UTC = 00:00 Auckland (+1 day)")
        #expect(try run("zone", "2026-12-01 12:00 utc santiago") == "12:00 UTC = 09:00 Santiago")
        #expect(try run("zone", "2026-12-01 12:00 utc vancouver") == "12:00 UTC = 05:00 Vancouver")
        #expect(try run("zone", "2026-07-01 12:00 cst utc") == "12:00 CST (US Central) = 17:00 UTC")
        #expect(try run("zone", "2026-07-01 12:00 cst utc", .chinese) == "12:00 CST（中国） = 04:00 UTC")
        #expect(try run("zone", "晚上8点半 2026-07-01 东京 德里", .chinese) == "20:30 东京 = 17:00 德里")
        #expect(try run("zone", "tokyo").contains(" local = "))
        #expect(try run("zone", "beijing tokyo").contains(" Beijing = "))
        for bad in ["", "3pm", "3pm atlantis", "25:00 beijing la", "13pm la", "2月30日 3pm la", "1pm la sf nyc"] {
            #expect(throws: PluginScriptError.self, "\(bad)") { try run("zone", bad) }
        }
    }

    @Test func summerTimeAgreesWithTheSystemsZones() throws {
        let zones = ["london": "Europe/London", "paris": "Europe/Paris", "athens": "Europe/Athens", "new york": "America/New_York",
                     "chicago": "America/Chicago", "denver": "America/Denver", "la": "America/Los_Angeles", "phoenix": "America/Phoenix",
                     "anchorage": "America/Anchorage", "honolulu": "Pacific/Honolulu", "sydney": "Australia/Sydney",
                     "adelaide": "Australia/Adelaide", "brisbane": "Australia/Brisbane", "auckland": "Pacific/Auckland",
                     "santiago": "America/Santiago", "sao paulo": "America/Sao_Paulo", "mexico city": "America/Mexico_City",
                     "tehran": "Asia/Tehran", "kathmandu": "Asia/Kathmandu", "delhi": "Asia/Kolkata", "moscow": "Europe/Moscow"]
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        var wrong: [String] = []
        for (place, identifier) in zones {
            let zone = try #require(TimeZone(identifier: identifier))
            for month in 1...12 {
                for day in [1, 6, 9, 16, 24, 28] {
                    let date = try #require(utc.date(from: DateComponents(year: 2027, month: month, day: day, hour: 12)))
                    let minutes = 12 * 60 + zone.secondsFromGMT(for: date) / 60
                    let expected = String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
                    let got = try run("zone", "2027-\(month)-\(day) 12:00 utc \(place)")
                    if !got.hasPrefix("12:00 UTC = \(expected) ") { wrong.append("\(place) \(month)-\(day): \(got), not \(expected)") }
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(10))")
    }

    @Test func writesPlaceholders() throws {
        #expect(try run("lorem", "").hasPrefix("Lorem ipsum dolor sit amet, consectetur"))
        #expect(try run("lorem", "3").components(separatedBy: "\n\n").count == 3)
        #expect(try run("lorem", "3 sentences").split(separator: ".").count == 3)
        #expect(try run("lorem", "20 words").split(separator: " ").count == 20)
        #expect(try run("lorem", "5 words") == "Lorem ipsum dolor sit amet.")
        #expect(try run("lorem", "5句", .chinese).split(separator: ".").count == 5)
        #expect(try run("lorem", "zh 5句").split(separator: "。").count == 5)
        #expect(try run("lorem", "中文 30词").filter { !"，。、".contains($0) }.count == 30)
        #expect(try !run("lorem", "zh").contains("Lorem"))
        for bad in ["0", "11", "x", "3 pages"] { #expect(throws: PluginScriptError.self, "\(bad)") { try run("lorem", bad) } }
    }

    @Test func samplesAreTrue() throws {
        struct Samples: Decodable { var sample: [String: [[String]]] }
        for name in ["case", "json", "base64", "timestamp", "lorem", "zone"] {
            let data = try Data(contentsOf: Self.plugins.appendingPathComponent("\(name)/plugin.json"))
            for (language, pairs) in try JSONDecoder().decode(Samples.self, from: data).sample {
                for pair in pairs {
                    let input = name == "zone" ? "2026-12-22 " + pair[0] : pair[0]
                    #expect(try run(name, input, language == "zh" ? .chinese : .english) == pair[1], "\(name) \(pair[0])")
                }
            }
        }
    }

    @Test func severalLinesKeepTheirBreaks() throws {
        for (name, input) in [("json", #"{"a":[1,2]}"#), ("lorem", "2"), ("case", "title a\nb")] {
            let text = try run(name, input)
            #expect(text.contains("\n") && CommandRunner.cleanOutput(Data(text.utf8)) == text, "\(name)")
        }
    }

    @Test func tenThousandCharactersAreQuick() throws {
        let words = String(repeating: "helloWorld ", count: 910)
        let json = "[" + Array(repeating: #"{"a":"b","n":12.5}"#, count: 526).joined(separator: ",") + "]"
        for (name, input) in [("case", "snake " + words), ("json", json), ("json", "\"" + String(repeating: "a", count: 10_000) + "\""),
                              ("base64", words), ("base64", "d " + Data(words.utf8).base64EncodedString())] {
            var best = Duration.seconds(10)
            for _ in 0..<5 {
                let took = try ContinuousClock().measure { _ = try run(name, input) }
                best = min(best, took)
            }
            print("tool plugin \(name): \(input.count) characters in \(best)")
            #expect(best < .milliseconds(500), "\(name)")
        }
    }
}
