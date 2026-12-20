import Foundation
import Testing
@testable import AllInOneIMECore

final class EchoProbe {
    var echoes = ModifierEchoes()
    var now: TimeInterval = 10
    func echo(_ keyCode: UInt16, _ flags: UInt, at timestamp: TimeInterval) -> Bool {
        echoes.isEcho(keyCode: keyCode, flags: flags, timestamp: timestamp, now: now)
    }
}

struct ModifierEchoesTests {
    static let shiftDown: UInt = 0x20102, shiftUp: UInt = 0x100, optionDown: UInt = 0x80120

    @Test func theSameChangeAgainIsAnEcho() {
        let e = EchoProbe()
        #expect(!e.echo(56, Self.shiftDown, at: 1.0))
        #expect(e.echo(56, Self.shiftDown, at: 1.0))
        #expect(!e.echo(56, Self.shiftUp, at: 1.1))
        #expect(e.echo(56, Self.shiftDown, at: 1.0))
        #expect(e.echo(56, Self.shiftUp, at: 1.1))
        #expect(e.echo(56, Self.shiftUp, at: 1.1))
    }

    @Test func anythingElseIsNew() {
        let e = EchoProbe()
        #expect(!e.echo(56, Self.shiftDown, at: 1.0))
        #expect(!e.echo(56, Self.shiftDown, at: 1.5))
        #expect(!e.echo(60, Self.shiftDown, at: 1.5))
        #expect(!e.echo(56, Self.shiftDown | 0x4, at: 1.5))
    }

    @Test func aChangeWithNoTimeIsNeverAnEcho() {
        let e = EchoProbe()
        #expect(!e.echo(56, Self.shiftDown, at: 0))
        #expect(!e.echo(56, Self.shiftDown, at: 0))
    }

    @Test func synthesizedChangesAtOneTimeAreTakenForCopies() {
        let e = EchoProbe()
        #expect(!e.echo(56, Self.shiftDown, at: 1))
        #expect(!e.echo(56, Self.shiftUp, at: 1))
        #expect(e.echo(56, Self.shiftDown, at: 1))
        #expect(e.echo(56, Self.shiftUp, at: 1))
        #expect(e.echo(56, Self.shiftDown, at: 0.5))
    }

    @Test func aCopyAfterManyChangesIsStillAnEcho() {
        let e = EchoProbe()
        let times = (0..<9).map { 1 + Double($0) / 10 }
        for time in times {
            #expect(!e.echo(56, Self.shiftDown, at: time))
            #expect(!e.echo(56, Self.shiftUp, at: time + 0.05))
        }
        for time in times {
            #expect(e.echo(56, Self.shiftDown, at: time))
            #expect(e.echo(56, Self.shiftUp, at: time + 0.05))
        }
        #expect(!e.echo(56, Self.shiftDown, at: 2))
    }

    @Test func itForgetsTheKeyAndFlagsSeenLongestAgo() {
        let e = EchoProbe()
        #expect(!e.echo(56, Self.shiftDown, at: 1))
        for i in 1..<ModifierEchoes.kept {
            #expect(!e.echo(UInt16(100 + i), Self.optionDown, at: 1 + Double(i) / 1000))
        }
        #expect(e.echo(56, Self.shiftDown, at: 1))
        #expect(!e.echo(58, Self.optionDown, at: 2))
        #expect(!e.echo(56, Self.shiftDown, at: 1))
    }

    @Test func aChangeFromTheFutureDoesntSwallowTheKeyboards() {
        let e = EchoProbe()
        e.now = 100
        #expect(!e.echo(56, Self.shiftDown, at: 1e9))
        #expect(!e.echo(56, Self.shiftUp, at: 1e9))
        #expect(!e.echo(56, Self.shiftDown, at: 1e9))
        for tap in 1...100 {
            e.now = 100 + Double(tap)
            #expect(!e.echo(56, Self.shiftDown, at: e.now - 0.1), "tap \(tap)")
            #expect(!e.echo(56, Self.shiftUp, at: e.now), "tap \(tap)")
            #expect(e.echo(56, Self.shiftUp, at: e.now), "tap \(tap)")
        }
    }

