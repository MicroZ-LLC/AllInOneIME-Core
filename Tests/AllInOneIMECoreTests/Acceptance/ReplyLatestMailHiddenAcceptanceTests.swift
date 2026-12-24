import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextSwitchedOn())
struct ReplyLatestMailHiddenAcceptanceTests {
    typealias Mail = ReplyLatestMailRig
    typealias Rig = ReplyOwnLastRig

    static let address = "alex@example.com"

    static func users(in bodies: [String]) -> [String] {
        bodies.map { AutocompleteChatSend.text((AutocompleteChatSend.json($0)["messages"] as? [[String: Any]])?.first?["content"]) }
    }

    static func placeholders(in text: String) -> [String] { text.matches(of: /\[[A-Z]+_[0-9]+\]/).map { String($0.output) } }

    static func expectHidden(_ values: [String], in bodies: [String], requests: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(bodies.count == requests, "\(bodies.count) requests", sourceLocation: sourceLocation)
        for body in bodies {
            for value in values {
                #expect(body.range(of: value, options: .caseInsensitive) == nil, "\(value) was sent: \(body)", sourceLocation: sourceLocation)
            }
        }
    }

    static func lines(of user: String) throws -> (user: String, header: String) {
        let lines = user.components(separatedBy: "\n")
        let line = try #require(lines.first { $0.hasPrefix("The user is: ") }, "the user isn't named: \(user)")
        let to = try #require(lines.lastIndex(of: "to Ann"), "no header: \(user)")
        return (line, lines[to - 1])
    }

    @Test(arguments: Mail.Way.allCases, ["alex@example.com", "Alex@Example.com"])
    func theAddressOfTheUserIsHiddenInTheLineThatNamesThem(_ way: Mail.Way, _ written: String) async throws {
        let page = Mail.mail(Mail.ann + "\nAlex Example <\(written)>\nto Ann\n" + Rig.body)
        let bodies = await Rig.Service.anthropic.bodies(try Mail.ask(page, way).prompt, hiding: [])
        Self.expectHidden([Self.address, "ann@example.com"], in: bodies, requests: 2)
        for user in Self.users(in: bodies) {
            let (line, header) = try Self.lines(of: user), hidden = Self.placeholders(in: line)
            #expect(hidden.count == 1 && hidden == Self.placeholders(in: header), "\(line)\n\(header)")
            #expect(line.contains("Alex Example"), "\(line)")
        }
    }

    @Test(arguments: Mail.Way.allCases, ["Alex Example", "Alex & Co"])
    func aHiddenWordThatIsTheUsersNameIsHiddenInThatLineToo(_ way: Mail.Way, _ name: String) async throws {
        let page = Mail.mail(Mail.ann + "\n\(name) <\(Self.address)>\nto Ann\n" + Rig.body)
        for names in ["", name] {
            let bodies = await Rig.Service.anthropic.bodies(try Mail.ask(page, way, names: names).prompt, hiding: [name])
            Self.expectHidden([Self.address, name, MessageDaysAcceptanceTests.escaped(name)], in: bodies, requests: 2)
            for user in Self.users(in: bodies) {
                let (line, header) = try Self.lines(of: user), hidden = Self.placeholders(in: line)
                #expect(hidden.count == 2 && hidden == Self.placeholders(in: header), "\(line)\n\(header)")
            }
        }
    }

    @Test(arguments: Mail.Way.allCases)
    func aRefinementHidesThemInEveryMessage(_ way: Mail.Way) async throws {
        let prompt = try Mail.ask(Mail.mail(Mail.ann + "\n" + Mail.own), way).prompt
        let bodies = await Rig.Service.anthropic.bodies(prompt, hiding: ["Alex Example"], turns: Rig.turns(["shorter", "write to \(Self.address)"]))
        Self.expectHidden([Self.address, "Alex Example"], in: bodies, requests: 2)
        for user in Self.users(in: bodies) {
            let (line, header) = try Self.lines(of: user)
            #expect(Self.placeholders(in: line).count == 2 && Self.placeholders(in: line) == Self.placeholders(in: header), "\(line)\n\(header)")
        }
    }

    @Test func neitherNameNorAddressIsLogged() async throws {
        let (name, address) = ("Zanthor Quill", "zanthor@example.com"), heard = Locked<[String]>(initialState: [])
        let stop = CoreLog.listen { line in heard.withLock { $0.append(line) } }
        defer { stop() }
        let page = Mail.mail(Mail.ann + "\n\(name) <\(address)>\nto Ann\n" + Rig.body, title: "Hi - \(address) - Mail")
        let taking = YourNameAcceptanceTests.Taking(
            request: AskRowsRig.Request("reply", "这个怎么回", pinyin: "zhegezenmehui"),
            context: FrontContext(app: "Google Chrome", source: .page(page)),
            chip: "Page: Hi - \(address) - Mail · this thread", app: FrontContextOffAcceptanceTests.chrome)
        let sent = try #require(await YourNameAcceptanceTests.send(taking, config: YourNameAcceptanceTests.config(nil)), "nothing was sent")
        #expect(sent.prompt.contains(ScreenshotFollowUpTests.sentence("window")) && sent.prompt.contains(address), "the premise: \(sent.prompt)")
        let lines = heard.withLock { $0 }
        #expect(lines.contains { $0.contains("@reply") }, "the premise: the log is heard")
        for line in lines { #expect(!line.lowercased().contains("zanthor") && !line.contains("Quill"), "\(line)") }
    }
}
