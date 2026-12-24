import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct FuzzUTF32Tests {
    typealias Trigger = FuzzReviewTests.Trigger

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

    static func read(_ data: Data) -> AIConfig.JSONValue? {
        (try? OutsideJSON.object(with: data)).flatMap(AIConfig.JSONValue.init)
    }

    @Test(arguments: Trigger.allCases, Encoding.allCases)
    func deepUTF32AfterATriggerIsRefused(_ trigger: Trigger, _ encoding: Encoding) {
        let depth = OutsideJSON.maximumDepth + 1
        let arrays = encoding.bytes(FuzzReviewTests.deep(after: trigger, depth: depth, objects: false))
        #expect(!OutsideJSON.isShallow(arrays), "arrays nested \(depth) deep pass isShallow")
        #expect(throws: (any Error).self, "arrays nested \(depth) deep are read") { try OutsideJSON.object(with: arrays) }
        let objects = encoding.bytes(FuzzReviewTests.deep(after: trigger, depth: 600, objects: true))
        #expect(!OutsideJSON.isShallow(objects), "objects nested 600 deep pass isShallow")
    }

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

    @Test(arguments: Trigger.allCases, Encoding.allCases)
    func aShallowUTF32ConfigPassesTheDepthCheck(_ trigger: Trigger, _ encoding: Encoding) {
        let bytes = encoding.bytes(FuzzReviewTests.bracketsText(trigger))
        #expect(OutsideJSON.isShallow(bytes), "a shallow UTF-32 config refused as too deep")
    }

    static let readEverywhere: [Encoding] = [.bigEndianWithBOM, .littleEndian, .bigEndian]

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
