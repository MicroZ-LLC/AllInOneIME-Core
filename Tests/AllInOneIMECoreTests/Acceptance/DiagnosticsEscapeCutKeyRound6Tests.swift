import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 6 (fix round): the independent review of Core #15 at 86a52e1, its first 🛑
// ("A cap that splits an escape can leave most of a short key visible", `CredentialMask.swift:90`). Written by the test
// author, an agent separate from the implementer.
//
// Round 5's fix masks, just before the cap's "…", a start of a credential of 4 characters or more, in each reading
// `CredentialMask` takes (as written, JSON escapes undone, percent-encoding undone). A key the server echoes with a
// character escaped (`q7Wm2R%2F` for "q7Wm2R/", `q7Wm2R\/`, `q7Wm2R\u002F`, or every character escaped) can be cut by the
// cap (`BedrockClient.capped`: 300 for a message or a raw body, 100 for a type) INSIDE that escape: the text ends
// "q7Wm2R%…" or "q7Wm2R\u00…". No reading decodes the half escape, so no reading ends with a start of the key just
// before "…", and the 4 to 6 characters of the key before the escape are shown (and logged in the description).
//
// Decided: what is shown or logged of the error never holds a prefix of 4 characters or more of the configured key, in any
// reading (`R4Key.readings`), wherever the cap splits the key's written form; masked, not dropped ("***" where it was).
// Cases start where at least 4 of the key's characters are written before the cap (literal or escaped).
//
// Controls (pass today): the same written forms cut BETWEEN two escapes (round 5's fix reads those), and the whole written
// key before the cap.

@Suite struct DiagnosticsEscapeCutKeyRound6Tests {
    typealias R5 = DiagnosticsCutKeyRound5Tests

    /// A key as the server writes it: each of its characters as itself or as an escape.
    struct Form: Sendable {
        /// Unique: a case finds its form by it.
        let name: String
        let key: String
        /// The written units, one per character of `key`.
        let units: [String]
        /// Only where a JSON escape stays as it came: the raw body shown as it came (a message is decoded JSON).
        let rawOnly: Bool

        var written: String { units.joined() }

        /// The written length after each unit.
        var boundaries: [Int] {
            var total = 0
            return units.map { total += $0.count; return total }
        }

        /// The characters of the written form that may be left before the cap: from 4 whole units of the key on, short
        /// of the whole.
        var lefts: ClosedRange<Int> { boundaries[3]...(written.count - 1) }
        /// Where the cap lands inside an escape.
        var inside: [Int] { lefts.filter { !boundaries.contains($0) } }
        /// Where the cap lands between two units.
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

    /// The review's key: 7 characters, the last one ("/") escaped.
    static let seven = "q7Wm2R/"
    /// 7 characters, "/" in the middle.
    static let middle = "q7Wm/Rt"
    /// 12 characters, "/" sixth: 5 literal characters before the escape.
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

    /// Round 5's paths (`DiagnosticsCutKeyRound5Tests.paths`) a form is echoed on: every one for percent-encoding, the raw
    /// body for a JSON escape.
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

        /// The written key starting `left` characters before the cap.
        var reply: DXStub.Reply { path.reply(form.written, path.cap - left) }
    }

    /// One request through `ChatClient` (the provider's temperature 0.7; a 401 or an error event is no temperature
    /// refusal), the key the request carries `form.key`; no prefix of 4 or more of it shown or logged, "***" where it was.
    static func expectNoStart(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let item = try Case(name)
        let rig = R5.Rig(item.provider, replies: [item.reply])
        let (text, error) = await rig.ask(key: item.form.key)
        #expect(text.isEmpty, "\(name): answered \(text)", sourceLocation: sourceLocation)
        R5.expectCut(error, key: item.form.key, name, sourceLocation: sourceLocation)
    }

    // MARK: - The cap inside an escape (fail today)

    /// The review's case and every other split inside an escape: the literal characters before it are shown today.
    @Test(arguments: cases(\.inside))
    func aCapInsideAnEscapeLeavesNoStartOfTheKey(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    // MARK: - Controls (pass today)

    /// The same written forms cut between two units: round 5 reads the start of the key there.
    @Test(arguments: cases(\.between))
    func aCapBetweenEscapesLeavesNoStartOfTheKey(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    /// The whole written key before the cap: masked, every form and path.
    @Test(arguments: cases { [$0.written.count + 2] })
    func theWholeWrittenKeyBeforeTheCapIsMasked(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }
}
