import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ClipboardListTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let shot = ClipboardHistoryImage(id: "abc123", width: 1280, height: 720, bytes: 2_516_582)
    static let kept = [ClipboardHistoryItem(text: "gamma", copiedAt: now - 60), ClipboardHistoryItem(text: "beta\nmore", copiedAt: now - 120),
                       ClipboardHistoryItem(image: shot, copiedAt: now - 180), ClipboardHistoryItem(text: "alpha", copiedAt: now - 240)]
    static let puts: [ClipboardList.Action] = [.put("gamma"), .put("beta\nmore"), .putImage(id: "abc123"), .put("alpha")]
    static let heldV = v(isRepeat: true)

    static func v(_ letter: String = "v", _ modifiers: Modifiers = .control, isRepeat: Bool = false) -> KeyEvent {
        KeyEvent(key: .character, usage: 0x19, characters: letter, charactersIgnoringModifiers: letter, modifiers: modifiers, isRepeat: isRepeat)
    }

    func list(_ items: [ClipboardHistoryItem] = kept, on: Bool = true,
              deliver: @escaping @Sendable (SessionEvent) -> Void = { _ in }) -> ClipboardList {
        var config = Config.default
        config.clipboardHistory = on ? nil : false
        let services = ClipboardHistoryServices(state: { .recording }, items: { items }, canPassPasteKey: { true }, now: { Self.now })
        return ClipboardList(services: services, loadSettings: { [config] in config }, deliver: deliver)
    }

    func ask(_ list: ClipboardList, inCommand: Bool = false) throws -> Int {
        let response = list.key(Self.v(), inCommand: inCommand)
        let ids = response.actions.compactMap { if case let .read(id) = $0 { id } else { nil } }
        #expect(response.handled == true && response.actions.count == 1, "\(response)")
        return try #require(ids.first)
    }

    func shown(_ items: [ClipboardHistoryItem] = kept, inCommand: Bool = false,
               deliver: @escaping @Sendable (SessionEvent) -> Void = { _ in }) throws -> ClipboardList {
        let list = list(items, deliver: deliver)
        let id = try ask(list, inCommand: inCommand)
        _ = list.received(.clipboard(items.first.map { .text($0.text) } ?? .none, id: id))
        try #require(list.shown && list.active)
        return list
    }

    func texts(_ list: ClipboardList) -> [String] { list.panel()?.rows.compactMap(\.fullText) ?? [] }

    func besidesDrawing(_ actions: [ClipboardList.Action]) -> [ClipboardList.Action] { actions.filter { $0 != .redraw } }

    @Test(arguments: [("v", .control, true), ("V", [.control, .capsLock], true), ("v", [.control, .rightControl], true),
                      ("v", [.control, .shift], false), ("v", [.control, .option], false), ("v", [.control, .command], false),
                      ("v", [], false), ("v", .command, false), ("c", .control, false)] as [(String, Modifiers, Bool)])
    func onlyVWithControlAloneOpensTheList(letter: String, modifiers: Modifiers, opens: Bool) {
        let (list, event) = (list(), Self.v(letter, modifiers))
        #expect(ClipboardList.opens(event) == opens)
        #expect(list.key(event, inCommand: false).handled == (opens ? true : nil))
        #expect(list.active == opens && !list.shown)
    }

    @Test func controlVAsksForTheClipboardAndThenShowsTheHistory() throws {
        let list = list()
        let id = try ask(list)
        #expect(list.active && !list.shown && list.panel() == nil)
        #expect(besidesDrawing(list.received(.clipboard(.text("gamma"), id: id + 1))).isEmpty && !list.shown, "another read's answer")
        #expect(list.received(.clipboard(.text("copied just now"), id: id)).contains(.redraw) && list.shown)
        #expect(texts(list) == ["copied just now", "gamma", "beta\nmore", "alpha"], "\(texts(list))")
        #expect(list.panel()?.rows.count == 5 && list.panel()?.highlighted == 0)
    }

    @Test(arguments: [(false, [.redraw]), (true, [.redraw, .pasteItself])] as [(Bool, [ClipboardList.Action])])
    func controlVAgainPastesAsUsual(inCommand: Bool, actions: [ClipboardList.Action]) throws {
        let list = try shown(inCommand: inCommand)
        let again = list.key(Self.v(), inCommand: inCommand)
        #expect(again.handled == inCommand, "outside a command the key is the app's: \(again)")
        #expect(besidesDrawing(again.actions) == besidesDrawing(actions) && again.actions.contains(.redraw), "\(again)")
    }

    @Test(arguments: [false, true], [false, true])
    func controlVAgainClosesTheList(inCommand: Bool, beforeItIsShown: Bool) throws {
        let list = list()
        let id = try ask(list, inCommand: inCommand)
        if !beforeItIsShown { _ = list.received(.clipboard(.text("gamma"), id: id)) }
        let puts = list.key(Self.v(), inCommand: inCommand).actions.filter { Self.puts.contains($0) }
        #expect(puts.isEmpty && !list.active)
        #expect(besidesDrawing(list.received(.clipboard(.text("gamma"), id: id))).isEmpty && !list.shown, "the late read shows nothing")
        _ = try ask(list, inCommand: inCommand)
    }

    @Test(arguments: [false, true], puts.indices)
    func returnOnARowPutsItsEntryIn(inCommand: Bool, row: Int) throws {
        let list = try shown(inCommand: inCommand)
        for _ in 0..<row { #expect(list.key(FakeHost.down, inCommand: inCommand).handled == true) }
        #expect(list.panel()?.highlighted == row)
        let entered = list.key(FakeHost.enter, inCommand: inCommand)
        #expect(entered.handled == true && besidesDrawing(entered.actions) == [Self.puts[row]], "\(entered)")
        #expect(!list.active && list.panel() == nil && list.key(FakeHost.enter, inCommand: inCommand).handled == nil)
    }

    @Test func aPickedRowPutsItsEntryInAlsoAfterScrolling() throws {
        for (row, put) in Self.puts.enumerated() {
            let list = try shown()
            #expect(besidesDrawing(list.pick(row)) == [put] && !list.active, "\(row)")
        }
        let list = try shown((1...12).map { ClipboardHistoryItem(text: "item \($0)", copiedAt: Self.now - Double($0)) })
        #expect(list.scroll(8).contains(.redraw))
        let row = try #require(list.panel()?.rows.first)
        #expect(row.text != "item 1")
        #expect(besidesDrawing(list.pick(try #require(row.choice))) == [.put(row.text)])
    }

    @Test(arguments: [false, true])
    func escapeClosesItAndPutsNothingIn(inCommand: Bool) throws {
        let list = try shown(inCommand: inCommand)
        let escaped = list.key(FakeHost.escape, inCommand: inCommand)
        #expect(escaped.handled == true && escaped.actions.contains(.redraw) && besidesDrawing(escaped.actions).isEmpty, "\(escaped)")
        #expect(!list.active && list.panel() == nil)
    }

    @Test(arguments: [FakeHost.enter, FakeHost.escape, FakeHost.down, FakeHost.tab, v("a", []), heldV], [false, true])
    func aKeyGoesOnWhileTheListIsNotActive(event: KeyEvent, closedBefore: Bool) throws {
        let list = closedBefore ? try shown() : list()
        _ = list.hide()
        let response = list.key(event, inCommand: false)
        #expect(response.handled == nil && response.actions.isEmpty && !list.active, "\(response)")
    }

    @Test func aHeldControlVDoesNothingMore() throws {
        let list = list()
        let id = try ask(list)
        for shown in [false, true] {
            if shown { _ = list.received(.clipboard(.text("gamma"), id: id)) }
            let held = list.key(Self.heldV, inCommand: false)
            #expect(held.handled == true && held.actions.isEmpty && list.active && list.shown == shown, "\(held)")
        }
    }

    @Test func withTheSettingOffControlVIsNotTaken() {
        let list = list(on: false)
        for inCommand in [false, true] {
            let response = list.key(Self.v(), inCommand: inCommand)
            #expect(response.handled == nil && response.actions.isEmpty && !list.active, "\(response)")
        }
    }
}
