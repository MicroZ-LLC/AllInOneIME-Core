import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct DiagnosticsEscapeCutKeyRound6Tests {
    typealias R5 = DiagnosticsCutKeyRound5Tests

    struct Form: Sendable {
        let name: String
        let key: String
        let units: [String]
        let rawOnly: Bool

        var written: String { units.joined() }

        var boundaries: [Int] {
            var total = 0
            return units.map { total += $0.count; return total }
        }

        var lefts: ClosedRange<Int> { boundaries[3]...(written.count - 1) }
        var inside: [Int] { lefts.filter { !boundaries.contains($0) } }
        var between: [Int] { lefts.filter { boundaries.contains($0) } }
    }

    static func plain(_ key: String) -> [String] { key.map(String.init) }
    static func percent(_ character: Character, lowercase: Bool = false) -> String {
        R4Key.percentEncoded(String(character), every: true, lowercase: lowercase)
    }
    static func unicode(_ character: Character, lowercase: Bool = false) -> String {
        let value = character.unicodeScalars.first!.value
        return #"\u"# + String(format: lowercase ? "%04x" : "%04X", value)
    }

    static let seven = "q7Wm2R/"
    static let middle = "q7Wm/Rt"
    static let twelve = "Lp4Zx/8Vn3Kb"

    static let forms: [Form] = [
        Form(name: "7, last %2F", key: seven, units: plain("q7Wm2R") + [percent("/")], rawOnly: false),
        Form(name: "7, last %2f", key: seven, units: plain("q7Wm2R") + [percent("/", lowercase: true)], rawOnly: false),
        Form(name: "7, middle %2F", key: middle, units: plain("q7Wm") + [percent("/")] + plain("Rt"), rawOnly: false),
        Form(name: "12, sixth %2F", key: twelve, units: plain("Lp4Zx") + [percent("/")] + plain("8Vn3Kb"), rawOnly: false),
        Form(name: "7, every character %", key: seven, units: seven.map { percent($0) }, rawOnly: false),
        Form(name: "7, last JSON slash", key: seven, units: plain("q7Wm2R") + [#"\/"#], rawOnly: true),
        Form(name: "7, last JSON u002F", key: seven, units: plain("q7Wm2R") + [unicode("/")], rawOnly: true),
        Form(name: "7, last JSON u002f", key: seven, units: plain("q7Wm2R") + [unicode("/", lowercase: true)], rawOnly: true),
        Form(name: "7, every character JSON u", key: seven, units: seven.map { unicode($0) }, rawOnly: true),
    ]

    static func paths(_ form: Form) -> [R5.Path] { R5.paths.filter { !form.rawOnly || $0.name == "raw body" } }

    static func cases(_ lefts: (Form) -> [Int]) -> [String] {
        forms.flatMap { form in
            paths(form).flatMap { path in
                [Provider.anthropic, .openai].flatMap { provider in
                    lefts(form).map { "\(form.name) / \(path.name) / \(provider.rawValue) / \($0) written left" }
                }
            }
        }
    }

    struct Case {
        let form: Form
        let path: R5.Path
        let provider: Provider
        let left: Int

        init(_ name: String) throws {
            let parts = name.components(separatedBy: " / ")
            form = try #require(DiagnosticsEscapeCutKeyRound6Tests.forms.first { $0.name == parts[0] })
            path = try #require(R5.paths.first { $0.name == parts[1] })
            provider = try #require(Provider(rawValue: parts[2]))
            left = try #require(Int(parts[3].prefix { $0.isNumber }))
        }

        var reply: DXStub.Reply { path.reply(form.written, path.cap - left) }
    }

    static func expectNoStart(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let item = try Case(name)
        let rig = R5.Rig(item.provider, replies: [item.reply])
        let (text, error) = await rig.ask(key: item.form.key)
        #expect(text.isEmpty, "\(name): answered \(text)", sourceLocation: sourceLocation)
        R5.expectCut(error, key: item.form.key, name, sourceLocation: sourceLocation)
    }

    @Test(arguments: cases(\.inside))
    func aCapInsideAnEscapeLeavesNoStartOfTheKey(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    @Test(arguments: cases(\.between))
    func aCapBetweenEscapesLeavesNoStartOfTheKey(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    @Test(arguments: cases { [$0.written.count + 2] })
    func theWholeWrittenKeyBeforeTheCapIsMasked(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }
}
