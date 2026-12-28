import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadChosenRowAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum Start: CaseIterable, Sendable {
        case enter, keypadEnter, tab, optionTap, optionSpace

        func press(in rig: Rig) {
            switch self {
            case .enter: rig.press(FakeHost.enter)
            case .keypadEnter: rig.press(Rig.keypadEnter)
            case .tab: rig.press(FakeHost.tab)
            case .optionTap:
                rig.composer.actionKey = .optionTap
                rig.tapOption()
            case .optionSpace:
                rig.composer.actionKey = .optionSpace
                rig.press(AllInOneIMETestSupport.optionSpace)
            }
        }
    }

    struct Path: Sendable, CustomTestStringConvertible {
        let keys: [KeyEvent]
        let row: PresetOrQuestion
        let testDescription: String

        enum PresetOrQuestion: String, Sendable { case translate, improve, question }

        static let all = [Path(keys: [FakeHost.down], row: .translate, testDescription: "down"),
                          Path(keys: [FakeHost.down, FakeHost.down, FakeHost.up], row: .translate, testDescription: "down, down, up"),
                          Path(keys: [FakeHost.down, FakeHost.up], row: .question, testDescription: "down, up")]
    }

    static let sentence = "make it shorter"
    static let selections: [Rig.Told] = [.notEmpty, .untold]

    static func highlighted(_ rig: Rig) -> OneAt.Action? {
        let rows = rig.composer.oneAtRows, row = rig.composer.oneAtHighlighted
        return rows.indices.contains(row) ? rows[row] : nil
    }

    static func typed(_ sentence: String, into rig: Rig, then path: Path, sourceLocation: SourceLocation = #_sourceLocation) throws {
        rig.type(sentence)
        path.keys.forEach { rig.press($0) }
        try #require(highlighted(rig)?.id == "write:" + path.row.rawValue, "the premise, the row: \(rig.shown)", sourceLocation: sourceLocation)
    }

    @Test(arguments: Start.allCases, Path.all)
    func theRowReachedWithAnArrowKeyIsDoneWithTheSelectedText(_ start: Start, _ path: Path) async throws {
        try await withInterfaceLanguage("en") {
            for told in path.keys.count == 1 ? Self.selections : [.notEmpty] {
                let rig = Rig(told: told)
                try Self.typed(Self.sentence, into: rig, then: path)
                start.press(in: rig)
                rig.expectStillReading("told \(told)")
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: true, holding: [Self.sentence], "told \(told)")
                #expect(rig.composer.activeCommand?.name == path.row.rawValue, "told \(told): \(rig.composer.activeCommand?.name ?? "-")")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases)
    func theRowReachedWithAnArrowKeyIsDoneWithAWordTypedInPinyin(_ magicKey: Rig.MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(magicKey, chinese: true)
            try Self.typed("gaiduanyidian ", into: rig, then: Path.all[0])
            rig.press(FakeHost.enter)
            rig.expectStillReading("Return")
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, holding: ["改短一点"], "\(magicKey)")
            #expect(rig.composer.activeCommand == .translate, "\(rig.composer.activeCommand?.name ?? "-")")
        }
    }

    @Test(arguments: Start.allCases, ["translate", "question"])
    func theCommandReachedWithAnArrowKeyIsTakenAndWaitsForItsText(_ start: Start, _ name: String) async throws {
        try await withInterfaceLanguage("en") {
            for told in Self.selections {
                let rig = Rig(told: told), row = try #require(rig.composer.oneAtRows.firstIndex { $0.id == "command:" + name }, "\(rig.shown)")
                try #require(row > 0, "the premise: not the first row")
                for _ in 0..<row { rig.press(FakeHost.down) }
                try #require(Self.highlighted(rig)?.id == "command:" + name, "the premise, the row: \(rig.shown)")
                start.press(in: rig)
                rig.expectStillReading("told \(told)")
                rig.host.answerFieldReads()
                rig.quiet()
                rig.expectNothingDone("told \(told)")
                #expect(rig.composer.draft == "@\(name) " && rig.composer.selection?.text == Rig.selected, "told \(told): \(rig.shown)")
            }
        }
    }

    @Test(arguments: [Start.enter, .keypadEnter, .tab, .optionTap, .optionSpace])
    func withoutAnArrowKeyTheFirstRowOfTheNewListIsDone(_ start: Start) async throws {
        try await withInterfaceLanguage("en") {
            for told in Self.selections {
                let rig = Rig(told: told)
                rig.type(Self.sentence)
                try #require(Self.highlighted(rig)?.id == "write:question", "the premise, the first row of the old list: \(rig.shown)")
                start.press(in: rig)
                rig.expectStillReading("told \(told)")
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: true, holding: [Self.sentence], "told \(told)")
                #expect(rig.composer.activeCommand == .improve, "told \(told): \(rig.composer.activeCommand?.name ?? "-")")
            }
        }
    }

    @Test(arguments: [false, true])
    func aClickAndOptionWithADigitDoTheRowThatWasShown(_ click: Bool) async throws {
        try await withInterfaceLanguage("en") {
            for told in Self.selections {
                let rig = Rig(told: told)
                rig.type(Self.sentence)
                let row = try #require(rig.composer.oneAtRows.firstIndex { $0.id == "write:translate" }, "\(rig.shown)")
                if click {
                    AskRowsRig.waitForTheList(rig.host)
                    rig.host.send(.pick(row))
                } else {
                    rig.press(AskRowsRig.optionDigit(row + 1))
                }
                rig.expectStillReading("told \(told)")
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: true, holding: [Self.sentence], "told \(told)")
                #expect(rig.composer.activeCommand == .translate, "told \(told): \(rig.composer.activeCommand?.name ?? "-")")
            }
        }
    }

    @Test(arguments: [Path.all[0], Path.all[1]])
    func whereNothingIsSelectedTheRowReachedWithAnArrowKeyIsDoneWithTheTypedText(_ path: Path) async throws {
        try await withInterfaceLanguage("en") {
            for told in [Rig.Told.untold, .empty] {
                let rig = Rig(told: told, selected: false)
                try Self.typed(Self.sentence, into: rig, then: path)
                rig.press(FakeHost.enter)
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: false, holding: [Self.sentence], "told \(told)")
                #expect(rig.composer.activeCommand?.name == path.row.rawValue, "told \(told): \(rig.composer.activeCommand?.name ?? "-")")
            }
        }
    }
}
