import Foundation
import Testing
@testable import AllInOneIMECore

private var goodSample: [String: Any] {
    ["en": [["100 USD CNY", "100 USD = 670.69 CNY"], ["USD JPY", "1 USD = 150 JPY"]],
     "zh": [["100 美元 人民币", "100 USD = 670.69 CNY"]]]
}

private let goodEnglish = [PluginSample(typed: "100 USD CNY", result: "100 USD = 670.69 CNY"),
                           PluginSample(typed: "USD JPY", result: "1 USD = 150 JPY")]

private let goodChinese = [PluginSample(typed: "100 美元 人民币", result: "100 USD = 670.69 CNY")]

@Suite("PluginLibraryPage079: plugin format")
struct PluginLibraryPage079FormatAcceptanceTests {
    @Test("the five categories")
    func categories() {
        #expect(PluginCategory.allCases.map(\.rawValue) == ["calculate", "lookup", "text", "developer", "post"])
    }

    @Test("a manifest carries its category and samples in both languages", arguments: PluginCategory.allCases)
    func manifestGood(category: PluginCategory) throws {
        let manifest = try LibPage.manifest(LibPage.manifestObject("xe", extra: ["category": category.rawValue, "sample": goodSample]))
        #expect(manifest.category == category)
        #expect(manifest.samples(chinese: false) == goodEnglish)
        #expect(manifest.samples(chinese: true) == goodChinese)
    }

    @Test("an index entry carries its category and samples in both languages")
    func entryGood() throws {
        let entry = try LibPage.entry("xe", extra: ["category": "lookup", "sample": goodSample])
        #expect(entry.category == .lookup)
        #expect(entry.samples(chinese: false) == goodEnglish)
        #expect(entry.samples(chinese: true) == goodChinese)
    }

    @Test("an older plugin.json and index without the fields load with none")
    func withoutFields() throws {
        let manifest = try LibPage.manifest(LibPage.manifestObject("xe"))
        let entry = try LibPage.entry("xe")
        #expect(manifest.category == nil)
        #expect(entry.category == nil)
        for chinese in [false, true] {
            #expect(manifest.samples(chinese: chinese).isEmpty)
            #expect(entry.samples(chinese: chinese).isEmpty)
        }
    }

    @Test("Chinese falls back to the English samples when there are none in Chinese")
    func englishOnly() throws {
        let sample: [String: Any] = ["en": [["1+1", "2"]]]
        let entry = try LibPage.entry("calc", extra: ["sample": sample])
        #expect(entry.samples(chinese: true) == [PluginSample(typed: "1+1", result: "2")])
    }

    @Test("a link plugin's sample is the typed text alone")
    func linkSample() throws {
        let sample: [String: Any] = ["en": [["hello"], ["see you Friday"]]]
        let extra: [String: Any] = ["sample": sample, "category": "post"]
        let expected = [PluginSample(typed: "hello", result: nil), PluginSample(typed: "see you Friday", result: nil)]
        #expect(try LibPage.manifest(LibPage.manifestObject("x", type: "link", extra: extra)).samples(chinese: false) == expected)
        #expect(try LibPage.entry("x", type: "link", extra: extra).samples(chinese: false) == expected)
    }

    @Test("an unknown or wrongly typed category is none and the plugin still loads",
          arguments: [#""games""#, #""Calculate""#, #""""#, "5", "true", "null", #"["text"]"#, #"{"a":1}"#])
    func badCategory(json: String) throws {
        let value = try JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])
        let manifest = try LibPage.manifest(LibPage.manifestObject("calc", extra: ["category": value]))
        #expect(manifest.category == nil)
        #expect(manifest.problem(appVersion: "99.0.0") == nil)
        let index = try LibPage.index([LibPage.entryObject("calc", extra: ["category": value])])
        #expect(index.plugins.map(\.name) == ["calc"])
        #expect(index.plugins.first?.category == nil)
    }

    @Test("a malformed sample field never makes the plugin or the index fail",
          arguments: [#""text""#, "5", "null", "[]", "{}", #"[["a","b"]]"#, #"{"en":"a"}"#, #"{"en":{}}"#, #"{"en":[]}"#,
                      #"{"en":["a","b"]}"#, #"{"en":[[]]}"#, #"{"en":[[1,2]]}"#, #"{"en":[["a",2]]}"#, #"{"en":[[null,"b"]]}"#,
                      #"{"en":[["a","b","c"]]}"#, #"{"en":null,"zh":7}"#])
    func malformedSample(json: String) throws {
        let value = try JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])
        let manifest = try LibPage.manifest(LibPage.manifestObject("calc", extra: ["sample": value]))
        #expect(manifest.samples(chinese: false).isEmpty)
        #expect(manifest.problem(appVersion: "99.0.0") == nil)
        let index = try LibPage.index([LibPage.entryObject("calc", extra: ["sample": value]), LibPage.entryObject("xe")])
        #expect(index.plugins.map(\.name) == ["calc", "xe"])
        #expect(index.plugins.first?.samples(chinese: false).isEmpty == true)
    }

    @Test("a malformed pair is dropped and the good ones stay")
    func oneBadPair() throws {
        let pairs: [Any] = [["1+1", "2"], [7, "x"], ["2+2", "4"]]
        let entry = try LibPage.entry("calc", extra: ["sample": ["en": pairs]])
        #expect(entry.samples(chinese: false) == [PluginSample(typed: "1+1", result: "2"), PluginSample(typed: "2+2", result: "4")])
    }

    @Test("a part of 100 characters is kept, one of 101 drops its pair", arguments: ["a", "汉"])
    func overLong(character: String) throws {
        let fits = String(repeating: character, count: 100)
        let long = String(repeating: character, count: 101)
        let pairs = [[long, "r"], ["t", long], [fits, fits]]
        let expected = [PluginSample(typed: fits, result: fits)]
        #expect(try LibPage.entry("calc", extra: ["sample": ["en": pairs]]).samples(chinese: false) == expected)
        let manifest = try LibPage.manifest(LibPage.manifestObject("calc", extra: ["sample": ["en": pairs]]))
        #expect(manifest.samples(chinese: false) == expected)
    }

    @Test("an over-long link sample is dropped")
    func overLongLink() throws {
        let pairs = [[String(repeating: "a", count: 101)], ["ok"]]
        let entry = try LibPage.entry("x", type: "link", extra: ["sample": ["en": pairs]])
        #expect(entry.samples(chinese: false) == [PluginSample(typed: "ok", result: nil)])
    }

    @Test("no more than three samples are ever given")
    func atMostThree() throws {
        let pairs = (1...6).map { ["\($0)", "\($0)"] }
        let entry = try LibPage.entry("calc", extra: ["sample": ["en": pairs]])
        #expect(entry.samples(chinese: false).count <= 3)
    }

    @Test("category and samples survive encoding a manifest")
    func roundTrip() throws {
        let manifest = try LibPage.manifest(LibPage.manifestObject("xe", extra: ["category": "lookup", "sample": goodSample]))
        let again = try JSONDecoder().decode(PluginManifest.self, from: JSONEncoder().encode(manifest))
        #expect(again.category == .lookup)
        #expect(again.samples(chinese: false) == goodEnglish)
        #expect(again.samples(chinese: true) == goodChinese)
    }
}
