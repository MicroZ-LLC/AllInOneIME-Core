import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// The review of PR #21 (0.7.9/decoder-fuzz) at 953b5c7: "Existing UTF-32 configs load but can no longer be saved"
// (AIConfigFile.swift:22). Written by the test author for the implementer (AGENTS.md rules 11, 19 and 20).
//
// How it goes today: a config file saved as UTF-32 loads (`Config.load`: Foundation's reader takes UTF-32 BE with its
// mark, and without a mark both byte orders; FuzzUTF32Tests.readEverywhere), but every change to it goes through
// `AIConfig.patchingFile`, whose `JSONFileText.text` tells only UTF-16 and reads anything else as UTF-8 (UTF-32 LE
// without a mark it even takes for UTF-16 LE): `JSONFileText.scan` finds no "{" and the change throws "can't be
// changed in place", the setting stays as it was and Settings says "Couldn't save". The previous release wrote such a
// file whole.
//
// What these tests ask: a UTF-32 config that loads is changed as a UTF-16 one is (ConfigUTF16Tests): its text
// patched in place and written as UTF-8 without a mark, byte for byte what the same change makes of the same text saved
// as UTF-8. One that doesn't load on this platform (UTF-32 LE with its mark, FF FE 00 00, which Foundation's
// `JSONDecoder` takes for UTF-16 LE's mark) isn't changed: the change throws and the file stays as it is.

struct Round5UTF32ConfigSaveTests {
    typealias Encoding = FuzzUTF32Tests.Encoding

    /// ConfigUTF16Tests' text: CR LF, a tab, a large integer, a character beyond the BMP, escaped quotes, keys in an
    /// order of its own and keys this version doesn't know.
    static let text = ConfigUTF16Tests.text
    static let typingOut = ConfigUTF16Tests.typingOut

    func file(_ data: Data) throws -> URL {
        let folder = TestScratch.temporary("round5-utf32-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try data.write(to: url)
        return url
    }

    /// What `change` makes of `text` saved as UTF-8.
    func asUTF8(after change: (URL) throws -> Void) throws -> Data {
        let url = try file(Data(Self.text.utf8))
        try change(url)
        return try Data(contentsOf: url)
    }

    func shown(_ url: URL) -> String {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self).debugDescription } ?? "no file"
    }

    /// Whether the config loader reads `text` saved as `encoding` on this platform.
    func loads(_ encoding: Encoding) throws -> Bool {
        (try? Config.load(from: file(encoding.bytes(Self.text)))) != nil
    }

    /// Which of them load (passes today): the two the review names, BE with a mark, and both without one, on every
    /// platform; LE with a mark on none (its reader is `JSONDecoder`).
    @Test(arguments: Encoding.allCases)
    func whichOfThemLoad(_ encoding: Encoding) throws {
        #expect(try loads(encoding) == FuzzUTF32Tests.readEverywhere.contains(encoding))
        if try loads(encoding) {
            #expect(try Config.load(from: file(encoding.bytes(Self.text))) == Config.load(from: file(Data(Self.text.utf8))))
        }
    }

    /// A switch changed from the input menu (`Config.change`): written in place, as UTF-8; a second change then
    /// changes the UTF-8 file as any other. One that doesn't load: the change throws, the file as it was.
    @Test(arguments: Encoding.allCases)
    func aMenuChangeIsSaved(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        guard try loads(encoding) else {
            #expect(throws: (any Error).self) { try Config.change(at: url) { $0.typeOut = true } }
            #expect(try Data(contentsOf: url) == encoding.bytes(Self.text))
            return
        }
        #expect(throws: Never.self, "\(encoding): the change wasn't saved") { try Config.change(at: url) { $0.typeOut = true } }
        #expect(try Data(contentsOf: url) == Data(Self.typingOut.utf8), "\(shown(url))")
        #expect(try Config.load(from: url).typeOut)
        try Config.change(at: url) { $0.maxTokens = 5000 }
        #expect(try Config.load(from: url).maxTokens == 5000)
    }

    /// Settings saves two changes (`SettingsStore.save`): no error, and the file is the UTF-8 one's after the same save.
    @Test(arguments: FuzzUTF32Tests.readEverywhere)
    func settingsSavesIt(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        let store = SettingsStore(configURL: url)
        #expect(store.loadError == nil && store.canSave, "the control: it loads")
        store.config.typeOut = true
        store.config.maxTokens = 5000
        store.save()
        #expect(store.saveError == nil && store.failedSaves == 0, "\(encoding): \(store.saveError ?? "")")
        let saved = try asUTF8 { url in
            let twin = SettingsStore(configURL: url)
            twin.config.typeOut = true
            twin.config.maxTokens = 5000
            twin.save()
        }
        #expect(try Data(contentsOf: url) == saved, "\(shown(url))")
    }

    /// The patch every change goes through (`AIConfig.patchingFile`), a key this version doesn't know set; and an
    /// English word learned into it (`EnglishWords.write`, a key added after the last one).
    @Test(arguments: FuzzUTF32Tests.readEverywhere)
    func thePatchAndALearnedWordAreWritten(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        #expect(throws: Never.self) { try AIConfig.patchingFile(at: url) { $0["futureFlag"] = .bool(true) } }
        let patched = try asUTF8 { try AIConfig.patchingFile(at: $0) { $0["futureFlag"] = .bool(true) } }
        #expect(try Data(contentsOf: url) == patched, "\(shown(url))")

        let other = try file(encoding.bytes(Self.text))
        #expect((try? EnglishWords.write([.learn("frobnicate")], at: other)) == true, "\(encoding): the word wasn't learned")
        let learned = try asUTF8 { try EnglishWords.write([.learn("frobnicate")], at: $0) }
        #expect(try Data(contentsOf: other) == learned, "\(shown(other))")
    }

    /// The patcher's text (`JSONFileText.text`) of a UTF-32 file that loads: the text, as UTF-16's is.
    @Test(arguments: FuzzUTF32Tests.readEverywhere)
    func thePatchersTextIsTheText(_ encoding: Encoding) {
        #expect(JSONFileText.text(of: encoding.bytes(Self.text)) == Self.text)
    }

    /// A change that changes nothing writes nothing (passes today): the file stays UTF-32, byte for byte.
    @Test(arguments: Encoding.allCases)
    func aChangeThatChangesNothingLeavesItAsItIs(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        guard try loads(encoding) else { return }
        try Config.change(at: url) { $0.typeOut = false }
        #expect(try Data(contentsOf: url) == encoding.bytes(Self.text))
    }
}
