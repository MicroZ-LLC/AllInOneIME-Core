import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TwoCommandsMarksAcceptanceTests {
    typealias Rig = TwoCommandsRig

    struct Rewrite: Sendable, CustomTestStringConvertible {
        let text: String
        let versions: [String]
        let notes: [String]

        var testDescription: String { text }
    }

    static let rewrites = [
        Rewrite(text: "明天3点开会，跟王总说一下", versions: ["明天4点开会，跟王总说一下", "明天3点开会，和王总说一声"], notes: ["3点 → 4点", ""]),
        Rewrite(text: "lets meet at 3 pm on Tuesday with Anna",
                versions: ["let us meet at 4 pm on Tuesday with Anna", "let us meet at 3 pm on Tuesday with Anna"], notes: ["3 pm → 4 pm", ""]),
        Rewrite(text: "please turn this page into French",
                versions: ["please translate this page into French", "please improve this page into French"], notes: ["", ""]),
    ]
    static let improveFirst = TwoCommands.some.filter { $0.leads == .improve }

    static func marks(_ rig: Rig) -> [PanelModel.RowMarks?] {
        rig.rows.filter { $0.chatLine == .version && $0.comment != "Original" && !$0.compact }.map(\.marks)
    }

    static func select(_ text: String, in rig: Rig) {
        rig.host.document = text
        rig.host.selection = 0..<text.utf16.count
    }

    @Test(arguments: improveFirst, rewrites)
    func theMarksAreTheOnesOfTheTextWithoutTheName(_ pair: TwoCommands, _ rewrite: Rewrite) async throws {
        try await withInterfaceLanguage("en") {
            for selecting in [false, true] {
                func shown(_ names: String) throws -> [[PanelModel.RowMarks?]] {
                    let rig = Rig(pair)
                    if selecting { Self.select(rewrite.text, in: rig) }
                    try rig.ask(names + (selecting ? "" : rewrite.text), answering: rewrite.versions)
                    let first = Self.marks(rig)
                    try rig.reopenKept()
                    let again = Self.marks(rig)
                    rig.type("later")
                    try rig.act(answering: [rewrite.versions[0]])
                    return [first, again, Self.marks(rig)]
                }
                let alone = try shown(pair.opening), both = try shown(pair.written + " ")
                #expect(alone[0].count == 2 && alone[0].allSatisfy { $0?.changed.isEmpty == false }, "the premise: \(alone)")
                #expect(alone[0].map { $0?.note ?? "" } == rewrite.notes, "the premise: \(alone)")
                #expect(both == alone, "selecting \(selecting)")
            }
        }
    }

    @Test(arguments: improveFirst)
    func aWordThatIsOnlyInTheNameIsMarkedAsNew(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            let text = "turn this page into French", version = pair.second + " this page into French"
            #expect(RewriteCheck.compare(original: pair.alsoSecond + " " + text, rewrite: version).changed.isEmpty,
                    "the premise: in the original the name would hide the mark")
            for again in [false, true] {
                let rig = Rig(pair)
                try rig.ask(pair.written + " " + text, answering: [version])
                if again { try rig.reopenKept() }
                #expect(Self.marks(rig).map { $0?.changed } == [[0..<pair.second.count]], "opened again \(again): \(Self.marks(rig))")
            }
        }
    }

    @Test(arguments: improveFirst)
    func aSelectionRewrittenAsAskedIsMarkedTheSameWay(_ pair: TwoCommands) async throws {
        try await withInterfaceLanguage("en") {
            func shown(_ names: String) throws -> [PanelModel.RowMarks?] {
                let rig = Rig(pair)
                Self.select("明天3点开会，跟王总说一下", in: rig)
                try rig.ask(names + "改成4点", answering: ["明天4点开会，跟李总说一下"])
                return rig.rows.filter { $0.text == "明天4点开会，跟李总说一下" }.map(\.marks)
            }
            let alone = try shown(pair.opening)
            #expect(alone.map { $0?.note } == ["王总 → 李总"], "the premise: \(alone)")
            #expect(try shown(pair.written + " ") == alone)
        }
    }

    @Test(arguments: ["monday", "march", "anna"])
    func aNameThatReadsLikeAValueGivesNoWarning(_ name: String) async throws {
        try await withInterfaceLanguage("en") {
            let text = "let us meet at noon in the big hall", version = "let us meet at noon in the great hall"
            func shown(_ request: String) throws -> [PanelModel.RowMarks?] {
                let rig = Rig(.improveTranslate) { $0.presetCommands = ["translate": PresetOverride(name: name)] }
                try rig.ask(request, answering: [version, "let us meet at noon in the big room"])
                return Self.marks(rig)
            }
            let alone = try shown("@improve " + text), both = try shown("@improve @\(name) " + text)
            #expect(alone.count == 2 && alone.allSatisfy { $0?.changed.isEmpty == false && $0?.note.isEmpty == true }, "the premise: \(alone)")
            #expect(both == alone, "\(both)")
        }
    }

    @Test func aNameThatReadsLikeADayIsNoWishForThatDay() async throws {
        try await withInterfaceLanguage("en") {
            func notes(_ request: String) throws -> [String?] {
                let rig = Rig(.improveTranslate) { $0.presetCommands = ["translate": PresetOverride(name: "monday")] }
                Self.select("let us meet on Tuesday at noon in the big hall", in: rig)
                try rig.ask(request, answering: ["let us meet on Monday at noon in the big hall", "let us meet on Tuesday at noon in the great hall"])
                return Self.marks(rig).map { $0?.note }
            }
            let alone = try notes("@improve ")
            #expect(alone == ["Tuesday → Monday", ""], "the premise: \(alone)")
            #expect(try notes("@improve @monday ") == alone)
        }
    }
}
