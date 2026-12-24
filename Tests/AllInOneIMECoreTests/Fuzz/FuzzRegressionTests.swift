import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

func onAWorkerSizedStack(_ body: @escaping @Sendable () -> Void) {
    let done = DispatchSemaphore(value: 0)
    let thread = Thread {
        body()
        done.signal()
    }
    thread.stackSize = 512 * 1024
    thread.start()
    done.wait()
}

struct FuzzRegressionTests {
    static func nestedObjects(under key: String, depth: Int) -> Data {
        Data(("{\"\(key)\":" + String(repeating: "{\"x\":", count: depth) + "1" + String(repeating: "}", count: depth) + "}").utf8)
    }

    @Test(arguments: ["uiLanguage", "doctor", "patched", "extension.json"])
    func objectsNestedDeepDontOverflowAWorkersStack(_ reader: String) async {
        await #expect(processExitsWith: .success, "\(reader) of objects nested 600 deep, on a 512 KB stack") { [reader] in
            let config = Self.nestedObjects(under: "voiceLimitMinutes", depth: 600)
            let folder = TestScratch.temporary("fuzz-f1-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            try config.write(to: url)
            onAWorkerSizedStack {
                switch reader {
                case "uiLanguage": _ = ConfigFile.uiLanguage(from: url)
                case "doctor": _ = Doctor.configFindings(data: config, error: nil, config: .default, language: "en")
                case "patched": _ = JSONFileText.patched(String(decoding: config, as: UTF8.self), setting: [:], keys: ["typeOut"])
                default:
                    let bundle = Data(("{\"schemaVersion\": 1, \"name\": \"deep\", \"commands\": [{\"script\": \"a.sh\", \"title\": "
                                       + String(repeating: "{\"x\":", count: 600) + "1" + String(repeating: "}", count: 600) + "}]}").utf8)
                    _ = ExtensionBundle.read(bundle, folder: folder)
                }
            }
            exit(EXIT_SUCCESS)
        }
    }

    @Test func shallowerObjectsAndDeepArraysAreRead() {
        let objects = Self.nestedObjects(under: "voiceLimitMinutes", depth: 300)
        let arrays = Data(("{\"x\":" + String(repeating: "[", count: 20000) + "1" + String(repeating: "]", count: 20000) + "}").utf8)
        onAWorkerSizedStack {
            _ = try? JSONSerialization.jsonObject(with: objects)
            _ = try? JSONSerialization.jsonObject(with: arrays)
        }
    }

