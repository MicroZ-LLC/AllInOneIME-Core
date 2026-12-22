import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let started = ["中英文之间以后自动加空格", "Now adding spaces between Chinese and English"]
private let stopped = ["中英文之间不再自动加空格", "Stopped adding spaces between Chinese and English"]

private final class Desk {
    let file = TestScratch.temporary("mixed-spacing-session-\(UUID().uuidString).json")
    let learned: LearnedStore
    let rig: AutoLanguageRig
    var field: FakeHost

    init(app: String = AutoLanguageApps.chat, terminal: Bool = false, passwordField: Bool = false, on: Bool = false) {
        learned = LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        if on { for _ in 0..<3 { learned.mixedSpacing(.spacedByUser) } }
        rig = AutoLanguageRig(start: .chinese, englishWords: [], learned: learned)
        field = rig.field(app: app, terminal: terminal, passwordField: passwordField, engine: Desk.engine())
    }

    static func engine() -> FakeEngine {
        let engine = FakeEngine()
        engine.dictionary = ["women": ["我们"], "yong": ["用"], "de": ["的"], "bedrock": ["Bedrock"], "use": ["use"],
                             "hao": ["好"]]
        return engine
    }

    func pick(_ pinyin: String...) {
        for word in pinyin { field.type(word + " ") }
    }

    func key(_ key: KeyEvent) {
        if !field.press(key), key == backspaceKey { field.document = String(field.document.dropLast()) }
    }

    func backspace(_ times: Int) {
        for _ in 0..<times { key(backspaceKey) }
    }

    func click() {
        field.send(.pointerDown)
        field.document = ""
    }

    func said(_ texts: [String]) -> Int {
        field.outputs.filter { if case let .notice(text) = $0 { texts.contains(text) } else { false } }.count
    }

    func typedBySpacingHimself() {
        pick("women", "yong")
        field.type(" ")
        pick("bedrock")
        click()
    }
}

@Suite("Spaces between Chinese and English: typing")
struct MixedSpacingSessionAcceptanceTests {
    @Test func nothingIsAddedUntilTheHabitThenItIsSaidOnce() {
        let desk = Desk()
        desk.pick("women", "yong", "bedrock", "de")
        #expect(desk.field.document == "我们用Bedrock的", "as today before the habit")
        desk.click()
        for round in 1...3 {
            desk.pick("women", "yong")
            desk.field.type(" ")
            desk.pick("bedrock")
            #expect(desk.field.document == "我们用 Bedrock", "round \(round): only the typed space")
            #expect(desk.said(started) == (round == 3 ? 1 : 0), "round \(round)")
            desk.click()
        }
        #expect(desk.learned.spacesMixedText)
        desk.pick("women", "yong", "bedrock", "de")
        #expect(desk.field.document == "我们用 Bedrock 的")
        #expect(desk.said(started) == 1)
    }

    @Test func twoTypedSpacesAreNotAHabit() {
        let desk = Desk()
        desk.typedBySpacingHimself()
        desk.typedBySpacingHimself()
        desk.pick("women", "yong", "bedrock")
        #expect(desk.field.document == "我们用Bedrock" && desk.said(started) == 0)
        desk.click()
        desk.typedBySpacingHimself()
        desk.typedBySpacingHimself()
        #expect(!desk.learned.spacesMixedText, "the unspaced edge set the count back")
        desk.typedBySpacingHimself()
        #expect(desk.learned.spacesMixedText && desk.said(started) == 1)
    }

    @Test func theSpaceGoesInWithTheWordInOneInsert() {
        let desk = Desk(on: true)
        desk.pick("women", "yong", "bedrock")
        let inserts = desk.field.outputs.compactMap { if case let .commit(text) = $0 { text } else { nil } }
        #expect(inserts.last == " Bedrock", "\(inserts)")
    }

    @Test func aWordPickedWithTheCommaKeyTakesItsSpaceAndNoneFollowsTheComma() {
        let desk = Desk(on: true)
        desk.pick("women", "yong")
        desk.field.type("bedrock,")
        desk.pick("de")
        #expect(desk.field.document == "我们用 Bedrock，的")
    }

    @Test func nothingAtTheLineStartAndOnlyChineseAfterAWordGetsASpace() {
        let desk = Desk(on: true)
        desk.pick("bedrock")
        #expect(desk.field.document == "Bedrock")
        desk.pick("de", "women")
        #expect(desk.field.document == "Bedrock 的我们")
    }

    @Test func twoRefusalsTurnItOffAndSaySoOnce() {
        let desk = Desk(on: true)
        for round in 1...2 {
            desk.pick("bedrock", "de")
            #expect(desk.field.document == "Bedrock 的", "round \(round)")
            desk.backspace(2)
            desk.pick("de")
            #expect(desk.field.document == "Bedrock的", "round \(round): no second space")
            #expect(desk.said(stopped) == (round == 2 ? 1 : 0), "round \(round)")
            #expect(desk.learned.spacesMixedText == (round == 1), "round \(round)")
            desk.click()
        }
        desk.pick("bedrock", "de")
        #expect(desk.field.document == "Bedrock的" && desk.said(stopped) == 1)
    }

