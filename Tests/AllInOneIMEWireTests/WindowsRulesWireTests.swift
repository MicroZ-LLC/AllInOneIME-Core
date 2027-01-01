@testable import AllInOneIMECore
import AllInOneIMETestSupport
@testable import AllInOneIMEWire
import Foundation
import Testing

private final class RulesHost: WireHost, @unchecked Sendable {
    let engine = FakeEngine()
    let queue = TestQueue()
    let searched = Locked<[String]>(initialState: [])
    var hasSearched: Bool { searched.withLock { !$0.isEmpty } }
    var (owns, panes) = (true, Set<UInt64>())
    var (launched, words, notices): ([[String]], [String], [String]) = ([], [], [])
    var config = Config.default
    var kept: Input?

    init() {
        config.uiLanguage = "en"
        (config.inputLanguages, config.defaultInput) = ([.chinese, .english], .english)
        config.customCommands = [CustomCommand(name: "sh", type: .terminal, summary: "Run", argv: ["run", "{input}"])]
        engine.dictionary = ["women": ["我们"]]
    }

    func services(for session: ComposerSession) -> SessionServices {
        var services = SessionServices(loadSettings: { [unowned self] in config })
        services.levelOne = { [engine] in .engine(engine) }
        services.englishDictionary = { EnglishDictionary([]) }
        services.learnEnglishWord = { [unowned self] in words.append($0) }
        services.programInstalled = { _ in true }
        services.launchInTerminal = { [unowned self] in launched.append($0) }
        services.searchFiles = { [searched] query, _ in
            searched.withLock { $0.append(query) }
            return []
        }
        return services
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {
        if case let .notice(text) = output { notices.append(text) }
    }
    func panel(shown: Bool, in session: ComposerSession) {}
    func inputKept(for session: ComposerSession) -> Input? { kept }
    func ownsForeground(_ peer: WirePeer) -> Bool { owns }
    func runsWhatIsTyped(_ session: ComposerSession) -> Bool { session.caret?.hwnd.map(panes.contains) ?? false }
}

private final class RulesDesk {
    let host: RulesHost
    let session: ComposerSession
    private var t: UInt64 = 1000

    init(_ host: RulesHost = RulesHost(), integrity: WirePeer.Integrity = .medium, field: WireField = GoldenWriter.notepad) {
        self.host = host
        session = ComposerSession(
            sid: 1, field: field, peer: WirePeer(pid: 7, integrity: integrity), composer: Composer(), keepsComposer: false,
            host: host, allowsForeground: true, enqueue: { [queue = host.queue] in queue.add($0) })
        _ = session.focus(serial: 1, field: nil)
        host.queue.drain()
    }

    @discardableResult
    func press(_ key: WireKey, _ context: WireContext) -> [Output] {
        t += 100
        let outputs = session.keyDown(KeyFrame(sid: 1, t: t, key: key, ctx: context)).outputs
        host.queue.drain()
        return outputs
    }

    func type(_ text: String, _ context: WireContext = WireContext(sel: [0, 0])) {
        for character in text {
            let key = GoldenWriter.usKey(character)!
            press(
                WireKey(
                    vk: key.vk, scan: key.scan, text: String(character), textIgnoringModifiers: String(character),
                    modifiers: key.shift ? [.shift, .leftShift] : []), context)
        }
    }

    @discardableResult
    func enter() -> [Output] { press(WireKey(vk: 0x0D, scan: 0x1C, text: "\r"), WireContext(sel: [0, 0])) }
}

@Suite struct WindowsRulesWireTests {
    private static var privateField: WireField {
        var field = GoldenWriter.notepad
        field.scopes = [WireField.privateScope]
        return field
    }

