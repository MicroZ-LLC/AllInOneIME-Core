import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ConfigUTF16Tests {
    enum Encoding: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case bigEndianWithBOM = "UTF-16 BE with a BOM"
        case littleEndianWithBOM = "UTF-16 LE with a BOM"
        case littleEndian = "UTF-16 LE without a BOM"
        case bigEndian = "UTF-16 BE without a BOM"

        var testDescription: String { rawValue }

        func bytes(_ text: String) -> Data {
            let big = self == .bigEndianWithBOM || self == .bigEndian
            let mark: [UInt8] = switch self {
            case .bigEndianWithBOM: [0xFE, 0xFF]
            case .littleEndianWithBOM: [0xFF, 0xFE]
            case .littleEndian, .bigEndian: []
            }
            return Data(mark + ConfigUTF16Tests.utf16(Array(text.utf16), bigEndian: big))
        }
    }

    static func utf16(_ units: [UInt16], bigEndian: Bool) -> [UInt8] {
        units.flatMap { bigEndian ? [UInt8($0 >> 8), UInt8($0 & 0xFF)] : [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
    }

    static let text = [
        "{",
        #"  "typeOut" : false,"#,
        #"  "maxTokens": 4000,"#,
        #"  "futureKey" : 12345678901234567890,"#,
        #"  "futureNote" : "中文 🙂 \"quoted\"","#,
        #"  "futureRatio" : 2.50,"#,
        "\t" + #""futureObject" : {"z": 1e2, "a": [-0.0, null]}"#,
        "}",
        "",
    ].joined(separator: "\r\n")

    static let typingOut = text.replacingOccurrences(of: #""typeOut" : false"#, with: #""typeOut" : true"#)

    func file(_ data: Data) throws -> URL {
        let folder = TestScratch.temporary("config-utf16-\(UUID().uuidString)", isDirectory: true)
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

    @Test(arguments: Encoding.allCases)
    func theLoaderReadsEachAsItReadsUTF8(_ encoding: Encoding) throws {
        let config = try Config.load(from: try file(encoding.bytes(Self.text)))
        #expect(try config == Config.load(from: file(Data(Self.text.utf8))))
        #expect(!config.typeOut && config.maxTokens == 4000)
    }

    @Test(arguments: Encoding.allCases)
    func aMenuChangeIsWrittenInPlaceAsUTF8(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        #expect(try Config.change(at: url) { $0.typeOut = true }.typeOut)
        #expect(try Data(contentsOf: url) == Data(Self.typingOut.utf8), "\(shown(url))")
        let written = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        #expect(written.contains(#""futureKey" : 12345678901234567890,"#) && written.contains("中文 🙂"), "\(shown(url))")
        #expect(try Config.load(from: url).typeOut)

        try Config.change(at: url) { $0.maxTokens = 5000 }
        let twice = try asUTF8 { url in
            try Config.change(at: url) { $0.typeOut = true }
            try Config.change(at: url) { $0.maxTokens = 5000 }
        }
        #expect(try Data(contentsOf: url) == twice, "\(shown(url))")
        #expect(try Config.load(from: url).maxTokens == 5000)
    }

    @Test(arguments: Encoding.allCases)
    func settingsSavesIt(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        let store = SettingsStore(configURL: url)
        #expect(store.loadError == nil && store.canSave)
        store.config.typeOut = true
        store.config.maxTokens = 5000
        store.save()
        #expect(store.saveError == nil && store.failedSaves == 0, "\(store.saveError ?? "")")
        #expect(store.config.typeOut && store.config.maxTokens == 5000)
        let saved = try asUTF8 { url in
            let twin = SettingsStore(configURL: url)
            twin.config.typeOut = true
            twin.config.maxTokens = 5000
            twin.save()
        }
        #expect(try Data(contentsOf: url) == saved, "\(shown(url))")
        #expect(try Config.load(from: url) == store.config)
    }

    @Test(arguments: Encoding.allCases)
    func theAssistantAppliesItAndUndoesIt(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        let now = Date()
        let applied = try AIConfig.applying([.flag(.typeOut, true)], at: url, now: now)
        #expect(applied.count == 1)
        #expect(try Data(contentsOf: url) == Data(Self.typingOut.utf8), "\(shown(url))")
        let undone = try AIConfig.undoing(applied, at: url, now: now)
        #expect(undone?.undone == 1 && undone?.skipped == [])
        #expect(try Data(contentsOf: url) == Data(Self.text.utf8), "\(shown(url))")
    }

    @Test(arguments: Encoding.allCases)
    func anEnglishWordIsLearnedIntoIt(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        #expect(try EnglishWords.write([.learn("frobnicate")], at: url))
        let learned = try asUTF8 { try EnglishWords.write([.learn("frobnicate")], at: $0) }
        #expect(try Data(contentsOf: url) == learned, "\(shown(url))")
        #expect(try Config.load(from: url).englishWords.contains("frobnicate"))
    }

    @Test(arguments: Encoding.allCases)
    func theFilesPatchSetsAKey(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        try AIConfig.patchingFile(at: url) { $0["futureFlag"] = .bool(true) }
        let patched = try asUTF8 { try AIConfig.patchingFile(at: $0) { $0["futureFlag"] = .bool(true) } }
        #expect(try Data(contentsOf: url) == patched, "\(shown(url))")
    }

    @Test(arguments: Encoding.allCases)
    func aChangeThatChangesNothingLeavesItAsItIs(_ encoding: Encoding) throws {
        let url = try file(encoding.bytes(Self.text))
        try Config.change(at: url) { $0.typeOut = false }
        _ = try AIConfig.applying([.flag(.typeOut, false)], at: url)
        #expect(try Data(contentsOf: url) == encoding.bytes(Self.text))
    }

    @Test(arguments: [false, true])
    func aUTF8FileIsChangedAsBefore(withBOM: Bool) throws {
        let mark: [UInt8] = withBOM ? [0xEF, 0xBB, 0xBF] : []
        let url = try file(Data(mark + Array(Self.text.utf8)))
        try Config.change(at: url) { $0.typeOut = true }
        #expect(try Data(contentsOf: url) == Data(mark + Array(Self.typingOut.utf8)), "\(shown(url))")
    }

    enum Garbage: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case markAlone = "a UTF-16 BOM alone"
        case utf8AfterAMark = "UTF-8 after a UTF-16 BOM"
        case loneSurrogate = "a lone surrogate in a string, UTF-16 LE"
        case loneSurrogateBigEndian = "a lone surrogate in a string, UTF-16 BE"
        case cutOff = "UTF-16 BE cut off inside the object, an odd number of bytes"
        case notJSON = "UTF-16 LE that isn't JSON"
        case utf16AfterAUTF8Mark = "UTF-16 LE after a UTF-8 BOM"

        var testDescription: String { rawValue }

        var bytes: Data {
            let text = ConfigUTF16Tests.text
            var lone = Array(#"{"typeOut" : false, "futureNote" : "aXb"}"#.utf16)
            lone[lone.firstIndex(of: UInt16(UInt8(ascii: "X")))!] = 0xD800
            switch self {
            case .markAlone: return Data([0xFE, 0xFF])
            case .utf8AfterAMark: return Data([0xFF, 0xFE] + Array(text.utf8))
            case .loneSurrogate: return Data([0xFF, 0xFE] + ConfigUTF16Tests.utf16(lone, bigEndian: false))
            case .loneSurrogateBigEndian: return Data([0xFE, 0xFF] + ConfigUTF16Tests.utf16(lone, bigEndian: true))
            case .cutOff:
                let whole = Encoding.bigEndianWithBOM.bytes(text)
                return whole.prefix(whole.count / 2 | 1)
            case .notJSON:
                return Data([0xFF, 0xFE] + ConfigUTF16Tests.utf16(Array(#"{ "typeOut" : fals"#.utf16), bigEndian: false))
            case .utf16AfterAUTF8Mark: return Data([0xEF, 0xBB, 0xBF]) + Encoding.littleEndian.bytes(text)
            }
        }
    }

    @Test(arguments: Garbage.allCases)
    func aFileThatIsntValidIsNeverWritten(_ garbage: Garbage) throws {
        let url = try file(garbage.bytes)
        #expect(throws: (any Error).self) { try Config.load(from: url) }
        #expect(throws: ConfigError.self) { try Config.change(at: url) { $0.typeOut = true } }
        #expect(throws: ConfigError.self) { try AIConfig.applying([.flag(.typeOut, true)], at: url) }
        #expect(throws: (any Error).self) { try EnglishWords.write([.learn("frobnicate")], at: url) }
        #expect(throws: (any Error).self) { try AIConfig.patchingFile(at: url) { $0["futureFlag"] = .bool(true) } }
        let store = SettingsStore(configURL: url)
        #expect(store.loadError != nil && !store.canSave)
        store.config.typeOut = true
        store.save()
        #expect(try Data(contentsOf: url) == garbage.bytes)
    }
}
