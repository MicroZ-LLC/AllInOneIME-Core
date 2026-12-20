import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FollowUpFront078ChromeSelectionAcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell

    static let chrome = "com.google.Chrome"
    static let selected = "The board meets on Thursday."

    static func field(app: String, _ told: @escaping (FakeHost) -> Void) async -> Field {
        let field = Field(Shell(nil), app: app, english: true, selected: Self.selected, field: told)
        await field.wait(0.2)
        return field
    }

    static func at(_ field: Field) {
        var told = field.host.context
        told.selection = nil
        told.selectionFollows = true
        field.host.press(FakeHost.at, with: told)
    }

    static func sentTheSelection(_ field: Field) -> Bool {
        field.model.requests.contains { YourNameAcceptanceTests.texts($0).contains { $0.contains(Self.selected) } }
    }

    @Test func chromeWithItsCheckUnknownReadsTheSelectionAfterTheKey() async throws {
        let field = await Self.field(app: Self.chrome) { $0.cannotTellPasswordField = true }
        Self.at(field)
        #expect(field.host.session.passwordField == .unknown, "the premise: \(String(describing: field.host.session.passwordField))")
        #expect(field.host.selectionReads.count == 1, "the selection wasn't asked for after the key: \(field.host.selectionReads)")
        try #require(await field.settle(5) { field.host.composer.selection != nil },
                     "no selection taken: draft \(field.host.composer.draft)")
        #expect(field.host.composer.selection?.text == Self.selected, "\(String(describing: field.host.composer.selection?.text))")
        field.type("translate")
        field.press(FakeHost.tab)
        #expect(field.host.composer.draft == "@translate ", "\(field.host.composer.draft)")
        let sent = await field.returnSends()
        #expect(sent != nil, "@translate on the selection sent nothing: \(field.noticesSaid)")
        #expect(Self.sentTheSelection(field), "the selected text didn't go: \(YourNameAcceptanceTests.shown(sent))")
    }

    enum Barred: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case passwordField = "Chrome, a field told to be a password field"
        case secureInput = "Chrome, its check unknown, secure input on"
        case otherApp = "an editor (not Chromium), its check unknown"
        var testDescription: String { rawValue }
    }

    @Test(arguments: Barred.allCases)
    func noSelectionReadWhereItMayNotBe(barred: Barred) async {
        let field = await Self.field(app: barred == .otherApp ? Suite.editor : Self.chrome) { host in
            if barred == .passwordField { host.passwordField = true } else { host.cannotTellPasswordField = true }
        }
        if barred == .secureInput { field.secureInput.withLock { $0 = true } }
        Self.at(field)
        await field.wait(0.5)
        #expect(field.host.selectionReads.isEmpty, "\(barred): the selection was asked for: \(field.host.selectionReads)")
        #expect(field.host.composer.selection == nil, "\(barred): a selection taken: \(String(describing: field.host.composer.selection?.text))")
        field.type("translate")
        field.press(FakeHost.tab)
        _ = await field.returnSends(timeout: 1)
        await field.wait(0.3)
        #expect(!Self.sentTheSelection(field), "\(barred): the selected text went: \(field.model.requests.map(\.prompt))")
    }
}