    @Test func whatIsTypedRunsOnlyForATrustedAppInFront() async throws {
        let (trusted, low, behind) = (RulesDesk(), RulesDesk(integrity: .low), RulesDesk())
        behind.host.owns = false
        for desk in [trusted, low, behind] { desk.type("@open notes") }
        for _ in 0..<500 where !trusted.host.hasSearched { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(trusted.host.hasSearched)
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(!low.host.hasSearched && !behind.host.hasSearched)
    }

    @Test func aCommandOfTheUsersStartsATerminalOnlyForATrustedAppInFront() {
        let (trusted, low, behind) = (RulesDesk(), RulesDesk(integrity: .low), RulesDesk())
        behind.host.owns = false
        let outputs = [trusted, low, behind].map { desk in
            desk.type("@sh whoami")
            let outputs = desk.enter()
            for _ in 0..<1000 where desk === trusted && desk.host.launched.isEmpty {
                Thread.sleep(forTimeInterval: 0.01)
                desk.host.queue.drain()
            }
            return outputs
        }
        #expect(trusted.host.launched == [["run", "whoami"]])
        #expect(outputs[0].contains(.allowForeground), "\(outputs[0])")
        #expect(low.host.launched.isEmpty && low.host.notices == [ComposerSession.untrustedNotice], "\(low.host.notices)")
        #expect(behind.host.launched.isEmpty && behind.host.notices == [ComposerSession.backgroundNotice], "\(behind.host.notices)")
    }

    @Test func aCommandStillStartsOnceItsFieldClosed() {
        let desk = RulesDesk()
        desk.type("@sh whoami")
        let enter = KeyFrame(sid: 1, t: 9000, key: WireKey(vk: 0x0D, scan: 0x1C, text: "\r"), ctx: WireContext(sel: [0, 0]))
        _ = desk.session.keyDown(enter)
        #expect(desk.host.launched.isEmpty)
        desk.session.close()
        for _ in 0..<1000 where desk.host.launched.isEmpty {
            Thread.sleep(forTimeInterval: 0.01)
            desk.host.queue.drain()
        }
        #expect(desk.host.launched == [["run", "whoami"]])
    }

    @Test func aFieldTakesBackTheInputItHad() {
        let cases: [(kept: Input, taken: Input)] = [
            (.language(.chinese), .language(.chinese)), (.language(.hindi), .language(.english)),
        ]
        for (kept, taken) in cases {
            let host = RulesHost()
            host.kept = kept
            #expect(RulesDesk(host).session.composer.input == taken, "\(kept)")
        }
    }

    @Test func aPrivateFieldStillGivesItsSelectionToACommand() {
        let desk = RulesDesk(field: Self.privateField)
        desk.type("@", WireContext(sel: [0, 5], before: "", selText: "hello"))
        #expect(desk.session.textStaysHere && desk.session.composer.selection?.text == "hello")
    }

    @Test func anAddressInAPrivateFieldOpensNoList() {
        for (before, opens) in [("john", false), ("john\n", true)] {
            let desk = RulesDesk(field: Self.privateField)
            desk.type("@", WireContext(sel: [before.utf16.count, before.utf16.count], before: before))
            #expect(desk.session.composer.isComposing == opens, "\(before)")
        }
    }

    @Test func wordsTypedInAProgramsTerminalPaneAreNotLearned() {
        func learned(inPane: Bool) -> [String] {
            let desk = RulesDesk()
            desk.host.panes = [9]
            _ = desk.session.focus(serial: 2, field: nil)
            for _ in 0..<2 {
                desk.session.composer.setInputMode(.chinese)
                desk.type("w")
                desk.session.caretReported(rect: [0, 0, 1, 20], hwnd: inPane ? 9 : 8, exact: true, font: nil)
                desk.type("omenxx")
                desk.enter()
            }
            return desk.host.words
        }
        #expect(learned(inPane: false) == ["womenxx"])
        #expect(learned(inPane: true).isEmpty)
    }

    @Test func aTemplateOfTwoLinesGoesIntoATerminalAsOne() {
        let desk = RulesDesk()
        desk.host.panes = [9]
        desk.session.caretReported(rect: [0, 0, 1, 20], hwnd: 9, exact: true, font: nil)
        desk.type("x", WireContext(sel: [6, 6], before: "JIRA-1"))
        let put = desk.session.translated([.checkNextReplace(ReplacementCheck(expected: "JIRA-1", otherwise: "")), .replace("a\nb", range: 0..<6)])
        #expect(put == [.commit(text: "a b", deleteBefore: 6)])
    }

    @Test(arguments: [[Int.max - 1, Int.max - 1], [0, Int.max], [-1, 0], [5, 2]])
    func aPlaceNoTextReachesIsNoPlace(_ sel: [Int]) {
        #expect(WireContext(sel: sel).selection == nil)
    }
}
