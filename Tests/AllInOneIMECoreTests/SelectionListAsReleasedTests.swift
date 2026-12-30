import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized) struct SelectionListAsReleasedTests {
    static let texts = [
        "一经", "的", "林晓", "你好世界", "我一经看过了，方按明天发你。", "这个方案我觉得还可以", "nihao", "banana", "hello 你好",
        "第一行\n第二行", "，。",
    ]
    static let apps = ["com.example.editor", "com.tinyspeck.slackmacgap", "com.example.bank"]

    static func list(_ text: String, app: String, chineseMode: Bool) -> String {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.pinyinScheme = nil
        config.uiLanguage = "en"
        config.commandTrigger = "@"
        config.appProfiles = ["com.example.bank": AppProfile(noAI: true)]
        let fixed = config
        var engines: [FakeEngine] = []
        var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }), loadSettings: { fixed })
        services.programInstalled = { _ in true }
        services.levelOne = {
            engines.append(FakeEngine())
            return .engine(engines[engines.count - 1])
        }
        let host = FakeHost(services: services)
        host.app = app
        host.document = text
        host.selection = 0..<(text as NSString).length
        host.focus()
        if !chineseMode { host.composer.setInputMode(.english) }
        host.press(FakeHost.at)
        var seen = host.composer.oneAtRows.map(\.id).joined(separator: ",") + " |" + String(host.composer.oneAtHighlighted)
        seen += " " + (host.panel?.rows.map(\.text).joined(separator: ",") ?? "-")
        host.press(FakeHost.up)
        seen += " |up " + String(host.composer.oneAtHighlighted)
        host.press(FakeHost.escape)
        seen += " |esc " + (host.panel == nil && host.document == text ? "closed" : "open")
        return seen + " |engines \(engines.count) letters \(engines.reduce(0) { $0 + $1.keys.count })"
    }

    @Test func selectedTextListsWhatTheReleaseLists() async throws {
        var lines: [String] = []
        await withInterfaceLanguage("en") {
            for app in Self.apps {
                for text in Self.texts {
                    for chineseMode in [false, true] {
                        let name = "\(app) \(text.debugDescription) \(chineseMode ? "zh" : "en"): "
                        lines.append(name + Self.list(text, app: app, chineseMode: chineseMode))
                    }
                }
            }
        }
        let folder = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let released = try? String(contentsOf: folder.appendingPathComponent("selection-list-0.8.1.txt"), encoding: .utf8)
        if let out = ProcessInfo.processInfo.environment["ALLINONEIME_WRITE_SELECTION_LIST"] {
            try lines.joined(separator: "\n").appending("\n").write(toFile: out, atomically: true, encoding: .utf8)
            return
        }
        #expect(lines == released?.split(separator: "\n").map(String.init))
    }
}
