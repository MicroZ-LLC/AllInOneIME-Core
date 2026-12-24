import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct KeptResultRenamedDocumentAcceptanceTests {
    static let textEdit = "com.apple.TextEdit"
    static let kept = "Last @improve · 3 versions"

    static func ticket(_ window: String?, element: Int = 1, label: String? = "") -> FieldTicket {
        FieldTicket(element: element, place: FieldPlace(window: window, label: label))
    }

    func asked(in app: String, _ ticket: FieldTicket, _ body: (KRWorld, KRRig) throws -> Void) async throws {
        try await withInterfaceLanguage("en") {
            let world = KRWorld(language: "en"), rig = KRRig(world, app: app)
            try rig.ask(ticket: ticket)
            rig.leaveAndComeBack()
            try body(world, rig)
        }
    }

    @Test(arguments: [("Untitled", "See you at three"), ("Untitled", "Untitled 2"), ("Untitled.rtf", "See you at three.rtf"),
                      ("未命名", "三点见"), ("", "See you at three")])
    func aRenamedTextEditDocumentIsTheSamePlace(_ before: String, _ after: String) async throws {
        try await asked(in: Self.textEdit, Self.ticket(before)) { _, rig in
            for title in [after, before, after] {
                rig.openList(Self.ticket(title))
                #expect(rig.resultRow?.text == Self.kept, "\(before) is now \(title): \(rig.texts)")
                rig.closeList()
            }
        }
    }

    @Test func theResultOpensAndGoesIntoTheRenamedDocument() async throws {
        try await asked(in: Self.textEdit, Self.ticket("Untitled")) { _, rig in
            let sent = rig.requests
            rig.openList(Self.ticket("See you at three"))
            try rig.reopen()
            #expect(rig.host.composer.showsReopenedResult && rig.requests == sent)
            rig.host.type("2")
            #expect(rig.host.document == KRRig.versions[1])
        }
    }

    @Test(arguments: ["Untitled", "See you at three", "Untitled 2"])
    func anotherTextEditFieldIsAnotherPlaceWhateverItsTitle(_ title: String) async throws {
        try await asked(in: Self.textEdit, Self.ticket("Untitled")) { _, rig in
            rig.openList(Self.ticket(title, element: 2))
            #expect(rig.resultRow == nil, "\(title): \(rig.texts)")
            rig.closeList()
            rig.openList(Self.ticket("Untitled"))
            #expect(rig.resultRow?.text == Self.kept, "the premise: it was kept: \(rig.texts)")
        }
    }

    @Test(arguments: ["com.example.editor", "com.apple.Notes", "com.apple.iWork.Pages", "com.microsoft.Word", "com.apple.TextEdit2"])
    func inEveryOtherAppANewTitleIsAnotherPlace(_ app: String) async throws {
        try await asked(in: app, Self.ticket("Untitled")) { _, rig in
            rig.openList(Self.ticket("See you at three"))
            #expect(rig.resultRow == nil, "\(app): \(rig.texts)")
            rig.closeList()
            rig.openList(Self.ticket("Untitled"))
            #expect(rig.resultRow?.text == Self.kept, "the premise: it was kept: \(rig.texts)")
        }
    }

    @Test func inSlackAnotherTitleIsAnotherChat() async throws {
        let ann = Self.ticket("Ann (DM) - Team - Slack", label: "Message"), bob = Self.ticket("Bob (DM) - Team - Slack", label: "Message")
        try await asked(in: KeptResultPlaceTests.slack, ann) { _, rig in
            rig.openList(bob)
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            rig.openList(ann)
            #expect(rig.resultRow?.text == Self.kept, "the premise: it was kept: \(rig.texts)")
        }
    }

    @Test func theSameTitleInAnotherAppIsAnotherPlace() async throws {
        try await asked(in: Self.textEdit, Self.ticket("Untitled")) { world, rig in
            rig.host.send(.blur)
            let other = KRRig(world, app: "com.example.editor")
            other.openList(Self.ticket("Untitled"))
            #expect(other.resultRow == nil, "\(other.texts)")
            #expect(!world.store.isEmpty, "the premise: it was kept")
        }
    }

    @Test func aNewTitleDoesNotKeepItLongerThanTenMinutes() async throws {
        try await asked(in: Self.textEdit, Self.ticket("Untitled")) { world, rig in
            world.now += KeptResultStore.life - 1
            rig.openList(Self.ticket("See you at three"))
            #expect(rig.resultRow?.text == Self.kept, "gone after 599 s: \(rig.texts)")
            rig.closeList()
            world.now += 2
            rig.openList(Self.ticket("See you at three"))
            #expect(rig.resultRow == nil, "still there after 601 s: \(rig.texts)")
        }
    }
}