    @Test func aChangeLongBeforeTheLatestIsNoCopy() {
        let e = EchoProbe()
        e.now = 100
        #expect(!e.echo(56, Self.shiftDown, at: 99))
        #expect(e.echo(56, Self.shiftDown, at: 99.5 - ModifierEchoes.window))
        #expect(!e.echo(56, Self.shiftDown, at: 98.5 - ModifierEchoes.window))
        #expect(!e.echo(56, Self.shiftDown, at: 10))
        #expect(e.echo(56, Self.shiftDown, at: 99))
    }
}

final class ModifierFeed {
    let composer: Composer
    let hold = HoldProbe()
    private var echoes = ModifierEchoes()
    private(set) var effects: [Composer.Effect] = []

    init(_ composer: Composer = Composer(engine: FakeEngine(), actionKey: .enter)) { self.composer = composer }

    var now: TimeInterval { hold.clock.now }
    func wait(_ seconds: TimeInterval) { hold.wait(seconds) }

    @discardableResult
    func change(_ keyCode: UInt16, _ modifiers: KeyModifiers, at time: TimeInterval) -> [Composer.Effect]? {
        guard !echoes.isEcho(keyCode: keyCode, flags: UInt(modifiers.rawValue), timestamp: time, now: now) else { return nil }
        let done = composer.handleFlagsChanged(keyCode: keyCode, modifiers: modifiers, timestamp: time)
        effects += done
        _ = hold.flags(keyCode, modifiers)
        return done
    }

    func shiftDown(at time: TimeInterval) { change(VirtualKey.leftShift, [.shift, .leftShift], at: time) }
    func shiftUp(at time: TimeInterval) { change(VirtualKey.leftShift, [], at: time) }

    var switches: Int { effects.filter { if case .inputLanguageChanged = $0 { true } else { false } }.count }
}

extension ModifierEchoesTests {
    @Test func aTapOnABusyPage() {
        let f = ModifierFeed()
        let (pressed, released) = (f.now, f.now + 0.1)
        f.shiftDown(at: pressed)
        f.wait(0.1)
        f.shiftUp(at: released)
        f.wait(0.15)
        f.shiftDown(at: pressed)
        f.wait(0.003)
        f.shiftUp(at: released)
        f.wait(1.2)
        #expect(f.switches == 1 && f.composer.inputLanguage == .english)
        #expect(f.hold.poll() == nil && f.hold.hold.held == nil)
    }

    @Test func twoTapsOnABusyPage() {
        let f = ModifierFeed()
        let times = [f.now, f.now + 0.08, f.now + 0.16, f.now + 0.24]
        for (index, time) in times.enumerated() {
            f.hold.clock.now = time
            if index.isMultiple(of: 2) { f.shiftDown(at: time) } else { f.shiftUp(at: time) }
        }
        f.wait(0.2)
        for (index, time) in times.enumerated() {
            if index.isMultiple(of: 2) { f.shiftDown(at: time) } else { f.shiftUp(at: time) }
        }
        #expect(f.switches == 2 && f.composer.inputLanguage == .chinese)
    }

    @Test func aTapThenALongPressOnABusyPage() {
        let f = ModifierFeed()
        let (tapped, released) = (f.now, f.now + 0.1)
        f.shiftDown(at: tapped)
        f.wait(0.1)
        f.shiftUp(at: released)
        f.wait(0.2)
        f.shiftDown(at: f.now)
        #expect(f.hold.hold.held != nil)
        f.wait(0.05)
        f.shiftDown(at: tapped)
        f.shiftUp(at: released)
        f.wait(0.45)
        #expect(f.hold.poll() == .hint)
        f.wait(0.5)
        #expect(f.hold.poll() == .toggle)
        #expect(f.switches == 1)
    }

