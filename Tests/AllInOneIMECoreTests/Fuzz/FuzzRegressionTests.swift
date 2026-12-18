import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Plan row 14 (G9): what the fuzz suites (ConfigFuzzTests, ManifestFuzzTests, RangeFuzzTests, SessionFuzzTests,
// WireFuzzTests) found, each as the smallest input that shows it, written by the test author for the implementer
// (AGENTS.md rules 11 and 20). They fail today. Each trap runs in a child process (an exit test): it fails its test,
// not the run. The fuzz suites leave these inputs out until they are fixed (FUZZ_KNOWN=1 puts them back in).

/// Runs `body` on a thread with a 512 KB stack, the size of a dispatch queue's or Swift concurrency's worker threads
/// (the main thread's is 8 MB), and waits for it.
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
    /// `{"key": {"x": {"x": … 1 … }}}`, objects nested `depth` deep under `key`.
    static func nestedObjects(under key: String, depth: Int) -> Data {
        Data(("{\"\(key)\":" + String(repeating: "{\"x\":", count: depth) + "1" + String(repeating: "}", count: depth) + "}").utf8)
    }

    // MARK: - F1. JSON objects nested ~500 deep overflow a worker thread's stack

    /// F1. A config.json (or extension.json) whose value is objects nested 600 deep: read on a thread with a worker's
    /// stack (512 KB), each reader of the file says it can't be read, or ignores the value, without a trap. (Fails today:
    /// the child dies of a stack overflow, SIGBUS, in Foundation's `JSONSerialization.jsonObject` (`newJSONObject` ↔
    /// `newJSONValue`), which recurses once per level and runs out of a 512 KB stack near 500 levels of objects before
    /// its own depth limit; arrays as deep don't. `JSONDecoder` (Config.load) reads the same file fine. The core calls
    /// `JSONSerialization.jsonObject` on bytes from outside in ~30 places: `ConfigFile.uiLanguage`,
    /// `Doctor.configFindings`, `AIConfig.patchingFile` / `JSONFileText.patched`, `ExtensionBundle.read`,
    /// `ScriptCommand.argument`, a script's output (`ScriptOutput`), iCloud sync's files, HTTP answers…)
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

    /// The control (passes today): objects nested 300 deep, and arrays nested 20,000 deep, read on the same stack.
    @Test func shallowerObjectsAndDeepArraysAreRead() {
        let objects = Self.nestedObjects(under: "voiceLimitMinutes", depth: 300)
        let arrays = Data(("{\"x\":" + String(repeating: "[", count: 20000) + "1" + String(repeating: "]", count: 20000) + "}").utf8)
        onAWorkerSizedStack {
            _ = try? JSONSerialization.jsonObject(with: objects)
            _ = try? JSONSerialization.jsonObject(with: arrays)
        }
    }

    // MARK: - F2. A selection that starts below 0

    /// F2. `SessionText.selectionNotReplaced` with a selection whose range starts below 0 (a field's report the shell
    /// didn't filter): nil (it can't be told), no trap. (Fails today: the child dies of an arithmetic overflow,
    /// `Int.max - start` in `readFromStart`, SessionText.swift, added by Audit A's fix for ranges near Int.max.) The Mac's
    /// FieldReading drops a negative location and the Wire's `ctx.sel` needs one ≥ 0, so no shell is known to send it
    /// today; the function itself still traps on any `Range<Int>` it is given. Found by RangeFuzzTests, case 3.
    /// (The overflow is `count <= Int.max - start` at SessionText.swift:107.)
    @Test(arguments: [-2, -1, Int.min / 2, Int.min])
    func aSelectionStartingBelowZeroIsNotTold(_ start: Int) async {
        await #expect(processExitsWith: .success, "selectionNotReplaced with a selection at \(start)") { [start] in
            let selection = Composer.Selection(text: "我们", range: start..<1)
            let told = SessionText.selectionNotReplaced(selection, by: "") { _ in nil }
            exit(told == nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    // MARK: - F3. A hidden word that is a zero-width joiner

    /// F3. Hiding sensitive information with a custom word that is (or holds) a zero-width joiner, in a text with an
    /// emoji made of several joined (a family): the text is hidden, no trap. (Fails today: the child dies of an uncaught
    /// NSInvalidArgumentException, "-[__NSCFString replaceCharactersInRange:withString:]: Range or index out of bounds",
    /// in `Redaction.hide` (`out.replaceCharacters(in: item.range, …)`): the matches found in the folded text map back
    /// (`Folded.original`) to ranges of the original that overlap, and replacing them from the end runs past it.) The
    /// custom words are the user's (Settings, config.json's `redaction.customWords`, iCloud sync); the text is what they
    /// typed or selected for an AI command. Found by RangeFuzzTests' text scanners, case 1005.
    @Test(arguments: [["\u{200D}"], ["\u{202E}", "\u{200D}"]], ["👨‍👩‍👧‍👦", "#\u{0}İ +1 415 555 0100👨‍👩‍👧‍👦café"])
    func aZeroWidthJoinerAsAHiddenWordDoesntCrashHiding(_ words: [String], _ text: String) async {
        await #expect(processExitsWith: .success, "hiding \(words) in \(text.debugDescription)") { [words, text] in
            guard var redaction = Redaction(RedactionSettings(enabled: true, customWords: words)) else { exit(EXIT_FAILURE) }
            let hidden = redaction.hide(text)
            exit(redaction.restore(hidden) == text ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    /// The control (passes today): one joiner between two letters, and the word with a joiner in a text without one.
    @Test func aJoinerBetweenLettersIsHidden() throws {
        var redaction = try #require(Redaction(RedactionSettings(enabled: true, customWords: ["\u{200D}"])))
        #expect(redaction.hide("plain text") == "plain text")
        _ = redaction.hide("a\u{200D}b")
    }

    // MARK: - F4. A field read's id of Int.min

    /// F4. The answer to a field read (`SessionEvent.field`) with the id Int.min: the session takes it or drops it, no
    /// trap. (Fails today: the child dies of an arithmetic overflow, `-id` in `InputSession.fieldRead`,
    /// InputSession+PasswordField.swift, where a negative id is a suggestions pause's.) The id is the session's own,
    /// echoed by the shell, so only a shell's bug sends it; still a number from outside the core, the one the fuzz found
    /// that traps the session. Found by SessionFuzzTests, case 211, shrunk to this one event.
    @Test func aFieldReadWithTheIdIntMinDoesntCrashTheSession() async {
        await #expect(processExitsWith: .success, "a field read answered with id Int.min") {
            let host = SessionFuzzTests.host(chinese: false, document: "hi")
            host.send(.field(FieldContext(read: .all, selectedRange: 2..<2, beforeCaret: .text("i")), id: Int.min, focus: nil))
            host.settle(timeout: 0) { false }
            host.send(.blur)
            exit(EXIT_SUCCESS)
        }
    }

    // MARK: - F6. A selection near Int.min while a token is typed

    /// F6. Two keys typed in English (a token: "4a") with the field telling a selected range that starts at Int.min: the
    /// keys go in, no trap. (Fails today: the child dies of an arithmetic overflow, `selected.lowerBound -
    /// before.utf16.count` in `InputSession.suggestionsPlaceToken`, InputSession+Suggestions.swift:666; the check
    /// `start >= 0` comes after it.) The range is the shell's report of the field (the Mac's AX selected range, the Wire's
    /// `ctx.sel`, which the Wire takes only ≥ 0); found by SessionFuzzTests, case 1820 of the 100,000 run, shrunk to these
    /// two keys.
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

    // MARK: - F7. A typing speed past Int's range (or 0) in config.json

    /// F7. A config.json whose `typeOutRate` is past Int's range, 0, or so small that a character takes longer than
    /// Int's range of seconds: Settings shows its document (the label of the speed), no trap. (Fails today: the child
    /// dies of "Double value cannot be converted to Int", `Int(rate.rounded())` / `Int(seconds.rounded())` in
    /// `TypeOut.label(rate:)`, Settings/SettingsText.swift:265-267, which `SettingsSchema` calls for the field's status;
    /// `AIConfigText.rate`, AIConfigText.swift:113-115, is the same code. The decoder takes any Double and doesn't clamp
    /// it; Doctor calls it out of range, but Settings traps first.) Found by ConfigFuzzTests, case 11632 of the 100,000
    /// run (`"typeOutRate": 18446744073709551615`).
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

    // MARK: - F8. A key a config.json has twice

    /// F8. A config.json that has a key twice (a hand edit pasted a line in), the key then removed or set (Restore
    /// Default, or any change through `JSONFileText.patched`): no copy of it is left, so what the file says afterwards is
    /// what was asked. (Fails today: the patch removes or changes one of the two, the other stays, and the file reads
    /// as the one left: a Restore Default that restores nothing.) Not a crash: found by ConfigFuzzTests' patcher
    /// property in the 100,000 run (cases 8354, 25721, 42546, 63897).
    @Test func aKeyTheFileHasTwiceIsRemovedEntirely() throws {
        let text = #"{"maxTokens": 4000, "typeOut": true, "maxTokens": 10}"#
        let removed = try #require(JSONFileText.patched(text, setting: [:], keys: ["maxTokens"]))
        #expect(!removed.contains("maxTokens"), "\(removed)")
        let set = try #require(JSONFileText.patched(text, setting: ["maxTokens": .number(20)], keys: ["maxTokens"]))
        #expect(set.components(separatedBy: "maxTokens").count == 2, "\(set)")
    }

    // MARK: - F9. A line editor's limit near Int.min

    /// F9. `LineEditor.insert` with a limit near Int.min, in a text with characters: nothing goes in, no trap. (Fails
    /// today: the child dies of an arithmetic overflow, `limit - (text.count - place.count)` at LineEditor.swift:73.)
    /// Its callers pass a constant (`refineLimit`), so no user input reaches it today; the function itself traps on a
    /// value its signature allows. Found by RangeFuzzTests' line editor, case 103, shrunk to one insert.
    @Test func aLimitNearIntMinInsertsNothing() async {
        await #expect(processExitsWith: .success, "LineEditor.insert with limit Int.min + 1") {
            var editor = LineEditor("ab")
            exit(editor.insert("x", as: .typing, limit: Int.min + 1) ? EXIT_FAILURE : EXIT_SUCCESS)
        }
    }

    // MARK: - F10. Arrays nested ~300 deep, as AIConfig.JSONValue

    /// F10. Two ways a config.json with a value nested 300 deep (arrays; JSONDecoder's own limit is 512) reaches
    /// `AIConfig.JSONValue`, on a worker's stack: the file starts with a BOM and a setting is changed (`Config.change`:
    /// the patch in place fails on the BOM (F5), so `AIConfig.patchingFile` writes the whole file, AIConfig.swift:556-569:
    /// `JSONValue.init` from `JSONSerialization` and its encoding, one call per level), or a custom command that isn't an
    /// object (kept unread as a `JSONValue`, `Config.unreadCustomCommands`: `JSONValue.init(from:)`,
    /// AIConfig.swift:646-660, which tries each type in turn at each level). No trap. (Fails today: SIGBUS, a stack
    /// overflow; the same value read by `ConfigFile.uiLanguage`, `Doctor` or a `Config.change` without the BOM is fine.)
    /// Found by ConfigFuzzTests, case 14246 of the 100,000 run (a BOM, then `{"hiddenWords":[[[…1…]]]}`).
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

    // MARK: - F11. A scroll of steps near Int.max

    /// F11. The wheel over One @'s list (typed "@") by 2 rows, then by Int.max - 1 (`SessionEvent.scroll`, the rows the
    /// shell counted): the highlight stops at the last row, no trap. (Fails today: the child dies of an arithmetic
    /// overflow, `current + steps` in `moveOneAtHighlight`, Composer+OneAt.swift:161; `scrollPalette`'s
    /// `paletteHighlighted + steps`, Composer+Wheel.swift:38, is the same.) Found by SessionFuzzTests, case 5370 of the
    /// 100,000 run, shrunk to these three steps.
    @Test func aScrollNearIntMaxDoesntCrashTheList() async {
        await #expect(processExitsWith: .success, "@, then a scroll of Int.max - 1 rows") {
            let host = SessionFuzzTests.host(chinese: false, document: "")
            host.press(FakeHost.at, with: FieldContext(read: [], beforeCaret: .text("@")))
            host.send(.scroll(2))
            host.send(.scroll(Int.max - 1))
            exit(EXIT_SUCCESS)
        }
    }

    // MARK: - F5. A config.json that starts with a BOM, changed in place

    /// F5. A config.json that starts with a UTF-8 BOM (Windows' Notepad writes one), changed by one setting
    /// (`Config.change`, as the input menu or Settings saves): the keys this version doesn't know keep their text, a large
    /// integer stays one. (Fails today: `JSONFileText.scan` doesn't skip the BOM, so the file isn't patched in place but
    /// written whole (`AIConfig.patchingFile`'s fallback): 9223372036854775808 comes back as 9.223372036854776e+18, and
    /// the file's order and formatting are lost.) Not a crash: found by ConfigFuzzTests' unknown-keys property (cases 8,
    /// 1344, 1378).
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

    /// The control (passes today): the same file without the BOM is patched in place.
    @Test func aConfigWithoutABOMKeepsItsUnknownKeysOnAChange() throws {
        let folder = TestScratch.temporary("fuzz-f5c-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"futureCounter": 9223372036854775808, "typeOut": false}"#.utf8).write(to: url)
        try Config.change(at: url) { $0.typeOut = true }
        #expect(try String(contentsOf: url, encoding: .utf8).contains("9223372036854775808"))
    }
}
