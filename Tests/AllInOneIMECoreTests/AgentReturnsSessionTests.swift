import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AgentReturnsSessionTests {
    @Test(arguments: [true, false])
    func whatWasHiddenFromClaudeIsKeptForItsResultWhateverTheApp(inSlack: Bool) async throws {
        let world = KRWorld(language: "en")
        world.config.claudeInBackground = true
        world.config.redaction = RedactionSettings(enabled: true)
        let rig = KRRig(world, app: inSlack ? AgentReturnsTests.slack : "com.apple.Notes")
        let (sent, shown) = (Box(), Box())
        rig.host.session.services.startAgent = { prompt in
            sent.add(prompt)
            return "9b90f24f"
        }
        rig.host.session.services.showInAgentReply = { id, hidden in shown.add(id + ": " + hidden.restore("Ask [EMAIL_1].")) }
        rig.host.session.services.keepAgentPlace = { _ in { _ in shown.add("kept") } }
        rig.host.type("@agent is ann@example.com right")
        rig.host.fieldTold(FieldTicket(element: 1, place: AgentReturnsTests.ann))
        rig.host.press(FakeHost.enter)
        #expect(await rig.host.settled { !sent.all.isEmpty && shown.all.count == (inSlack ? 2 : 1) })
        #expect(sent.all.first?.hasPrefix("is [EMAIL_1] right") == true, "\(sent.all)")
        #expect(shown.all == (inSlack ? ["kept"] : []) + ["9b90f24f: Ask ann@example.com."])
    }

    @Test(arguments: [true, false])
    func askingInSlackKeepsThePlace(_ told: Bool) async throws {
        let world = KRWorld(language: "en")
        world.config.claudeInBackground = true
        let rig = KRRig(world, app: AgentReturnsTests.slack)
        let (sent, kept) = (Box(), Box())
        var (places, composing): ([AgentPlace], [Bool]) = ([], [])
        rig.host.session.services.startAgent = { prompt in
            sent.add(prompt)
            return "9b90f24f"
        }
        rig.host.session.services.keepAgentPlace = { place in
            places.append(place)
            composing.append(rig.host.composer.isComposing)
            return { id in kept.add(id) }
        }
        rig.host.type("@agent why did it fail")
        if told { rig.host.fieldTold(FieldTicket(element: 1, place: AgentReturnsTests.ann)) }
        rig.host.press(FakeHost.enter)
        #expect(await rig.host.settled { !sent.all.isEmpty && (!told || !kept.all.isEmpty) })
        let prompt = try #require(sent.all.first)
        #expect(prompt.contains("why did it fail") && prompt.contains(AgentPlace.request) == told)
        #expect(places.map(\.place) == (told ? [AgentReturnsTests.ann] : []) && kept.all == (told ? ["9b90f24f"] : []))
        #expect(!composing.contains(true) && !rig.host.composer.isComposing, "the box is looked at right after asking")
    }

    @Test(arguments: [true, false])
    func onlyWhatWillHappenIsPromised(_ comesBack: Bool) async throws {
        let world = KRWorld(language: "en")
        world.config.claudeInBackground = true
        let rig = KRRig(world, app: AgentReturnsTests.slack)
        let sent = Box()
        let back: @Sendable (String) -> Void = { _ in }
        rig.host.session.services.startAgent = { prompt in
            sent.add(prompt)
            return "9b90f24f"
        }
        rig.host.session.services.keepAgentPlace = { _ in comesBack ? back : nil }
        rig.host.type("@agent why did it fail")
        rig.host.fieldTold(FieldTicket(element: 1, place: AgentReturnsTests.ann))
        let before = rig.host.outputs.count
        rig.host.press(FakeHost.enter)
        #expect(await rig.host.settled { !sent.all.isEmpty })
        let said = rig.host.outputs.dropFirst(before).compactMap { if case let .notice(text) = $0 { text } else { nil } }
        #expect(said == [comesBack ? AgentPlace.started : rig.host.composer.messages.startedInBackground])
    }

    @Test(arguments: [("com.apple.Notes", true), ("com.apple.Notes", false), (AgentReturnsTests.slack, true)])
    func theSpotIsMarkedAsItIsAskedWhateverTheApp(app: String, starts: Bool) async throws {
        let world = KRWorld(language: "en")
        world.config.claudeInBackground = true
        let rig = KRRig(world, app: app)
        let told = Box()
        rig.host.session.services.startAgent = { _ in
            told.add("started")
            guard starts else { throw SessionServicesError.unsupported }
            return "9b90f24f"
        }
        rig.host.session.services.keepAgentPlace = { _ in { _ in } }
        rig.host.session.services.markAgentSpot = {
            told.add("marked")
            return { id in told.add(id) }
        }
        rig.host.type("@agent why did it fail")
        rig.host.fieldTold(FieldTicket(element: 1, place: AgentReturnsTests.ann))
        rig.host.press(FakeHost.enter)
        #expect(await rig.host.settled { told.all.count == (starts ? 3 : 2) })
        #expect(told.all == ["marked", "started"] + (starts ? ["9b90f24f"] : []), "the user may be elsewhere by the time it has started")
    }

    private final class Box: Sendable {
        private let texts = Locked(initialState: [String]())
        var all: [String] { texts.withLock { $0 } }
        func add(_ text: String) { texts.withLock { $0.append(text) } }
    }
}
