import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Round5UTF32ConfigSaveTests {
    typealias Encoding = FuzzUTF32Tests.Encoding

    static let text = ConfigUTF16Tests.text
    static let typingOut = ConfigUTF16Tests.typingOut

    func file(_ data: Data) throws -> URL {
        let folder = TestScratch.temporary("round5-utf32-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try data.write(to: url)
        return url
    }

    func asUTF8(after change: (URL) throws -> Void) throws -> Data {
        let url = try file(Data(Self.text.utf8))
        try change(url)
        return try Data(contentsOf: url)
    }

    func shown(_ url: URL) -> String {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self).debugDescription } ?? "no file"
    }

    func loads(_ encoding: Encoding) throws -> Bool {
        (try? Config.load(from: file(encoding.bytes(Self.text)))) != nil
    }

    @Test(arguments: Encoding.allCases)
    func whichOfThemLoad(_ encoding: Encoding) throws {
        #expect(try loads(encoding) == FuzzUTF32Tests.readEverywhere.contains(encoding))
        if try loads(encoding) {
            #expect(try Config.load(from: file(encoding.bytes(Self.text))) == Config.load(from: file(Data(Self.text.utf8))))
        }
    }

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

    @Test(arguments: FuzzUTF32Tests.readEverywhere)
    func thePatchersTextIsTheText(_ encoding: Encoding) {
        #expect(JSONFileText.text(of: encoding.bytes(Self.text)) == Self.text)
    }

    @Test(arguments: Encoding.allCases)
    func aChangeThatChangesNothingLeavesItAsItIs(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        guard try loads(encoding) else { return }
        try Config.change(at: url) { $0.typeOut = false }
        #expect(try Data(contentsOf: url) == encoding.bytes(Self.text))
    }
}
