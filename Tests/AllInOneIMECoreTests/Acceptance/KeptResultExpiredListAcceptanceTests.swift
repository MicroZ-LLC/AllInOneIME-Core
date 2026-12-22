import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct KeptResultExpiredListAcceptanceTests {
    static let kept = "Last @improve · 3 versions"

    enum Expiry: String, CaseIterable, Sendable { case byTheClock, byTheTimer }

    enum Way: String, CaseIterable, Sendable { case enter, tab, optionTwo, click }

    static func optionDigit(_ digit: Int) -> KeyEvent {
        let keyCodes: [UInt16] = [0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A]
        return KeyEvent(keyCode: keyCodes[digit - 1], characters: "¡", charactersIgnoringModifiers: "\(digit)", modifiers: .option)
    }

    func listed(_ body: (KRWorld, KRRig, [String]) throws -> Void) async throws {
        try await withInterfaceLanguage("en") {
            let world = KRWorld(language: "en")
            let rig = KRRig(world)
            try rig.ask()
            rig.leaveAndComeBack()
            rig.openList()
            let shown = rig.texts
            try #require(shown.count == 7 && shown[1] == Self.kept, "\(shown)")
            try body(world, rig, shown)
        }
    }

    func expire(_ expiry: Expiry, _ world: KRWorld) {
        world.now += KeptResultStore.life + 1
        if expiry == .byTheTimer { world.runScheduled() }
    }

    @Test(arguments: Way.allCases, Expiry.allCases)
    func pickingTheExpiredRowRunsNothingAndDrawsTheListAgain(_ way: Way, _ expiry: Expiry) async throws {
        try await listed { world, rig, shown in
            if way == .enter || way == .tab { rig.host.press(FakeHost.down) }
            expire(expiry, world)
            let (sent, saves) = (rig.requests, world.usageSaves)
            switch way {
            case .enter: rig.host.press(FakeHost.enter)
            case .tab: rig.host.press(FakeHost.tab)
            case .optionTwo: rig.host.press(Self.optionDigit(2))
            case .click: rig.host.send(.pick(1))
            }
            _ = rig.host.settle(timeout: 0.3) { false }
            #expect(rig.host.composer.draft == "@", "a command ran: \(rig.host.composer.draft)")
            #expect(rig.host.document.isEmpty && rig.requests == sent && world.usageSaves == saves)
            #expect(world.opened.isEmpty && world.programs == 0 && world.reminders == 0)
            #expect(!rig.texts.contains(Self.kept), "\(rig.texts)")
            let others = shown.filter { $0 != Self.kept }
            #expect(Array(rig.texts.prefix(others.count)) == others, "\(rig.texts)")
        }
    }

    @Test(arguments: [1, 3, 4, 5, 6, 7], Expiry.allCases)
    func anotherRowsDigitStillRunsWhatItShows(_ digit: Int, _ expiry: Expiry) async throws {
        try await listed { world, rig, shown in
            expire(expiry, world)
            rig.host.press(Self.optionDigit(digit))
            #expect(rig.host.composer.draft.hasPrefix("@\(shown[digit - 1])"),
                    "⌥\(digit) showed \(shown[digit - 1]) and ran \(rig.host.composer.draft)")
            #expect(rig.host.document.isEmpty)
        }
    }

    @Test(arguments: [1, 3, 4, 5, 6, 7])
    func aClickOnAnotherRowStillRunsWhatItShows(_ place: Int) async throws {
        try await listed { world, rig, shown in
            expire(.byTheClock, world)
            rig.host.send(.pick(place - 1))
            #expect(rig.host.composer.draft.hasPrefix("@\(shown[place - 1])"),
                    "the click showed \(shown[place - 1]) and ran \(rig.host.composer.draft)")
            #expect(rig.host.document.isEmpty)
        }
    }

    @Test func enterOnAnotherHighlightedRowStillRunsIt() async throws {
        try await listed { world, rig, shown in
            rig.host.press(FakeHost.down)
            rig.host.press(FakeHost.down)
            expire(.byTheClock, world)
            rig.host.press(FakeHost.enter)
            #expect(rig.host.composer.draft.hasPrefix("@\(shown[2])"), "\(rig.host.composer.draft)")
        }
    }

    @Test func afterTheListIsDrawnAgainTheDigitRunsTheRowNowThere() async throws {
        try await listed { world, rig, shown in
            expire(.byTheClock, world)
            rig.host.press(Self.optionDigit(2))
            rig.host.press(Self.optionDigit(2))
            #expect(rig.host.composer.draft.hasPrefix("@\(shown[2])"), "\(rig.host.composer.draft)")
        }
    }
}
