import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ClipboardListTapTests {
    static let marked = "**bold** text", tracked = "https://example.com/?id=1&utm_source=mail"
    static let copied = [marked, tracked, "plain"]
    static let clean = ["bold text", "https://example.com/?id=1", "plain"]

    let lists = ClipboardListTests()

    func on<T>(_ terms: PlatformTerms, _ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.terms = terms
        return try Platform.$override.withValue(platform, operation: body)
    }

    func items(_ texts: [String]) -> [ClipboardHistoryItem] {
        texts.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: ClipboardListTests.now - Double($0)) }
    }

    func change(_ kind: Key.ModifierKind, down: Bool, at time: TimeInterval) -> ModifierChange {
        ModifierChange(key: .modifier(kind, .left), modifiers: down ? [.kind(kind), .side(.left, of: kind)] : [], timestamp: time)
    }

    func tap(_ kind: Key.ModifierKind, _ list: ClipboardList, at time: TimeInterval) -> [ClipboardList.Action]? {
        guard let pressed = list.modifiers(change(kind, down: true, at: time)),
              let released = list.modifiers(change(kind, down: false, at: time + 0.1)) else { return nil }
        return pressed + released
    }

    @Test(arguments: [PlatformTerms.windows, .mac], [1, 2, 3])
    func theActionTapCleansTheRowsAndTheNextBringsThemBack(terms: PlatformTerms, taps: Int) throws {
        try on(terms) {
            for row in Self.copied.indices {
                let list = try lists.shown(items(Self.copied))
                for time in 1...taps {
                    #expect(tap(terms.roles.actionTap, list, at: Double(time))?.contains(.redraw) == true)
                }
                let seen = taps == 2 ? Self.copied : Self.clean
                #expect(list.panel()?.rows.map(\.text) == seen, "\(list.panel()?.rows.map(\.text) ?? [])")
                for _ in 0..<row { _ = list.key(FakeHost.down, inCommand: false) }
                #expect(lists.besidesDrawing(list.key(FakeHost.enter, inCommand: false).actions) == [.put(seen[row])])
            }
        }
    }

    @Test(arguments: [PlatformTerms.windows, .mac])
    func aModifierThatIsNotTheListsIsNotTaken(terms: PlatformTerms) throws {
        try on(terms) {
            let kind = terms.roles.actionTap
            #expect(tap(kind, lists.list(items(Self.copied)), at: 1) == nil, "no list yet")
            let list = try lists.shown(items(Self.copied))
            for other in Key.ModifierKind.allCases where other != kind { #expect(tap(other, list, at: 2) == nil, "\(other)") }
            #expect(list.panel()?.rows.map(\.text) == Self.copied)
            _ = list.key(FakeHost.escape, inCommand: false)
            #expect(tap(kind, list, at: 3) == nil, "the list is gone")
        }
    }

    @Test func theControlHeldForAnotherKeyIsNoTap() throws {
        try on(.windows) {
            let list = lists.list(items(Self.copied))
            for time in [1.0, 2.0] {
                #expect(list.modifiers(change(.control, down: true, at: time)) == nil)
                let id = try lists.ask(list)
                _ = list.received(.clipboard(.text(Self.marked), id: id))
                _ = list.modifiers(change(.control, down: false, at: time + 0.1))
                #expect(list.panel()?.rows.map(\.text) == Self.copied, "Ctrl of the Ctrl+V that opened it")
                #expect(list.modifiers(change(.control, down: true, at: time + 0.2)) != nil)
                #expect(list.key(ClipboardListTests.v(), inCommand: false).handled == false)
            }
            let id = try lists.ask(list)
            _ = list.received(.clipboard(.text(Self.marked), id: id))
            _ = list.modifiers(change(.control, down: false, at: 2.3))
            #expect(list.panel()?.rows.map(\.text) == Self.copied, "Ctrl held over the second Ctrl+V and a third")
            _ = list.modifiers(change(.control, down: true, at: 3))
            _ = list.key(KeyEvent(keyCode: VirtualKey.down, characters: "", modifiers: .control), inCommand: false)
            _ = list.modifiers(change(.control, down: false, at: 3.1))
            #expect(list.panel()?.rows.map(\.text) == Self.copied && list.panel()?.highlighted == 1, "Ctrl+↓")
        }
    }

    @Test func aTapCountsThoughTheListMissedARelease() throws {
        try on(.windows) {
            let list = try lists.shown(items(Self.copied))
            #expect(list.modifiers(change(.control, down: true, at: 1)) != nil)
            #expect(list.key(ClipboardListTests.v(), inCommand: false).handled == false)
            #expect(list.modifiers(change(.control, down: false, at: 1.1)) == nil, "closed")
            let id = try lists.ask(list)
            #expect(list.modifiers(change(.control, down: false, at: 1.2)) == nil, "not shown yet")
            _ = list.received(.clipboard(.text(Self.marked), id: id))
            #expect(tap(.control, list, at: 2) != nil && list.panel()?.rows.map(\.text) == Self.clean)
        }
    }

    @Test func theFooterNamesTheTapOnlyWhereARowSeenHasSomethingToClean() async throws {
        try await withInterfaceLanguage("en") {
            try on(.windows) {
                func footer(_ texts: [String], scrolled: Int = 0, taps: Int = 0) throws -> String {
                    let list = try lists.shown(items(texts))
                    _ = list.scroll(scrolled)
                    for time in 0..<taps { _ = tap(.control, list, at: Double(time)) }
                    return try #require(list.panel()).footer
                }
                let far = (1...10).map { "item \($0)" } + [Self.marked]
                #expect(try footer(["plain", Self.marked]).contains("Ctrl remove formatting"))
                #expect(try footer([Self.tracked, "plain"]).contains("Ctrl remove tracking"))
                #expect(try footer(Self.copied, taps: 1).contains("Ctrl show original"))
                #expect(try footer(far, scrolled: 10).contains("Ctrl remove formatting"))
                for nothing in [try footer(["plain", "more"]), try footer(far), try footer(["plain"], taps: 1)] {
                    #expect(!nothing.contains("Ctrl remove") && !nothing.contains("Ctrl show"), "\(nothing)")
                }
            }
        }
    }
}