    @Test func aCapitalOnABusyPage() {
        let f = ModifierFeed()
        let pressed = f.now
        f.shiftDown(at: pressed)
        f.wait(0.1)
        _ = f.composer.handleKeyDown(KeyEvent(keyCode: 0x00, characters: "A", modifiers: .shift))
        f.hold.key()
        f.wait(0.1)
        f.shiftDown(at: pressed)
        f.wait(0.1)
        f.shiftUp(at: f.now)
        f.shiftUp(at: f.now)
        #expect(f.switches == 0)
    }

    @Test func nineCapitalsOnABusyPage() {
        let f = ModifierFeed()
        var times: [(pressed: TimeInterval, released: TimeInterval)] = []
        for _ in 0..<9 {
            let pressed = f.now
            f.shiftDown(at: pressed)
            f.wait(0.05)
            _ = f.composer.handleKeyDown(KeyEvent(keyCode: 0x00, characters: "A", modifiers: .shift))
            f.hold.key()
            f.wait(0.05)
            f.shiftUp(at: f.now)
            times.append((pressed, f.now))
            f.wait(0.05)
        }
        for (pressed, released) in times {
            #expect(f.change(VirtualKey.leftShift, [.shift, .leftShift], at: pressed) == nil)
            #expect(f.change(VirtualKey.leftShift, [], at: released) == nil)
        }
        f.wait(1.2)
        #expect(f.switches == 0 && f.composer.inputLanguage == .chinese)
        #expect(f.hold.poll() == nil && f.hold.hold.held == nil)
    }
}

extension ComposerTests {
    @Test func anOptionTapInAnElectronApp() {
        let (c, _) = improveDraft(key: .optionTap)
        type("nihao", c)
        let f = ModifierFeed(c)
        let (pressed, released) = (f.now, f.now + 0.1)
        #expect(f.change(VirtualKey.leftOption, [.option, .leftOption], at: pressed) == [])
        #expect(f.change(VirtualKey.leftOption, [.option, .leftOption], at: pressed) == nil)
        f.wait(0.1)
        #expect(f.change(VirtualKey.leftOption, [], at: released)?.first == .startConversion(input: "你好", id: 1))
        #expect(f.change(VirtualKey.leftOption, [], at: released) == nil)
    }

    @Test func anOptionTapOnABusyPage() {
        let (c, _) = improveDraft(key: .optionTap)
        type("nihao", c)
        let f = ModifierFeed(c)
        let (pressed, released) = (f.now, f.now + 0.1)
        f.change(VirtualKey.leftOption, [.option, .leftOption], at: pressed)
        f.wait(0.1)
        #expect(f.change(VirtualKey.leftOption, [], at: released)?.first == .startConversion(input: "你好", id: 1))
        f.wait(0.2)
        #expect(f.change(VirtualKey.leftOption, [.option, .leftOption], at: pressed) == nil)
        #expect(f.change(VirtualKey.leftOption, [], at: released) == nil)
        #expect(f.effects.filter { if case .startConversion = $0 { true } else { false } }.count == 1)
    }
}

@Suite struct TakenModifierChangesTests {
    @Test func aLateCopyOfATakenChangeIsStillTakenAfterLaterOnes() {
        var taken = TakenModifierChanges()
        taken.take(at: 10)
        taken.take(at: 10.1)
        taken.take(at: 10.6)
        taken.take(at: 10.7)
        #expect(taken.took(at: 10) && taken.took(at: 10.1), "the first tap's copies would reach the app")
        #expect(taken.took(at: 10.6) && taken.took(at: 10.7))
        #expect(!taken.took(at: 10.3))
    }

    @Test func onlyTheLatestAreKept() {
        var taken = TakenModifierChanges()
        for step in 0..<(TakenModifierChanges.kept + 1) { taken.take(at: Double(step + 1)) }
        #expect(!taken.took(at: 1))
        #expect(taken.took(at: 2) && taken.took(at: Double(TakenModifierChanges.kept + 1)))
    }
}
