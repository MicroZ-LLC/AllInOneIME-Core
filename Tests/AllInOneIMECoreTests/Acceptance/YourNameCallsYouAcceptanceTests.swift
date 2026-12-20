import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct YourNameCallsYouAcceptanceTests {
    typealias Named = YourNameAcceptanceTests
    typealias Rig = AskRowsRig
    typealias Request = AskRowsRig.Request

    static let names = "Alex Example, alexe"

    static func missing(_ line: String, names: String = names) -> [String] {
        let lower = line.lowercased()
        var missing: [String] = []
        if !line.contains(names) { missing.append("the names") }
        if !line.contains("\"you\"") { missing.append("\"you\"") }
        if !lower.contains("never") { missing.append("never") }
        if !["answer", "reply", "response", "respond"].contains(where: lower.contains) { missing.append("the answer") }
        if line.unicodeScalars.contains(where: { (0x3000...0x9FFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }) {
            missing.append("English only")
        }
        return missing
    }

    @Test func theLineSaysWhoTheUserIsAndToCallThemYou() throws {
        let line = try #require(Prompt.yourName(Self.names), "no line for a name")
        #expect(Self.missing(line).isEmpty, "missing \(Self.missing(line)): \(line)")
    }

    @Test(arguments: ["alexe", "Alex Example,alexe"])
    func theLineHasTheNamesAsEntered(names: String) throws {
        let line = try #require(Prompt.yourName(names), "no line for \(names)")
        #expect(Self.missing(line, names: names).isEmpty, "missing \(Self.missing(line, names: names)): \(line)")
    }

    @Test func theNamesAreTrimmedAndNoNameHasNoLine() throws {
        #expect(Prompt.yourName("  Alex Example, alexe \n") == Prompt.yourName(Self.names))
        for blank in ["", "   ", " \t\n "] {
            #expect(Prompt.yourName(blank) == nil, "a line for \"\(blank)\"")
        }
    }

    @Test(arguments: Named.askRequests)
    func withWhatsInFront_theRequestCarriesTheLineOnce(request: Request) async throws {
        let line = try #require(Prompt.yourName(Self.names))
        let sent = try #require(try await Named.ask(request, row: Rig.second, config: Named.config(Self.names)), "nothing sent")
        #expect(sent.prompt.contains(Rig.windowLine), "the window's text didn't go: \(Named.shown(sent))")
        #expect(Named.occurrences(of: line, in: sent) == 1, "the line \(Named.occurrences(of: line, in: sent)) times: \(Named.shown(sent))")
        #expect(Self.missing(line).isEmpty, "missing \(Self.missing(line)): \(line)")
    }

    @Test func withWhatsInFront_theLineIsInEnglishWhateverTheInterfaceLanguage() async throws {
        let line = try #require(Prompt.yourName(Self.names))
        let field = Named.Field(Named.Shell(Named.Suite.window), config: Named.config(Self.names, uiLanguage: "zh"))
        Request("", "总结下这个", pinyin: "zongjiexiazhege").write(field)
        try #require(Rig.texts(field).first == "问 AI · 带上眼前的内容", "not first: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 }, "the window wasn't read")
        Rig.move(field, to: 0)
        field.press(FakeHost.enter)
        await field.settle { !field.model.requests.isEmpty }
        let sent = try #require(field.model.requests.first, "nothing sent: \(Rig.shown(field))")
        #expect(Named.occurrences(of: line, in: sent) == 1, "\(Named.shown(sent))")
        #expect(Self.missing(line).isEmpty, "missing \(Self.missing(line)): \(line)")
    }

    @Test(arguments: Named.taking)
    func commandsThatTakeTheWindow_carryTheLineOnce(taking: Named.Taking) async throws {
        let line = try #require(Prompt.yourName(Self.names, asReply: taking.asReply))
        let sent = try #require(await Named.send(taking, config: Named.config(Self.names)), "nothing sent")
        #expect(sent.prompt.contains(Named.Suite.marker), "the window's text didn't go: \(Named.shown(sent))")
        #expect(Named.occurrences(of: line, in: sent) == 1, "the line \(Named.occurrences(of: line, in: sent)) times: \(Named.shown(sent))")
        if taking.asReply {
            #expect(line.contains(Self.names) && line.contains("write the replies as the user") && !line.contains("\"you\""), "\(line)")
        } else {
            #expect(Self.missing(line).isEmpty, "missing \(Self.missing(line)): \(line)")
        }
    }
}
