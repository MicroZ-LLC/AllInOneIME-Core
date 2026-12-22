import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("ToolPlugins079: manifests and files")
struct ToolPlugins079ManifestAcceptanceTests {
    static let titles: [String: (en: String, zh: String)] = [
        "case": ("Change Case", "大小写转换"), "json": ("Format JSON", "JSON 排版"), "base64": ("Base64", "Base64 编码"),
        "uuid": ("UUID", "UUID"), "password": ("Password", "随机密码"), "timestamp": ("Timestamp", "时间戳"),
        "zone": ("Time Zones", "时区换算"), "lorem": ("Lorem Ipsum", "占位文字"),
    ]

    @Test(arguments: Tool079.names)
    func manifest(_ name: String) throws {
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: Tool079.manifestData(name))
        #expect(manifest.name == name && manifest.version == "1.0.0" && manifest.type == .script)
        #expect(manifest.api == 1 && manifest.minAppVersion == "0.7.9" && manifest.script == "main.js")
        #expect(manifest.hosts.isEmpty && manifest.completions.isEmpty)
        #expect(manifest.author == "MicroZ LLC")
        #expect(manifest.homepage == "https://github.com/MicroZ-LLC/AllInOneIME-plugins")
        #expect(manifest.problem(appVersion: "0.7.9") == nil)
        #expect(manifest.problem(appVersion: "0.7.8") != nil)
        let titles = try #require(Self.titles[name])
        #expect(manifest.summary?.en.hasPrefix("\(titles.en): ") == true, "\(manifest.summary?.en ?? "")")
        #expect(manifest.summary?.zh?.hasPrefix("\(titles.zh)：") == true, "\(manifest.summary?.zh ?? "")")
        #expect(manifest.icon?.isEmpty == false)
        let color = try #require(manifest.color)
        #expect(!color.hasPrefix("#") && IconToken.Color.named(color) != nil, "\(color)")
    }

    @Test(arguments: Tool079.names)
    func categoryAndSample(_ name: String) throws {
        let json = try #require(try JSONSerialization.jsonObject(with: Tool079.manifestData(name)) as? [String: Any])
        let category = try #require(json["category"] as? String)
        #expect(["calculate", "lookup", "text", "developer", "post"].contains(category))
        let sample = try #require(json["sample"] as? [String: Any])
        for language in ["en", "zh"] {
            let pairs = try #require(sample[language] as? [[String]], "\(language)")
            #expect((1...3).contains(pairs.count), "\(language)")
            for pair in pairs {
                #expect(pair.count == 2 && pair.allSatisfy { $0.count <= 100 }, "\(language): \(pair)")
                #expect(!pair.contains { $0.hasPrefix("@\(name)") }, "\(language): \(pair)")
            }
        }
    }

    @Test(arguments: Tool079.names)
    func asksForRandomOnlyWhenItNeedsIt(_ name: String) throws {
        let json = try #require(try JSONSerialization.jsonObject(with: Tool079.manifestData(name)) as? [String: Any])
        if name == "uuid" || name == "password" {
            #expect(json["random"] as? Bool == true)
        } else {
            #expect(json["random"] == nil || json["random"] as? Bool == false)
        }
        #expect(json["hosts"] == nil)
    }

    @Test(arguments: Tool079.names)
    func script(_ name: String) throws {
        let source = try Tool079.source(name)
        #expect(source.utf8.count <= PluginManifest.maxScriptBytes)
        for forbidden in [#"\bIntl\b"#, #"\batob\s*\("#, #"\bbtoa\s*\("#, #"\bconsole\b"#, #"localeCompare"#, #"toLocale"#,
                          #"\beval\s*\("#, #"\bFunction\s*\("#, #"\bfetch\s*\("#] {
            #expect(source.range(of: forbidden, options: .regularExpression) == nil, "\(forbidden)")
        }
        let comments = source.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("//") || $0.hasPrefix("/*") }
        #expect(comments.isEmpty, "\(comments)")
    }

    @Test(arguments: ["uuid", "password"])
    func neverMathRandom(_ name: String) throws {
        let source = try Tool079.source(name)
        #expect(!source.contains("Math.random"))
        let trapped = "Math.random = function () { throw new Error('Math.random'); };\n" + source
        for input in name == "uuid" ? ["", "5", "v7", "upper"] : ["", "64", "simple"] {
            #expect(!(try Tool079.evaluate(trapped, input, random: Tool079.bytes(7))).isEmpty, "\(input)")
        }
    }

    @Test(arguments: Tool079.names)
    func readme(_ name: String) throws {
        let readme = try String(contentsOf: Tool079.root.appendingPathComponent("Plugins/README.md"), encoding: .utf8)
        #expect(readme.contains("\n| `@\(name)` | script |"))
        #expect(readme.contains("\n## @\(name)\n"))
    }
}

@Suite("ToolPlugins079: context.random", .enabled(if: Available.javaScript))
struct ToolPlugins079RandomContextAcceptanceTests {
    static let show = """
        function run(input, context) { return JSON.stringify([Array.isArray(context.random), context.random, context.language]); }
        """

    @Test func injectedBytesReachTheScriptAsIntegers() throws {
        let bytes = (0...255).map { UInt8($0) }
        let expected = "[true,[\(bytes.map(String.init).joined(separator: ","))],\"zh\"]"
        #expect(try Tool079.evaluate(Self.show, "", language: .chinese, random: bytes) == expected)
    }

    @Test func noBytesUnlessGiven() throws {
        let source = "function run(input, context) { return typeof context.random; }"
        #expect(try Tool079.evaluate(source, "", random: nil) == "undefined")
    }
}

@Suite("ToolPlugins079: speed", .enabled(if: Available.javaScript), .serialized)
struct ToolPlugins079SpeedAcceptanceTests {
    static let long: [(String, String)] = [
        ("case", "snake " + String(repeating: "helloWorld ", count: 910)),
        ("json", "[" + String(repeating: "12345.678,", count: 1000) + "1]"),
        ("base64", String(repeating: "中文 hello", count: 1250)),
        ("base64", "decode " + String(repeating: "aGVsbG8g", count: 1250)),
    ]

    @Test(arguments: long)
    func tenThousandCharacters(_ name: String, _ input: String) throws {
        let source = try Tool079.source(name)
        let clock = ContinuousClock()
        let times = try (0..<5).map { _ in try clock.measure { _ = try Tool079.evaluate(source, input) } }
        #expect(times.min()! < .milliseconds(50), "@\(name): \(times)")
    }
}
