import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The review of a2a4454 (the depth check reads UTF-16 as UTF-16): UTF-32, which Foundation's JSON readers read too, is
// still misread by `OutsideJSON.isShallow` (OutsideJSON.swift:34). Written by the test author for the implementer
// (AGENTS.md rules 11, 19 and 20); the texts are FuzzReviewTests' (R1). They fail today. A trap runs in a child process
// (an exit test, as FuzzRegressionTests' do): it fails its test, not the run.
//
// How it is misread today: UTF-32 BE, with its mark (00 00 FE FF) or without, and UTF-32 LE with its mark (FF FE 00 00)
// are scanned byte by byte (`utf16Units` is nil for them); UTF-32 LE without a mark (7B 00 00 00 …) is read as UTF-16
// LE (its second byte is a NUL, its first isn't). Either way, in a string, the NUL after a backslash takes the escape
// (BE: 00 00 00 5C 00 00 00 22; LE: 5C 00 00 00 22 00 00 00), so an escaped quote ends the string; and read byte by
// byte, a character with a byte 22 (丢, U+4E22: 00 00 4E 22, or 22 4E 00 00) does too. Foundation's readers read them
// as UTF-32: by the mark, or without one by the NULs of the first four bytes (00 00 00 xx BE, xx 00 00 00 LE); all but
// FF FE 00 00 on every platform (`readEverywhere`).

struct FuzzUTF32Tests {
    typealias Trigger = FuzzReviewTests.Trigger

    /// The ways UTF-32 is told, by its mark or without one.
    enum Encoding: String, CaseIterable, Codable, Sendable, CustomTestStringConvertible {
        case bigEndianWithBOM = "UTF-32 BE with a BOM (00 00 FE FF)"
        case littleEndianWithBOM = "UTF-32 LE with a BOM (FF FE 00 00)"
        case littleEndian = "UTF-32 LE without a BOM"
        case bigEndian = "UTF-32 BE without a BOM"

        var testDescription: String { rawValue }

        func bytes(_ text: String) -> Data {
            let big = self == .bigEndianWithBOM || self == .bigEndian
            let mark: [UInt8] = switch self {
            case .bigEndianWithBOM: [0, 0, 0xFE, 0xFF]
            case .littleEndianWithBOM: [0xFF, 0xFE, 0, 0]
            case .littleEndian, .bigEndian: []
            }
            return Data(mark + text.unicodeScalars.flatMap { scalar -> [UInt8] in
                let value = scalar.value
                let bytes = [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
                return big ? bytes : bytes.reversed()
            })
        }
    }

    /// The controls: the same texts in UTF-8, and in UTF-16 each way the loader reads it (ConfigUTF16Tests.Encoding).
    enum Control: Sendable, CustomTestStringConvertible {
        case utf8
        case utf16(ConfigUTF16Tests.Encoding)

        static let allCases = [Control.utf8] + ConfigUTF16Tests.Encoding.allCases.map(Control.utf16)

        var testDescription: String {
            switch self {
            case .utf8: "UTF-8"
            case let .utf16(encoding): encoding.rawValue
            }
        }

        func bytes(_ text: String) -> Data {
            switch self {
            case .utf8: Data(text.utf8)
            case let .utf16(encoding): encoding.bytes(text)
            }
        }
    }

    /// What a text reads as through `OutsideJSON.object` (Foundation's `JSONSerialization`), nil when refused.
    static func read(_ data: Data) -> AIConfig.JSONValue? {
        (try? OutsideJSON.object(with: data)).flatMap(AIConfig.JSONValue.init)
    }

    // MARK: - Deep UTF-32 passes the depth check

    /// UTF-32 nested past the limit after a string that holds `trigger` is refused by the depth check, as the same text
    /// in UTF-8 or UTF-16 is (`theSameTextsInUTF8AndUTF16AreReadAsTheyAre`): arrays 65 deep, so `OutsideJSON.object`
    /// throws, and objects 600 deep. (Fails today, "passes isShallow": after the misread end of the string, each bracket
    /// is taken as inside one, at any depth; `JSONSerialization` then reads the 65 levels. Passes today for 丢 in UTF-32
    /// LE without a BOM only: read as UTF-16 LE, 丢 is one unit and the text has no backslash.)
    @Test(arguments: Trigger.allCases, Encoding.allCases)
    func deepUTF32AfterATriggerIsRefused(_ trigger: Trigger, _ encoding: Encoding) {
        let depth = OutsideJSON.maximumDepth + 1
        let arrays = encoding.bytes(FuzzReviewTests.deep(after: trigger, depth: depth, objects: false))
        #expect(!OutsideJSON.isShallow(arrays), "arrays nested \(depth) deep pass isShallow")
        #expect(throws: (any Error).self, "arrays nested \(depth) deep are read") { try OutsideJSON.object(with: arrays) }
        let objects = encoding.bytes(FuzzReviewTests.deep(after: trigger, depth: 600, objects: true))
        #expect(!OutsideJSON.isShallow(objects), "objects nested 600 deep pass isShallow")  // not parsed here: see below
    }