    @Test func aKeptSpaceBetweenTwoRefusalsKeepsItOn() {
        let desk = Desk(on: true)
        func refuse() {
            desk.pick("bedrock", "de")
            desk.backspace(2)
            desk.pick("de")
            desk.click()
        }
        refuse()
        desk.pick("bedrock", "de", "women")
        #expect(desk.field.document == "Bedrock 的我们")
        desk.click()
        refuse()
        #expect(desk.learned.spacesMixedText && desk.said(stopped) == 0)
    }

    @Test func deletingTheWordAlongWithTheSpaceIsNoRefusal() {
        let desk = Desk(on: true)
        for _ in 1...3 {
            desk.pick("bedrock", "de")
            #expect(desk.field.document == "Bedrock 的")
            desk.backspace("Bedrock 的".count)
            desk.pick("women", "yong")
            desk.click()
        }
        #expect(desk.learned.spacesMixedText && desk.said(stopped) == 0)
    }

    @Test func deletingOnlyTheChineseAndTypingItAgainIsNoRefusal() {
        let desk = Desk(on: true)
        for _ in 1...3 {
            desk.pick("bedrock", "de")
            desk.backspace(1)
            desk.pick("de")
            #expect(desk.field.document == "Bedrock 的", "the space is there once")
            desk.click()
        }
        #expect(desk.learned.spacesMixedText && desk.said(stopped) == 0)
    }

    @Test func afterAClickTheFirstPickGetsNoSpaceAndTheSecondIsRight() {
        let desk = Desk(on: true)
        desk.pick("bedrock")
        desk.field.send(.pointerDown)
        desk.pick("de")
        #expect(desk.field.document == "Bedrock的", "what was before the caret is unknown")
        desk.click()
        desk.pick("women")
        desk.field.send(.pointerDown)
        desk.pick("bedrock", "de")
        #expect(desk.field.document == "我们Bedrock 的")
    }

    @Test func lettersPutInRawAndEnglishModeWordsGetNoSpace() {
        let desk = Desk(on: true)
        desk.pick("women", "yong")
        desk.field.type("vim")
        desk.field.press(enterKey)
        desk.pick("de")
        #expect(desk.field.document == "我们用vim的")
        desk.click()
        desk.pick("women", "yong")
        desk.rig.shiftTap(desk.field)
        desk.field.type("vim")
        desk.rig.shiftTap(desk.field)
        desk.pick("de")
        #expect(desk.field.document == "我们用vim的")
        desk.click()
        desk.pick("women", "yong", "bedrock")
        #expect(desk.field.document == "我们用 Bedrock", "the habit is on: a picked word is spaced")
    }

    @Test(arguments: [false, true])
    func englishAfterEnglishIsAsTodayWithAndWithoutTheHabit(_ habit: Bool) {
        let desk = Desk(on: habit)
        desk.pick("use", "bedrock")
        #expect(desk.field.document == "use Bedrock")
    }

    struct Place: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var app = AutoLanguageApps.chat
        var terminal = false
        var password = false
        var secure = false
    }

    static let places = [
        Place(testDescription: "password field", password: true),
        Place(testDescription: "secure input", secure: true),
        Place(testDescription: "terminal", app: AutoLanguageApps.terminal, terminal: true),
        Place(testDescription: "Xcode", app: "com.apple.dt.Xcode"),
        Place(testDescription: "VS Code", app: "com.microsoft.VSCode"),
        Place(testDescription: "remote desktop", app: "com.microsoft.rdc.macos"),
    ]

    @Test(arguments: places)
    func nothingIsAddedThere(_ place: Place) {
        let usual = Desk(on: true)
        usual.pick("women", "bedrock")
        #expect(usual.field.document == "我们 Bedrock", "the control")
        let desk = Desk(app: place.app, terminal: place.terminal, passwordField: place.password, on: true)
        desk.rig.world.secureInput = place.secure
        desk.pick("women", "bedrock", "de")
        #expect(!desk.field.document.contains(" "), "\(desk.field.document)")
    }

    @Test(arguments: places)
    func nothingIsLearnedThere(_ place: Place) {
        let usual = Desk()
        for _ in 1...4 { usual.typedBySpacingHimself() }
        #expect(usual.learned.spacesMixedText, "the control")
        let desk = Desk(app: place.app, terminal: place.terminal, passwordField: place.password)
        desk.rig.world.secureInput = place.secure
        for _ in 1...4 { desk.typedBySpacingHimself() }
        #expect(!desk.learned.spacesMixedText && desk.said(started) == 0)
    }

    @Test func theStoreHoldsNoTypedText() throws {
        let desk = Desk()
        for _ in 1...3 { desk.typedBySpacingHimself() }
        #expect(desk.learned.spacesMixedText)
        #expect(desk.learned.flush())
        let text = try String(contentsOf: desk.file, encoding: .utf8)
        for typed in ["我", "用", "Bedrock", "bedrock", "women"] { #expect(!text.contains(typed), "\(typed) in \(text)") }
    }

    @Test func itWorksInACommandsDraft() {
        let desk = Desk(on: true)
        desk.field.type("@translate ")
        desk.pick("women", "yong", "bedrock", "de")
        #expect(desk.field.composer.draft == "@translate 我们用 Bedrock 的")
    }
}
