import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ClipboardListTypedOnTests {
    final class Answers: Sendable {
        private let events = Locked<[SessionEvent]>(initialState: [])

        func add(_ event: SessionEvent) { events.withLock { $0.append(event) } }

        func found(_ filter: String) async throws -> SessionEvent {
            var event: SessionEvent?
            _ = await Timing.eventually {
                event = events.withLock { $0.first { if case .task(_, .clipboardFiltered(_, filter)) = $0 { true } else { false } } }
                return event != nil
            }
            return try #require(event)
        }
    }

    let lists = ClipboardListTests()
    let answers = Answers()

    func key(_ character: Character) -> KeyEvent { ClipboardListTests.v(String(character), []) }

    func slow() throws -> ClipboardList {
        let texts = [String(repeating: "long text ", count: 1_000), "memo 1", "nihao"]
        return try lists.shown(texts.map { ClipboardHistoryItem(text: $0, copiedAt: ClipboardListTests.now) }) { [answers] in answers.add($0) }
    }

    func type(_ text: String, _ list: ClipboardList) {
        for character in text {
            let response = list.key(key(character), inCommand: false)
            #expect(response.handled == true && lists.besidesDrawing(response.actions).isEmpty, "\(character): \(response)")
        }
    }

    func waiting(_ filter: String, then typed: String) async throws -> (list: ClipboardList, found: SessionEvent) {
        let list = try slow()
        type(filter, list)
        let entered = list.key(FakeHost.enter, inCommand: false)
        #expect(entered.handled == true && lists.besidesDrawing(entered.actions).isEmpty && list.shown, "\(entered)")
        type(typed, list)
        return (list, try await answers.found(filter))
    }

    @Test(arguments: ["", "h", "hi u"])
    func keysTypedAfterReturnFollowThePickedText(typed: String) async throws {
        let (list, found) = try await waiting("memo", then: typed)
        #expect(lists.besidesDrawing(list.received(found)) == [.put("memo 1")] + typed.map { .key(key($0)) })
        #expect(!list.active)
        #expect(lists.besidesDrawing(list.received(found)).isEmpty, "once only")
    }

    @Test func whereNothingMatchesTheyGoOnFiltering() async throws {
        let (list, found) = try await waiting("zzz", then: "yx")
        #expect(lists.besidesDrawing(list.received(found)).isEmpty)
        #expect(list.shown && list.panel()?.input?.text == "zzzyx", "\(list.panel()?.input?.text ?? "-")")
    }

    @Test(arguments: [FakeHost.enter, ClipboardListTests.v()])
    func theyAreKeptWhereAKeyThatTypesNothingComesBeforeTheRows(next: KeyEvent) async throws {
        let (list, _) = try await waiting("memo", then: "h")
        let actions = lists.besidesDrawing(list.key(next, inCommand: false).actions)
        #expect(actions.prefix(2) == [.put("memo 1"), .key(key("h"))], "\(actions)")
    }

    @Test(arguments: [true, false])
    func theRightArrowPutsTheFilterInAndGoesOnWhereTheAppTakesKeys(appTakesKeys: Bool) throws {
        let list = try lists.shown()
        type("be", list)
        let right = list.key(FakeHost.right, inCommand: false, appTakesKeys: appTakesKeys)
        #expect(right.handled == !appTakesKeys && lists.besidesDrawing(right.actions) == [.put("be")] && !list.active, "\(right)")
        let usual = try lists.shown()
        type("be", usual)
        #expect(usual.key(FakeHost.right, inCommand: false).handled == false)
    }
}
