import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum AskRowsRig {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Follows = FrontContextFollowsTextAcceptanceTests
    typealias Request = FrontContextRevision5AcceptanceTests.Request

    static let plain = "Ask AI"
    static let second = "Ask AI · with what's in front"
    static let cantRead = "Can't read this app"
    static let nothingInWindow = "Nothing in this window"
    static let reading = Suite.reading
    static let windowChip = Follows.windowChip
    static let windowLine = "Bread \(Suite.marker)"
    static let quiet: TimeInterval = 0.8

    static func texts(_ panel: PanelModel?) -> [String] { panel?.rows.map(\.text) ?? [] }
    static func texts(_ field: Field) -> [String] { texts(field.host.panel) }

    static func index(of text: String, in field: Field) -> Int? { field.host.panel?.rows.firstIndex { $0.text == text } }
    static func secondIndex(_ field: Field) -> Int? { index(of: second, in: field) }
    static func plainIndex(_ field: Field) -> Int? { index(of: plain, in: field) }

    static func secondRow(_ field: Field) -> PanelModel.Row? {
        guard let panel = field.host.panel, let index = secondIndex(field) else { return nil }
        return panel.rows[index]
    }

    static func comment(_ field: Field) -> String { secondRow(field)?.comment ?? "" }

    static func readAfterThePause(_ field: Field, chip: String = windowChip) async -> Bool {
        await field.settle { field.shell.reads == 1 && comment(field).contains(chip) }
    }

    static func highlighted(_ panel: PanelModel?) -> String? {
        guard let panel, let index = panel.highlighted, panel.rows.indices.contains(index) else { return nil }
        return panel.rows[index].text
    }

    static func highlighted(_ field: Field) -> String? { highlighted(field.host.panel) }

    static func withoutSecond(_ texts: [String]) -> [String] { texts.filter { $0 != second } }

    static func panels(_ field: Field) -> [PanelModel] {
        field.host.outputs.compactMap { output -> PanelModel? in
            if case let .panel(model?) = output { return model }
            return nil
        }
    }

    static func everShownSecond(_ field: Field) -> Bool { panels(field).contains { texts($0).contains(second) } }

    static func shown(_ field: Field) -> String {
        guard let panel = field.host.panel else { return "no panel" }
        return panel.rows.enumerated().map { index, row in
            (index == panel.highlighted ? "> " : "  ") + row.text + " | " + row.comment
        }.joined(separator: "; ")
    }

    static func headerShown(_ field: Field, _ words: String) -> Bool {
        field.headersShown.contains { $0.contains(words) }
    }

    static func statusLine(_ panel: PanelModel?) -> String {
        guard let panel else { return "" }
        let status: String
        switch panel.status {
        case .none: status = ""
        case let .loading(text), let .hint(text), let .error(text): status = text
        case let .list(text, items): status = ([text] + items).joined(separator: " ")
        }
        return [status, panel.detail ?? "", panel.note ?? ""].joined(separator: " ")
    }

    static func toldCantRead(_ field: Field) -> Bool {
        let lines = panels(field).map(statusLine) + field.noticesSaid + [field.host.noticeAlone ?? ""]
        return lines.contains { $0.contains(cantRead) && $0.localizedCaseInsensitiveContains("screenshot") }
    }

    static func move(_ field: Field, to target: Int) {
        let from = field.host.panel?.highlighted ?? 0
        for _ in 0..<abs(target - from) { field.press(target > from ? FakeHost.down : FakeHost.up) }
    }

    static func optionDigit(_ digit: Int) -> KeyEvent {
        let codes: [UInt16] = [0x1D, 0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19]
        let characters = ["º", "¡", "™", "£", "¢", "∞", "§", "¶", "•", "ª"]
        return KeyEvent(keyCode: codes[digit], characters: characters[digit], charactersIgnoringModifiers: String(digit),
                        modifiers: .option)
    }

    enum Way: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case enter = "⏎"
        case tab = "Tab"
        case click
        case digit = "⌥ and its number"
        var testDescription: String { rawValue }
    }

    static func waitForTheList(_ host: FakeHost) { host.fireTimers(where: MagicKeyTypingAcceptanceTests.Field.isPause) }

    static func pick(_ field: Field, row: Int, by way: Way) {
        switch way {
        case .enter:
            move(field, to: row)
            field.press(FakeHost.enter)
        case .tab:
            move(field, to: row)
            field.press(FakeHost.tab)
        case .click:
            waitForTheList(field.host)
            field.host.send(.pick(row))
        case .digit:
            if row > 0 { waitForTheList(field.host) }
            field.press(optionDigit(row + 1))
        }
    }

    static func prompts(_ field: Field) -> [String] { field.model.requests.map(\.prompt) }

    static func sentTheWindow(_ field: Field) -> Bool { prompts(field).contains { $0.contains(Suite.marker) } }

    static func sent(_ field: Field, timeout: TimeInterval = Suite.patience) async -> String? {
        await field.settle(timeout) { !field.model.requests.isEmpty }
        return field.model.requests.first?.prompt
    }

    static func sendsNothing(_ field: Field) async -> Bool {
        await field.wait(quiet)
        return field.model.requests.isEmpty
    }

    struct Today {
        var rows: [String]
        var highlighted: String?
        var sent: String?
    }

    static func switchedOff(app: String = Suite.editor, english: Bool, uiLanguage: String = "en") -> Field {
        var config = Suite.config(switchOn: false)
        config.uiLanguage = uiLanguage
        return Field(Shell(nil), config: config, app: app, english: english)
    }

    static func today(_ request: Request, app: String = Suite.editor, row: String? = nil) async -> Today {
        let field = switchedOff(app: app, english: request.english)
        request.write(field)
        await field.wait(quiet)
        let rows = texts(field), chosen = highlighted(field)
        if let row, let index = index(of: row, in: field) { move(field, to: index) }
        return Today(rows: rows, highlighted: chosen, sent: await field.returnSends()?.prompt)
    }

    static func expectUsualOrder(_ request: Request, app: String = Suite.editor,
                                 sourceLocation: SourceLocation = #_sourceLocation) async {
        let today = await Self.today(request, app: app)
        let field = Field(Shell(Suite.window), app: app, english: request.english)
        request.write(field)
        #expect(field.host.composer.draft == request.draft, "\(field.host.composer.draft)", sourceLocation: sourceLocation)
        guard let secondAt = secondIndex(field) else {
            Issue.record("no \"\(second)\" row: \(shown(field))", sourceLocation: sourceLocation)
            return
        }
        #expect(secondAt != 0 && secondAt == plainIndex(field).map { $0 + 1 }, "while typed: \(shown(field))", sourceLocation: sourceLocation)
        let read = await field.settle { field.shell.reads == 1 && comment(field).contains(windowChip) }
        #expect(read, "not read after the pause: read \(field.shell.reads); \(shown(field))", sourceLocation: sourceLocation)
        await field.wait(0.3)
        #expect(field.shell.asks == 1 && field.shell.reads == 1, "asked \(field.shell.asks), read \(field.shell.reads)",
                sourceLocation: sourceLocation)
        if request.command == "question" {
            #expect(Array(texts(field).prefix(2)) == [plain, second], "\(shown(field))", sourceLocation: sourceLocation)
            #expect(highlighted(field) == plain, "highlighted: \(highlighted(field) ?? "none")", sourceLocation: sourceLocation)
        } else {
            #expect(withoutSecond(texts(field)) == today.rows, "now: \(texts(field)); usual: \(today.rows)", sourceLocation: sourceLocation)
            #expect(secondIndex(field) != 0 && secondIndex(field) == plainIndex(field).map { $0 + 1 }, "\(shown(field))",
                    sourceLocation: sourceLocation)
            #expect(highlighted(field) == today.highlighted, "highlighted: \(highlighted(field) ?? "none"); usual: \(today.highlighted ?? "none")",
                    sourceLocation: sourceLocation)
        }
        #expect(field.model.requests.isEmpty, "sent before a key: \(prompts(field))", sourceLocation: sourceLocation)
        #expect(!headerShown(field, windowChip), "a chip in the header: \(field.headersShown)", sourceLocation: sourceLocation)
        let sent = await field.returnSends()?.prompt
        #expect(sent != nil, "⏎ sent nothing: \(shown(field))", sourceLocation: sourceLocation)
        #expect(sent == today.sent, "now: \(sent ?? "nil"); usual: \(today.sent ?? "nil")", sourceLocation: sourceLocation)
        #expect(!sentTheWindow(field), "the window went: \(prompts(field))", sourceLocation: sourceLocation)
    }

    @discardableResult
    static func expectSecondFirstAndSent(_ request: Request, context: FrontContext = Suite.window, chip: String = windowChip,
                                         line: String = windowLine, app: String = Suite.editor,
                                         sourceLocation: SourceLocation = #_sourceLocation) async -> String? {
        let field = Field(Shell(context), app: app, english: request.english)
        request.write(field)
        #expect(field.host.composer.draft == request.draft, "\(field.host.composer.draft)", sourceLocation: sourceLocation)
        guard secondIndex(field) != nil else {
            Issue.record("no \"\(second)\" row: \(shown(field))", sourceLocation: sourceLocation)
            return nil
        }
        let ready = await field.settle { secondIndex(field) == 0 && field.shell.reads == 1 && comment(field).contains(chip) }
        #expect(ready, "read \(field.shell.reads): \(shown(field))", sourceLocation: sourceLocation)
        #expect(secondIndex(field) == 0 && plainIndex(field) == 1, "\(shown(field))", sourceLocation: sourceLocation)
        #expect(highlighted(field) == second, "highlighted: \(highlighted(field) ?? "none")", sourceLocation: sourceLocation)
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times", sourceLocation: sourceLocation)
        #expect(field.model.requests.isEmpty, "sent before a key: \(prompts(field))", sourceLocation: sourceLocation)
        #expect(!headerShown(field, chip), "a chip in the header: \(field.headersShown)", sourceLocation: sourceLocation)
        let sent = await field.returnSends()?.prompt
        #expect(sent?.contains(line) == true, "⏎ didn't send the window's text: \(sent ?? "nothing sent")", sourceLocation: sourceLocation)
        await field.wait(0.3)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests", sourceLocation: sourceLocation)
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times", sourceLocation: sourceLocation)
        return sent
    }
}
