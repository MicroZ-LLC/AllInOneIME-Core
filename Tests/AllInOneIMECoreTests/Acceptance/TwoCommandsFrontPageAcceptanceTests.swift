import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, FrontContextOn())
struct TwoCommandsFrontPageAcceptanceTests {
    typealias Front = FrontContextAcceptanceTests

    enum Place: CaseIterable, Sendable {
        case page, window

        var context: FrontContext { self == .page ? Front.page : Front.window }
        var chip: String { self == .page ? "Page: Quarterly results" : "Notes: window text, 4 lines" }
        var line: String { self == .page ? "Revenue rose 4% (\(Front.marker))" : "Bread \(Front.marker)" }
    }

    enum Part: Sendable {
        case keys(String)
        case pinyin(String)

        func write(in field: Front.Field) {
            switch self {
            case let .keys(keys): field.type(keys)
            case let .pinyin(letters): field.write(pinyin: letters)
            }
        }
    }

    struct Request: Sendable, CustomTestStringConvertible {
        let parts: [Part]
        let draft: String
        var english = true
        var pointers: [String] { english ? ["this page", "this"] : ["这个", "上面"] }
        var testDescription: String { draft }

        static let both = [
            Request(parts: [.keys("@translate @improve this page")], draft: "@translate @improve this page"),
            Request(parts: [.keys("@improve @translate this page")], draft: "@improve @translate this page"),
            Request(parts: [.keys("@translate this page @improve ")], draft: "@translate this page @improve "),
            Request(parts: [.keys("@improve this page @translate ")], draft: "@improve this page @translate "),
            Request(parts: [.keys("@translate @improve "), .pinyin("zhege")], draft: "@translate @improve 这个", english: false),
            Request(parts: [.keys("@improve @translate "), .pinyin("zhege")], draft: "@improve @translate 这个", english: false),
            Request(parts: [.keys("@translate "), .pinyin("zhege"), .keys("@improve ")], draft: "@translate 这个@improve ", english: false),
            Request(parts: [.keys("@improve "), .pinyin("zhege"), .keys("@translate ")], draft: "@improve 这个@translate ", english: false),
        ]
        static let one = [
            Request(parts: [.keys("@translate this page")], draft: "@translate this page"),
            Request(parts: [.keys("@improve this page")], draft: "@improve this page"),
            Request(parts: [.keys("@translate "), .pinyin("zhege")], draft: "@translate 这个", english: false),
        ]
    }

    static func sent(_ request: Request, _ place: Place, sourceLocation: SourceLocation = #_sourceLocation) async throws -> AppleModelRequest {
        let field = Front.Field(Front.Shell(place.context), english: request.english)
        request.parts.forEach { $0.write(in: field) }
        try #require(field.host.composer.draft == request.draft, "the premise: \(field.host.composer.draft)", sourceLocation: sourceLocation)
        let read = await field.settle(5) { field.header.contains(place.chip) }
        #expect(read, "\(place) is not read: \(field.header)", sourceLocation: sourceLocation)
        #expect(field.shell.asks == 1, "\(place): asked \(field.shell.asks) times", sourceLocation: sourceLocation)
        let sent = try #require(await field.returnSends(timeout: 5), "\(place): nothing was sent", sourceLocation: sourceLocation)
        #expect(sent.prompt.contains(place.line), "\(place): \(sent.prompt)", sourceLocation: sourceLocation)
        for pointer in request.pointers {
            #expect(!sent.prompt.contains(pointer), "\(place): \"\(pointer)\" was sent as a text: \(sent.prompt)", sourceLocation: sourceLocation)
        }
        #expect(!sent.prompt.contains("@"), "\(place): a command's name was sent: \(sent.prompt)", sourceLocation: sourceLocation)
        return sent
    }

    @Test(arguments: Request.both, Place.allCases)
    func bothCommandsWorkOnTheWindowInFront(_ request: Request, _ place: Place) async throws {
        let instructions = try await Self.sent(request, place).instructions
        for preset in PresetCommand.allCases {
            #expect(instructions.contains(preset.defaultPrompt(language: "en")), "not told to \(preset): \(instructions)")
        }
    }

    @Test(arguments: Request.one, Place.allCases)
    func oneCommandWorksOnTheWindowInFront(_ request: Request, _ place: Place) async throws {
        let instructions = try await Self.sent(request, place).instructions
        let told = PresetCommand.allCases.filter { instructions.contains($0.defaultPrompt(language: "en")) }
        let named = String(request.draft.dropFirst().prefix { $0 != " " })
        #expect(told.map(\.defaultName) == [named], "\(instructions)")
    }
}
