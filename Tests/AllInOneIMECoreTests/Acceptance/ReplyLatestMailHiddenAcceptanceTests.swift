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

    static func header(of user: String) throws -> String {
        let lines = user.components(separatedBy: "\n")
        return lines[try #require(lines.lastIndex(of: "to Ann"), "no header: \(user)") - 1]
    }

    static func line(of user: String) -> String? { user.components(separatedBy: "\n").first { $0.hasPrefix("The user is: ") } }

    static func page(_ name: String = "Alex Example", _ address: String = address) -> PageContext {
        Mail.mail(Mail.ann + "\n\(name) <\(address)>\nto Ann\n" + Rig.body)
    }

    @Test(arguments: Mail.Way.allCases, [address, "Alex@Example.com"])
    func theAddressesOfThePageAreHiddenInEveryRequest(_ way: Mail.Way, _ written: String) async throws {
        let prompt = try Mail.ask(Self.page("Alex Example", written), way).prompt
        let bodies = await Rig.Service.anthropic.bodies(prompt, setting: 1000, hiding: [])
        Self.expectHidden([Self.address, "ann@example.com"], in: bodies, requests: 2)
        for (user, body) in zip(Self.users(in: bodies), bodies) {
            #expect(try Self.placeholders(in: Self.header(of: user)).count == 1, "\(user)")
            #expect(try Self.line(of: user) == nil && Rig.times(Mail.rule(way), in: user) == 1, "\(user)")
            #expect(Rig.Service.anthropic.limit(in: body) == 2000)
        }
    }

    @Test(arguments: Mail.Way.allCases, ["Alex Example", "Alex & Co"])
    func theUsersNameAndAddressFromTheSettingsAreHiddenAsInThePage(_ way: Mail.Way, _ name: String) async throws {
        let prompt = try Mail.ask(Self.page(name), way, names: "\(name), \(Self.address)").prompt
        for turns in [[], Rig.turns(["shorter", "write to \(Self.address)"])] {
            let bodies = await Rig.Service.anthropic.bodies(prompt, hiding: [name], turns: turns)
            Self.expectHidden([Self.address, name, MessageDaysAcceptanceTests.escaped(name)], in: bodies, requests: 2)
            for user in Self.users(in: bodies) {
                let line = try #require(Self.line(of: user), "the user isn't named: \(user)"), hidden = Self.placeholders(in: line)
                #expect(try hidden.count == 2 && hidden == Self.placeholders(in: Self.header(of: user)), "\(user)")
            }
        }
    }

    @Test func noNameOrAddressOfThePageIsLogged() async throws {
        let (name, address) = ("Zanthor Quill", "zanthor@example.com"), heard = Locked<[String]>(initialState: [])
        let stop = CoreLog.listen { line in heard.withLock { $0.append(line) } }
        defer { stop() }
        let page = Mail.mail(Mail.ann + "\n\(name) <\(address)>\nto Ann\n" + Rig.body, title: "Hi - \(address) - Mail")
        let taking = YourNameAcceptanceTests.Taking(
            request: AskRowsRig.Request("reply", "这个怎么回", pinyin: "zhegezenmehui"),
            context: FrontContext(app: "Google Chrome", source: .page(page)),
            chip: "Page: Hi - \(address) - Mail · this thread", app: FrontContextOffAcceptanceTests.chrome)
        let sent = try #require(await YourNameAcceptanceTests.send(taking, config: YourNameAcceptanceTests.config(nil)), "nothing was sent")
        #expect(sent.prompt.contains(Rig.asks) && sent.prompt.contains(address), "the premise: \(sent.prompt)")
        let lines = heard.withLock { $0 }
        #expect(lines.contains { $0.contains("@reply") }, "the premise: the log is heard")
        for line in lines { #expect(!line.lowercased().contains("zanthor") && !line.contains("Quill"), "\(line)") }
    }
}
