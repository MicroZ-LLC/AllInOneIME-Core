import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct TeamsAtRealSelectionAcceptanceTests {
    typealias Rig = TeamsAtDeletedTextRig
    typealias Backspace = TeamsAt.Backspace

    enum Selecting: CaseIterable, Sendable {
        case commandA, shiftLeft

        var text: String { self == .commandA ? "abc def" : "def" }

        func select(_ rig: Rig) {
            switch self {
            case .commandA: rig.selectAll()
            case .shiftLeft:
                for start in [6, 5, 4] {
                    rig.press(Rig.shiftLeft)
                    rig.host.selection = start..<7
                }
            }
        }
    }

    enum Click: CaseIterable, Sendable {
        case told, onlyTheButton

        func click(_ rig: Rig) {
            switch self {
            case .told: rig.typist.rig.clickInTheField()
            case .onlyTheButton:
                Thread.sleep(forTimeInterval: 0.05)
                rig.typist.rig.world.button()
            }
        }
    }

    static func expectOffered(_ text: String, _ rig: Rig, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        rig.pressMagicKey()
        #expect(rig.typist.listOpen && rig.selected == text, "\(note): \(rig.typist.state)", sourceLocation: sourceLocation)
        let sent = rig.ask("make it shorter")
        #expect(sent.contains { $0.contains(text) }, "\(note): \(sent)", sourceLocation: sourceLocation)
    }

    @Test(arguments: Rig.MagicKey.allCases, Selecting.allCases)
    func aSelectionWithNoBackspaceBeforeItIsOffered(_ key: Rig.MagicKey, _ selecting: Selecting) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Rig(field, key), other = try Rig(field, key, goesOnTelling: false)
                for each in [rig, other] {
                    each.type("abc def")
                    selecting.select(each)
                    Self.expectOffered(selecting.text, each, "\(field)")
                }
                #expect(rig.texts.first == other.texts.first, "\(field): as in another app")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, Click.allCases)
    func afterAClickWhatTheAppTellsCounts(_ key: Rig.MagicKey, _ click: Click) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                for answer in [Rig.Answer.came, .waits] {
                    let rig = try Rig(field, key)
                    try rig.emptiedByCommandA(answer)
                    rig.accessibility.answer = nil
                    click.click(rig)
                    Self.expectOffered("abc", rig, "\(field), \(answer)")
                }
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, [Rig.Answer.came, .waits])
    func newTextThatIsSelectedIsOffered(_ key: Rig.MagicKey, _ answer: Rig.Answer) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Rig(field, key)
                try rig.emptiedByCommandA(answer)
                rig.type("xyz")
                rig.host.answerFieldReads()
                try #require(rig.host.document == "xyz", "\(field): \(rig.typist.state)")
                rig.selectAll()
                Self.expectOffered("xyz", rig, "\(field)")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases)
    func anotherAppIsBelieved(_ key: Rig.MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                for answer in Rig.Answer.allCases {
                    let rig = try Rig(field, key, goesOnTelling: false)
                    try rig.emptiedByCommandA(answer)
                    #expect(rig.accessibility.count == 0, "\(field), \(answer): nothing is asked")
                    Self.expectOffered("abc", rig, "\(field), \(answer)")
                }
            }
        }
    }
}
