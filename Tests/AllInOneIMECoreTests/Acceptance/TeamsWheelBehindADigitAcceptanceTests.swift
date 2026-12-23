import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct TeamsWheelBehindADigitAcceptanceTests {
    final class Rig {
        private final class World: @unchecked Sendable {
            let config: Config
            var button = false
            var wheel = false
            init(_ config: Config) { self.config = config }
        }

        let host: FakeHost
        private let world: World

        init(there: String, readsOnlyWhatIsWanted: Bool) {
            var config = Config.default
            config.inputLanguages = [.chinese, .english]
            config.defaultInput = .chinese
            config.autocomplete = false
            let world = World(config), engine = HeldMarkEngine(), app = "com.microsoft.teams2"
            var services = SessionServices(loadSettings: { world.config })
            services.levelOne = { .engine(engine) }
            services.staleAfterBackspace = { $0 == app }
            services.buttonUsedWithin = { _ in world.button }
            services.pointerUsedWithin = { _ in world.button || world.wheel }
            host = FakeHost(services: services)
            self.world = world
            host.app = app
            host.appTypesKeys = true
            host.readsWhatIsWanted = readsOnlyWhatIsWanted
            host.document = there
            host.focus()
        }

        private func press(_ key: KeyEvent) {
            host.press(key)
            (world.button, world.wheel) = (false, false)
        }

        func type(_ text: String) { for character in text { press(DigitMemoryRig.key(character)) } }

        func backspaceGoesOnTellingTheTextFromBefore(_ times: Int) { for _ in 0..<times { press(backspaceKey) } }

        func turnTheWheel() { world.wheel = true }

        func click(in document: String, at caret: Int, theAppTells: Bool) {
            world.button = true
            if theAppTells { host.send(.pointerDown) }
            (host.document, host.caretOffset) = (document, caret)
        }
    }

    struct Line: Sendable, CustomTestStringConvertible {
        var there = ""
        var typed: String
        var takenOut = 0
        var told: String

        var testDescription: String {
            let start = there.isEmpty ? "" : "behind \(there), "
            return start + "\(typed) typed, \(takenOut) taken out, the box tells \(told)"
        }
    }

    static let theDigitIsOut = [
        Line(typed: "3nihao 3", takenOut: 1, told: "3你好3"),
        Line(there: "3", typed: "nihao 3", takenOut: 1, told: "3你好3"),
        Line(typed: "12nihao 2", takenOut: 1, told: "12你好2"),
        Line(typed: "3nihao 33", takenOut: 2, told: "3你好33"),
        Line(typed: "3nihao 13", takenOut: 2, told: "3你好13"),
        Line(typed: "3nihao 3", takenOut: 2, told: "3你好3"),
        Line(typed: "nihao 5", takenOut: 1, told: "你好5"),
        Line(there: "版本", typed: "5", takenOut: 1, told: "版本5"),
    ]

    static let aDigitStandsThere = [
        Line(typed: "nihao 5", told: "你好5"),
        Line(typed: "nihao 5", told: "你好"),
        Line(typed: "3nihao 3", told: "3你好3"),
        Line(typed: "3nihao 3", told: "3你好"),
        Line(there: "3", typed: "nihao 3", told: "3你好3"),
        Line(there: "版本", typed: "5", told: "版本5"),
        Line(typed: "nihao 12", takenOut: 1, told: "你好12"),
        Line(typed: "nihao 55", takenOut: 1, told: "你好55"),
        Line(typed: "3nihao 33", takenOut: 1, told: "3你好33"),
        Line(typed: "3nihao ", takenOut: 2, told: "3你好"),
    ]

    static let marks = UntoldDigitMarkAcceptanceTests.marks

    static func typed(_ line: Line, _ readsOnlyWhatIsWanted: Bool) -> Rig {
        let rig = Rig(there: line.there, readsOnlyWhatIsWanted: readsOnlyWhatIsWanted)
        rig.type(line.typed)
        rig.backspaceGoesOnTellingTheTextFromBefore(line.takenOut)
        rig.host.document = line.told
        return rig
    }

    static func expect(_ rig: Rig, _ text: String, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(rig.host.document == text, "\(note)", sourceLocation: sourceLocation)
        #expect(!rig.host.composer.isComposing && rig.host.panel == nil, "\(note): \(rig.host.panel?.rows.map(\.text) ?? [])",
                sourceLocation: sourceLocation)
    }

    @Test(arguments: theDigitIsOut, [false, true])
    func afterTheWheelADigitTakenOutBehindAWordLeavesTheMarkChinese(_ line: Line, _ readsOnlyWhatIsWanted: Bool) {
        for mark in Self.marks {
            for turned in [false, true] {
                let rig = Self.typed(line, readsOnlyWhatIsWanted)
                if turned { rig.turnTheWheel() }
                rig.type(mark.typed)
                Self.expect(rig, line.told + mark.chinese, "\(line), the wheel turned: \(turned), \(mark.typed)")
            }
        }
    }

    @Test(arguments: aDigitStandsThere, [false, true])
    func afterTheWheelADigitThatStandsThereMakesTheMarkASCII(_ line: Line, _ readsOnlyWhatIsWanted: Bool) {
        for mark in Self.marks {
            for turned in [false, true] {
                let rig = Self.typed(line, readsOnlyWhatIsWanted)
                if turned { rig.turnTheWheel() }
                rig.type(mark.typed)
                Self.expect(rig, line.told + mark.typed, "\(line), the wheel turned: \(turned), \(mark.typed)")
            }
        }
    }

    static let theWordIsNotToldYet = [
        Line(typed: "3nihao ", told: "3"),
        Line(there: "3", typed: "nihao ", told: "3"),
        Line(there: "12", typed: "nihao ", told: "12"),
    ]

    @Test(arguments: theWordIsNotToldYet, [false, true])
    func afterTheWheelAWordBehindADigitThatIsNotToldYetLeavesTheMarkChinese(_ line: Line, _ readsOnlyWhatIsWanted: Bool) {
        for mark in Self.marks {
            for turned in [false, true] {
                let rig = Self.typed(line, readsOnlyWhatIsWanted)
                if turned { rig.turnTheWheel() }
                rig.type(mark.typed)
                Self.expect(rig, line.told + mark.chinese, "\(line), the wheel turned: \(turned), \(mark.typed)")
            }
        }
    }

    @Test(arguments: [false, true], [false, true])
    func afterAClickTheCharacterBeforeTheNewPlaceDecides(_ theAppTells: Bool, _ readsOnlyWhatIsWanted: Bool) {
        let line = Line(typed: "3nihao 3", takenOut: 1, told: "3你好3")
        for mark in Self.marks {
            for (caret, text) in [(1, "3\(mark.typed)你好"), (2, "3你\(mark.chinese)好"), (3, "3你好\(mark.chinese)")] {
                let rig = Self.typed(line, readsOnlyWhatIsWanted)
                rig.click(in: "3你好", at: caret, theAppTells: theAppTells)
                rig.type(mark.typed)
                Self.expect(rig, text, "\(line), a click behind character \(caret), \(mark.typed)")
            }
        }
    }
}
