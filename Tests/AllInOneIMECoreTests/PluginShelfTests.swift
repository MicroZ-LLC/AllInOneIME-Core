import Foundation
import Testing
@testable import AllInOneIMECore

struct PluginShelfTests {
    static func manifest(_ json: String) throws -> PluginManifest {
        try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    }

    static func entry(_ name: String, type: String = "script", version: String = "1.0.0", api: Int = 1,
                      hosts: [String] = []) -> PluginIndex.Entry {
        PluginIndex.Entry(name: name, version: version, api: api, type: type,
                          summary: LocalizedText(en: "Money: convert", zh: "汇率换算：换钱"), hosts: hosts, base: "p/", files: [:])
    }

    static func item(_ state: PluginShelf.Item.State, type: PluginManifest.PluginType = .script, hosts: [String] = [],
                     id: String = "xe") -> PluginShelf.Item {
        PluginShelf.Item(id: id, title: id, summary: "", category: nil, state: state, type: type, hosts: hosts, samples: [],
                         version: "1.0.0", author: nil)
    }

    @Test func badCategoryAndSamplesAreDroppedAndTheRestRoundTrips() throws {
        let long = String(repeating: "a", count: 101)
        let read = try Self.manifest("""
        {"name":"xe","version":"1","type":"script","category":7,
         "sample":{"en":[["a","b"],["only"],["\(long)","b"],[1,2],["c","d"],["e","f"],["g","h"]],"zh":"no"}}
        """)
        #expect(read.category == nil)
        #expect(read.samples(chinese: true).map(\.typed) == ["a", "c", "e"])
        let again = try JSONDecoder().decode(PluginManifest.self, from: JSONEncoder().encode(read))
        #expect(again == read)
        let link = try Self.manifest(#"{"name":"x","version":"1","type":"link","category":"post","sample":{"en":[["hi"]]}}"#)
        #expect(link.category == .post)
        #expect(link.samples(chinese: false) == [PluginSample(typed: "hi")])
        #expect(try Self.manifest(#"{"name":"x","version":"1","type":"link","sample":[1]}"#).samples(chinese: false).isEmpty)
    }

    @Test func traditionalChineseReadsTheLibraryInTraditional() {
        func title(_ language: String) -> String? {
            PluginShelf.build(installed: [], entries: [Self.entry("xe")], status: [:], chinese: language.hasPrefix("zh"), language: language,
                              query: "", category: nil, installedOnly: false).available.first?.title
        }
        #expect(title("zh-Hant") == "匯率換算" && title("zh-Hans") == "汇率换算" && title("en") == "Money")
    }

    @Test func titleIsTheStartOfTheSummary() {
        #expect(PluginTitle.of(name: "xe", summary: "汇率换算：@xe 100") == "汇率换算")
        #expect(PluginTitle.of(name: "x", summary: "Post to X (beta): now") == "Post to X (beta)")
        #expect(PluginTitle.of(name: "g", summary: "Issues (GitHub)") == "Issues")
        #expect(PluginTitle.of(name: "g", summary: "Stock quotes") == "g")
        #expect(PluginTitle.of(name: "g", summary: nil) == "g")
    }

    @Test func everyToneReadsAtThreeToOne() {
        func luminance(_ c: IconTone.RGB) -> Double {
            let parts = [c.red, c.green, c.blue].map { channel -> Double in
                let v = Double(channel) / 255
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        var colors = IconToken.Color.names.compactMap(IconToken.Color.named)
        colors += stride(from: 0.0, through: 1.0, by: 0.05).map { .grayscale($0) }
        for red in stride(from: 0, through: 255, by: 51) {
            for green in stride(from: 0, through: 255, by: 51) {
                for blue in stride(from: 0, through: 255, by: 51) {
                    colors.append(.rgb(red: UInt8(red), green: UInt8(green), blue: UInt8(blue)))
                }
            }
        }
        for color in colors {
            for dark in [false, true] {
                let tone = color.tone(dark: dark)
                let (a, b) = (luminance(tone.ground), luminance(tone.ink))
                #expect((max(a, b) + 0.05) / (min(a, b) + 0.05) >= 3, "\(color) dark: \(dark)")
            }
        }
        #expect(IconToken.Color.blue.tone(dark: false).ink == IconTone.RGB(red: 0x1A, green: 0x73, blue: 0xE8))
        #expect(IconToken.Color.blue.tone(dark: true).ground == IconTone.RGB(red: 47, green: 54, blue: 65))
    }

    @Test func shelfSplitsFiltersAndNamesBuiltins() {
        let plugin = InstalledPlugin(manifest: PluginManifest(name: "old", version: "1.0.0", type: .script),
                                     directory: URL(fileURLWithPath: "/nowhere"), isLocal: false)
        let entries = [Self.entry("old", version: "1.1.0"), Self.entry("xe"), Self.entry("xe", version: "2.0.0", api: 99),
                       Self.entry("new", api: 99), Self.entry("odd", type: "wasm")]
        func build(_ query: String, installedOnly: Bool = false) -> PluginShelf {
            PluginShelf.build(installed: [plugin], entries: entries, status: ["old": .update(from: "1.0.0")], chinese: false,
                              query: query, category: nil, installedOnly: installedOnly)
        }
        let all = build("")
        #expect(all.installed.map(\.state) == [.update(to: "1.1.0")])
        #expect(all.available.map(\.id) == ["new", "xe"])
        #expect(all.available.map(\.state) == [.unsupported, .available])
        #expect(all.available.last?.version == "1.0.0")
        #expect(all.builtins.isEmpty)
        #expect(build("", installedOnly: true).available.isEmpty)
        #expect(build("汇率").available.count == 2)
        #expect(build("@xe").available.map(\.id) == ["xe"])
        #expect(build("翻译").builtins == ["translate"])
        #expect(build("翻譯").builtins == ["translate"])
        #expect(build("@translate").builtins == ["translate"])
        #expect(build("re").builtins.count == 2)
        #expect(build("t").builtins.isEmpty)
    }

    @Test func everyBuiltinHasWordsInEveryTable() {
        for (language, words) in BuiltinSearchWords.byLanguage {
            #expect(Set(words.keys) == Set(Command.builtins.map(\.name)), "\(language)")
        }
    }

    @Test func offlineRunsAsTypedAndLateAnswersAreIgnored() {
        var stage = PluginStage(Self.item(.installed))
        #expect(stage.type("1") == .runAfter(0.2, "1", ticket: 1))
        #expect(stage.type("12") == .runAfter(0.2, "12", ticket: 2))
        stage.finished(ticket: 1, .success("old"))
        #expect(stage.result == nil && stage.running)
        stage.finished(ticket: 2, .success("new"))
        #expect(stage.result == "new" && !stage.running)
        #expect(stage.choose(Self.item(.update(to: "2"))) == .none)
        #expect(stage.result == "new")
        _ = stage.type("123")
        #expect(stage.choose(Self.item(.installed, id: "other")) == .cancel)
        #expect(stage.typed.isEmpty && stage.result == nil)
    }

    @Test func hostsAndPromptsWaitForReturnAndDemosAndLinksNeverRun() {
        for item in [Self.item(.installed, hosts: ["a.example.com"]), Self.item(.local, type: .prompt)] {
            var stage = PluginStage(item)
            #expect(stage.type("hi") == .none)
            #expect(stage.submit() == .run("hi", ticket: 2))
            #expect(stage.type("him") == .cancel)
            stage.finished(ticket: 2, .failure(.init(message: "no")))
            #expect(stage.error == nil)
        }
        var demo = PluginStage(Self.item(.available))
        #expect(demo.type("hi") == .none && demo.submit() == .none && demo.typed.isEmpty)
        var link = PluginStage(Self.item(.installed, type: .link))
        #expect(link.mode == .linkPreview)
        #expect(link.type("hi") == .none && link.submit() == .none && link.typed == "hi")
    }

    @Test func demoTypesThenShowsAndStaysStillWithReduceMotion() {
        let samples = [PluginSample(typed: "abcde", result: "1"), PluginSample(typed: "xy", result: "2")]
        #expect(PluginStage.demoFrame(samples, at: 0, reduceMotion: false).typed.isEmpty)
        #expect(PluginStage.demoFrame(samples, at: 0.2, reduceMotion: false).typed == "ab")
        #expect(PluginStage.demoFrame(samples, at: 1, reduceMotion: false).result == "1")
        #expect(PluginStage.demoFrame(samples, at: 2.9, reduceMotion: false).sample == 1)
        #expect(PluginStage.demoFrame(samples, at: 99, reduceMotion: true) == (0, "abcde", "1"))
        #expect(PluginStage.demoFrame([], at: 1, reduceMotion: false) == (0, "", nil))
    }
}