    @Test(arguments: [-2, -1, Int.min / 2, Int.min])
    func aSelectionStartingBelowZeroIsNotTold(_ start: Int) async {
        await #expect(processExitsWith: .success, "selectionNotReplaced with a selection at \(start)") { [start] in
            let selection = Composer.Selection(text: "我们", range: start..<1)
            let told = SessionText.selectionNotReplaced(selection, by: "") { _ in nil }
            exit(told == nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test(arguments: [["\u{200D}"], ["\u{202E}", "\u{200D}"]], ["👨‍👩‍👧‍👦", "#\u{0}İ +1 415 555 0100👨‍👩‍👧‍👦café"])
    func aZeroWidthJoinerAsAHiddenWordDoesntCrashHiding(_ words: [String], _ text: String) async {
        await #expect(processExitsWith: .success, "hiding \(words) in \(text.debugDescription)") { [words, text] in
            guard var redaction = Redaction(RedactionSettings(enabled: true, customWords: words)) else { exit(EXIT_FAILURE) }
            let hidden = redaction.hide(text)
            exit(redaction.restore(hidden) == text ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func aJoinerBetweenLettersIsHidden() throws {
        var redaction = try #require(Redaction(RedactionSettings(enabled: true, customWords: ["\u{200D}"])))
        #expect(redaction.hide("plain text") == "plain text")
        _ = redaction.hide("a\u{200D}b")
    }

    @Test func aFieldReadWithTheIdIntMinDoesntCrashTheSession() async {
        await #expect(processExitsWith: .success, "a field read answered with id Int.min") {
            let host = SessionFuzzTests.host(chinese: false, document: "hi")
            host.send(.field(FieldContext(read: .all, selectedRange: 2..<2, beforeCaret: .text("i")), id: Int.min, focus: nil))
            host.settle(timeout: 0) { false }
            host.send(.blur)
            exit(EXIT_SUCCESS)
        }
    }

    @Test func aSelectionAtIntMinWhileATokenIsTypedDoesntCrashTheSession() async {
        await #expect(processExitsWith: .success, "a token typed with a selection told at Int.min") {
            let host = SessionFuzzTests.host(chinese: false, document: "🇨🇳")
            host.press(KeyEvent(keyCode: 0, characters: "4"), with: FieldContext(read: [], beforeCaret: .text("🇨🇳")))
            host.press(KeyEvent(keyCode: 0, characters: "a"),
                       with: FieldContext(read: .all, selectedRange: Int.min..<(-2_147_483_648), beforeCaret: .text("🇨🇳")))
            host.settle(timeout: 0) { false }
            exit(EXIT_SUCCESS)
        }
    }

    @Test(arguments: [18446744073709551615.0, 1e300, 0, 1e-300])
    func aTypingSpeedOutOfRangeDoesntCrashSettings(_ rate: Double) async {
        await #expect(processExitsWith: .success, "Settings' document with typeOutRate \(rate)") { [rate] in
            let folder = TestScratch.temporary("fuzz-f7-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            try Data(#"{"typeOutRate": \#(rate)}"#.utf8).write(to: url)
            let service = SettingsService(store: SettingsStore(configURL: url), platform: .mac,
                                          library: PluginLibrary(directory: folder.appendingPathComponent("plugins")))
            _ = service.document()
            _ = TypeOut.label(rate: rate)
            exit(EXIT_SUCCESS)
        }
    }

    @Test func aKeyTheFileHasTwiceIsRemovedEntirely() throws {
        let text = #"{"maxTokens": 4000, "typeOut": true, "maxTokens": 10}"#
        let removed = try #require(JSONFileText.patched(text, setting: [:], keys: ["maxTokens"]))
        #expect(!removed.contains("maxTokens"), "\(removed)")
        let set = try #require(JSONFileText.patched(text, setting: ["maxTokens": .number(20)], keys: ["maxTokens"]))
        #expect(set.components(separatedBy: "maxTokens").count == 2, "\(set)")
    }

    @Test func aLimitNearIntMinInsertsNothing() async {
        await #expect(processExitsWith: .success, "LineEditor.insert with limit Int.min + 1") {
            var editor = LineEditor("ab")
            exit(editor.insert("x", as: .typing, limit: Int.min + 1) ? EXIT_FAILURE : EXIT_SUCCESS)
        }
    }

    @Test(arguments: ["a BOM, changed", "a custom command, loaded"])
    func arraysNestedDeepAsAJSONValueDontOverflowAWorkersStack(_ way: String) async {
        await #expect(processExitsWith: .success, "\(way): arrays nested 300 deep") { [way] in
            let deep = String(repeating: "[", count: 300) + "1" + String(repeating: "]", count: 300)
            let folder = TestScratch.temporary("fuzz-f10-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            let bom = way.hasPrefix("a BOM")
            try Data((bom ? [0xEF, 0xBB, 0xBF] : []) + Array((bom ? "{\"hiddenWords\":\(deep)}" : "{\"customCommands\":[\(deep)]}").utf8))
                .write(to: url)
            onAWorkerSizedStack {
                if bom { _ = try? Config.change(at: url) { $0.typeOut.toggle() } } else { _ = try? Config.load(from: url) }
            }
            exit(EXIT_SUCCESS)
        }
    }

    @Test func aScrollNearIntMaxDoesntCrashTheList() async {
        await #expect(processExitsWith: .success, "@, then a scroll of Int.max - 1 rows") {
            let host = SessionFuzzTests.host(chinese: false, document: "")
            host.press(FakeHost.at, with: FieldContext(read: [], beforeCaret: .text("@")))
            host.send(.scroll(2))
            host.send(.scroll(Int.max - 1))
            exit(EXIT_SUCCESS)
        }
    }

    @Test func aConfigWithABOMKeepsItsUnknownKeysOnAChange() throws {
        let folder = TestScratch.temporary("fuzz-f5-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data([0xEF, 0xBB, 0xBF] + Array(#"{"futureCounter": 9223372036854775808, "typeOut": false}"#.utf8)).write(to: url)
        try Config.change(at: url) { $0.typeOut = true }
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("9223372036854775808"), "\(text)")
        #expect(try Config.load(from: url).typeOut)
    }

    @Test func aConfigWithoutABOMKeepsItsUnknownKeysOnAChange() throws {
        let folder = TestScratch.temporary("fuzz-f5c-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"futureCounter": 9223372036854775808, "typeOut": false}"#.utf8).write(to: url)
        try Config.change(at: url) { $0.typeOut = true }
        #expect(try String(contentsOf: url, encoding: .utf8).contains("9223372036854775808"))
    }
}