    /// What the hidden nesting does: a config.json in UTF-32 with objects nested 600 deep after an escaped quote, read by
    /// `OutsideJSON.object`, by Settings' first look (`ConfigFile.uiLanguage`) and by Doctor on a thread with a worker's
    /// stack (512 KB): refused or read, no trap. (Fails today on macOS: the check lets it through, and the child dies of
    /// a stack overflow, SIGBUS, in `JSONSerialization`, as in FuzzRegressionTests F1; not for UTF-32 LE with a BOM,
    /// which macOS's `JSONSerialization` refuses at once, `readEverywhere`. Passes on Linux, whose `JSONSerialization`
    /// stops at its own depth limit, 512, first.)
    @Test(arguments: Encoding.allCases)
    func deepUTF32AfterAnEscapedQuoteDoesntOverflowAWorkersStack(_ encoding: Encoding) async {
        await #expect(processExitsWith: .success, "\(encoding): objects 600 deep after an escaped quote") { [encoding] in
            let data = encoding.bytes(FuzzReviewTests.deep(after: .escapedQuote, depth: 600, objects: true))
            let url = try FuzzReviewTests.file(data)
            onAWorkerSizedStack {
                _ = try? OutsideJSON.object(with: data)
                _ = ConfigFile.uiLanguage(from: url)
                _ = Doctor.configFindings(data: data, error: nil, config: .default, language: "en")
            }
            exit(EXIT_SUCCESS)
        }
    }

    // MARK: - Shallow UTF-32 is refused

    /// A config file saved as UTF-32, shallow: one string holds `trigger`, another 64 opening brackets (FuzzReviewTests'
    /// `bracketsText`). The depth check passes it. (Fails today: the check takes `trigger` for the end of its string and
    /// the 64 brackets for nesting, and refuses the file as too deep. Passes today for 丢 in UTF-32 LE without a BOM, as
    /// above.)
    @Test(arguments: Trigger.allCases, Encoding.allCases)
    func aShallowUTF32ConfigPassesTheDepthCheck(_ trigger: Trigger, _ encoding: Encoding) {
        let bytes = encoding.bytes(FuzzReviewTests.bracketsText(trigger))
        #expect(OutsideJSON.isShallow(bytes), "a shallow UTF-32 config refused as too deep")
    }

    /// The UTF-32 that Foundation's readers read on every platform: all but UTF-32 LE with a BOM, whose FF FE both
    /// readers on macOS (`JSONSerialization`, `JSONDecoder`) and `JSONDecoder` on Linux take for UTF-16 LE's mark, and
    /// then refuse the text (only Linux's `JSONSerialization` reads it as UTF-32). Whether it should be read is not this
    /// test's to say: refused, it is safe either way.
    static let readEverywhere: [Encoding] = [.bigEndianWithBOM, .littleEndian, .bigEndian]

    /// That file loads: `OutsideJSON.object` reads it as the same text in UTF-8, Settings' first look finds its
    /// language, and `Config.load` gives what the UTF-8 file gives. (Fails today: the depth check refuses it, so the
    /// reads are nil and the load throws. Passes today for 丢 in UTF-32 LE without a BOM, as above.)
    @Test(arguments: Trigger.allCases, readEverywhere)
    func aShallowUTF32ConfigLoads(_ trigger: Trigger, _ encoding: Encoding) throws {
        let text = FuzzReviewTests.bracketsText(trigger)
        let bytes = encoding.bytes(text)
        let read = Self.read(bytes)
        #expect(read != nil, "OutsideJSON.object refuses it")
        #expect(read == Self.read(Data(text.utf8)))
        let url = try FuzzReviewTests.file(bytes)
        #expect(ConfigFile.uiLanguage(from: url) == "zh-Hans")
        let loaded = try? Config.load(from: url)
        #expect(loaded != nil, "the config doesn't load")
        #expect(try loaded == Config.load(from: FuzzReviewTests.file(Data(text.utf8))))
    }

    // MARK: - The controls

    /// The controls (pass today): the same texts in UTF-8 and in UTF-16 (each way the loader reads it) are told as they
    /// are: deep is refused, shallow is read, as the UTF-8 is.
    @Test(arguments: Trigger.allCases, Control.allCases)
    func theSameTextsInUTF8AndUTF16AreReadAsTheyAre(_ trigger: Trigger, _ control: Control) throws {
        let arrays = control.bytes(FuzzReviewTests.deep(after: trigger, depth: OutsideJSON.maximumDepth + 1, objects: false))
        #expect(!OutsideJSON.isShallow(arrays))
        #expect(throws: (any Error).self) { try OutsideJSON.object(with: arrays) }
        #expect(!OutsideJSON.isShallow(control.bytes(FuzzReviewTests.deep(after: trigger, depth: 600, objects: true))))

        let text = FuzzReviewTests.bracketsText(trigger)
        let bytes = control.bytes(text)
        #expect(OutsideJSON.isShallow(bytes))
        let read = Self.read(bytes)
        #expect(read != nil)
        #expect(read == Self.read(Data(text.utf8)))
        let url = try FuzzReviewTests.file(bytes)
        #expect(ConfigFile.uiLanguage(from: url) == "zh-Hans")
        #expect(try Config.load(from: url) == Config.load(from: FuzzReviewTests.file(Data(text.utf8))))
    }
}
