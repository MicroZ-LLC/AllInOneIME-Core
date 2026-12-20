import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class KeyProbe {
    var echoes = KeyEchoes()
    var now: TimeInterval = 10

    @discardableResult
    func key(_ keyCode: UInt16, _ characters: String, _ modifiers: UInt = 0, repeat isRepeat: Bool = false,
             at timestamp: TimeInterval, handled: Bool = false, atTap: Bool = false) -> Bool? {
        let key = KeyEchoes.Key(keyCode: keyCode, characters: characters, modifiers: modifiers, isRepeat: isRepeat, timestamp: timestamp)
        if let answer = echoes.copy(of: key, now: now, atTap: atTap) { return answer }
        echoes.answered(key, now: now, handled: handled, atTap: atTap)
        return nil
    }
}

struct KeyEchoesTests {
    static let none: UInt = 0x100, shift: UInt = 0x20102

    @Test func theSameKeyDownAgainIsACopy() {
        let e = KeyProbe()
        #expect(e.key(0x12, "1", Self.none, at: 1.0, handled: false) == nil)
        e.now = 10.01
        #expect(e.key(0x12, "1", Self.none, at: 1.0) == false)
        #expect(e.key(0x12, "1", Self.none, at: 1.0) == false)
        #expect(e.key(0x00, "a", Self.none, at: 1.2, handled: true) == nil)
        #expect(e.key(0x00, "a", Self.none, at: 1.2, handled: false) == true)
    }

    @Test func aHeldKeysRepeatsAreKept() {
        let e = KeyProbe()
        #expect(e.key(0x00, "a", Self.none, at: 1.0, handled: true) == nil)
        for n in 0..<30 {
            #expect(e.key(0x00, "a", Self.none, repeat: true, at: 1.5 + Double(n) / 30, handled: true) == nil, "repeat \(n)")
        }
        #expect(e.key(0x00, "a", Self.none, repeat: true, at: 1.5 + 29.0 / 30) == true)
    }

    @Test func aLaterTimeIsANewKey() {
        let e = KeyProbe()
        #expect(e.key(0x12, "1", Self.none, at: 1.0) == nil)
        #expect(e.key(0x12, "1", Self.none, at: 1.0 + 1e-7) == nil)
        #expect(e.key(0x12, "1", Self.none, at: 1.08) == nil)
        #expect(e.key(0x12, "1", Self.none, at: 0.5) == nil)
    }

    @Test func aCopyAfterAnotherKeyIsStillOne() {
        let e = KeyProbe()
        #expect(e.key(0x12, "1", Self.none, at: 1.0, handled: true) == nil)
        #expect(e.key(0x1A, "7", Self.none, at: 1.1, handled: false) == nil)
        e.now = 10.3
        #expect(e.key(0x12, "1", Self.none, at: 1.0) == true)
        #expect(e.key(0x1A, "7", Self.none, at: 1.1) == false)
        #expect(e.key(0x12, "1", Self.none, at: 1.2) == nil)
    }

    @Test func anythingElseAtTheSameTimeIsNew() {
        let e = KeyProbe()
        #expect(e.key(0x14, "3", Self.none, at: 1.0) == nil)
        #expect(e.key(0x12, "3", Self.none, at: 1.0) == nil)
        #expect(e.key(0x14, "#", Self.none, at: 1.0) == nil)
        #expect(e.key(0x14, "3", Self.shift, at: 1.0) == nil)
        #expect(e.key(0x14, "3", Self.none, repeat: true, at: 1.0) == nil)
    }

    @Test func aCopyComesWithinTheWindow() {
        let e = KeyProbe()
        #expect(e.key(0x12, "1", Self.none, at: 1.0, handled: true) == nil)
        e.now = 10 + KeyEchoes.window - 0.01
        #expect(e.key(0x12, "1", Self.none, at: 1.0) == true)
        e.now = 10 + KeyEchoes.window + 0.01
        #expect(e.key(0x12, "1", Self.none, at: 1.0, handled: false) == nil)
        #expect(e.key(0x12, "1", Self.none, at: 1.0) == false)
    }

    @Test func aKeyWithNoTimeOrOneToComeIsNeverACopy() {
        let e = KeyProbe()
        #expect(e.key(0x12, "1", Self.none, at: 0, handled: true) == nil)
        #expect(e.key(0x12, "1", Self.none, at: 0, handled: true) == nil)
        #expect(e.key(0x12, "1", Self.none, at: 1e9, handled: true) == nil)
        #expect(e.key(0x12, "1", Self.none, at: 1e9, handled: true) == nil)
        e.now = 2e9
        #expect(e.key(0x12, "1", Self.none, at: 1e9) == nil)
    }

    @Test func itForgetsTheKeyThatCameFirst() {
        let e = KeyProbe()
        #expect(e.key(0x12, "1", Self.none, at: 1.0, handled: true) == nil)
        for n in 1..<KeyEchoes.kept {
            #expect(e.key(0x00, "a", Self.none, at: 1.0 + Double(n) / 1000) == nil)
        }
        #expect(e.key(0x12, "1", Self.none, at: 1.0) == true)
        #expect(e.key(0x1A, "7", Self.none, at: 1.5) == nil)
        #expect(e.key(0x12, "1", Self.none, at: 1.0, handled: false) == nil)
    }
}

extension KeyEchoesTests {
    @Test func theTapsKeyHandedOverByTheAppIsACopy() {
        let e = KeyProbe()
        #expect(e.key(0x1B, "-", 0, at: 1.0, handled: false, atTap: true) == nil)
        e.now = 10.004
        #expect(e.key(0x1B, "-", Self.none, at: 1.0) == false, "the tap's own time, other flags bits")
        #expect(e.key(0x1B, "-", Self.none, at: 1.0) == false, "and the app's copy of it (Chromium hands a key over twice)")
        e.now = 10.2
        #expect(e.key(0x1B, "-", 0x20000000, at: 1.1, handled: false, atTap: true) == nil)
        #expect(e.key(0x1B, "-", Self.none, at: 1.1003) == false, "a time of the app's own")
        #expect(e.key(0x1B, "-", Self.none, at: 1.2) == nil, "once: the same key pressed again, no tap, is new")
    }

    @Test func twoQuickPressesOfTheSameKeyAreTwo() {
        let e = KeyProbe()
        #expect(e.key(0x1B, "-", 0, at: 1.0, atTap: true) == nil)
        e.now = 10.01
        #expect(e.key(0x1B, "-", Self.none, at: 1.0) == false)
        e.now = 10.05
        #expect(e.key(0x1B, "-", 0, at: 1.05, atTap: true) == nil, "the second press, at the tap: new")
        e.now = 10.06
        #expect(e.key(0x1B, "-", Self.none, at: 1.05) == false)
        e.now = 11.0
        #expect(e.key(0x25, "l", 0, at: 2.0, atTap: true) == nil)
        e.now = 11.03
        #expect(e.key(0x25, "l", 0, at: 2.03, atTap: true) == nil, "a press at the tap is never a copy")
        e.now = 11.3
        #expect(e.key(0x25, "l", Self.none, at: 2.3) == false)
        #expect(e.key(0x25, "l", Self.none, at: 2.31) == false)
        #expect(e.key(0x25, "l", Self.none, at: 2.4) == nil, "the third, the tap didn't ask about it: new")
    }

    @Test func onlyTheKeyTheTapLeftToTheAppComesBack() {
        let e = KeyProbe()
        #expect(e.key(0x30, "\t", 0, at: 1.0, handled: true, atTap: true) == nil)
        #expect(e.key(0x30, "\t", Self.none, at: 1.0001) == nil, "taken at the tap: no app hands it over")
        #expect(e.key(0x1B, "-", 0, at: 1.1, atTap: true) == nil)
        #expect(e.key(0x1B, "_", Self.shift, at: 1.1002) == nil, "⇧: another key")
        #expect(e.key(0x18, "=", Self.none, at: 1.1003) == nil, "another key")
        #expect(e.key(0x1B, "-", Self.none | 0x10000, at: 1.1004) == false, "Caps Lock's bit aside, it")
    }

    @Test func theTapsKeyComesBackWithinTheWindow() {
        let e = KeyProbe()
        #expect(e.key(0x1B, "-", 0, at: 1.0, atTap: true) == nil)
        e.now = 10 + KeyEchoes.window + 0.01
        #expect(e.key(0x1B, "-", Self.none, at: 3.1) == nil)
    }

    @Test func aHeldKeysRepeatsAtTheTapComeBackOnceEach() {
        let e = KeyProbe()
        #expect(e.key(0x1B, "-", 0, at: 1.0, atTap: true) == nil)
        for n in 1...3 {
            #expect(e.key(0x1B, "-", 0, repeat: true, at: 1.4 + Double(n) / 30, atTap: true) == nil, "repeat \(n) at the tap")
        }
        #expect(e.key(0x1B, "-", Self.none, at: 1.0) == false)
        for n in 1...3 {
            #expect(e.key(0x1B, "-", Self.none, repeat: true, at: 1.4 + Double(n) / 30) == false, "repeat \(n) handed over")
        }
        #expect(e.key(0x1B, "-", Self.none, repeat: true, at: 1.6) == nil, "one more, not seen at the tap")
    }
}

final class KeyFeed {
    private var echoes = KeyEchoes()
    private let press: (KeyEvent) -> Bool
    private let session: (KeyEvent) -> Bool
    private(set) var now: TimeInterval = 100
    private var last: (key: KeyEvent, timestamp: TimeInterval)?
    private(set) var reached = 0

    init(press: @escaping (KeyEvent) -> Bool, session: @escaping (KeyEvent) -> Bool) {
        (self.press, self.session) = (press, session)
    }

    convenience init(_ host: FakeHost) {
        self.init(press: { host.press($0) }, session: { host.press($0) })
    }

    convenience init(_ field: SuggestionsField) {
        self.init(press: { field.press($0) }, session: { key in
            defer { field.noteTimers() }
            return field.host.press(key)
        })
    }

    @discardableResult
    func key(_ key: KeyEvent) -> Bool {
        now += 0.08
        last = (key, now - 0.001)
        return deliver(key, at: now - 0.001, new: true)
    }

    func type(_ text: String) {
        for character in text { key(SuggestionKeys.key(character)) }
    }

    @discardableResult
    func again(after: TimeInterval = 0.01) -> Bool {
        guard let last else { return false }
        now += after
        return deliver(last.key, at: last.timestamp, new: false)
    }

    @discardableResult
    func atTap(_ key: KeyEvent, after: TimeInterval = 0.004) -> Bool {
        now += 0.08
        let tapped = deliver(key, at: now - 0.001, new: true, tap: true)
        guard !tapped else { return true }
        now += after
        return deliver(key, at: now - 0.001, new: false, flags: Self.flags(key.modifiers) | 0x100)
    }

    func typeAtTap(_ text: String) {
        for character in text { atTap(SuggestionKeys.key(character)) }
    }

    static func flags(_ modifiers: KeyModifiers) -> UInt {
        let bits: [(KeyModifiers, UInt)] = [(.shift, 0x20000), (.control, 0x40000), (.option, 0x80000), (.command, 0x100000), (.capsLock, 0x10000)]
        return bits.reduce(0) { modifiers.contains($1.0) ? $0 | $1.1 : $0 }
    }

    private func deliver(_ key: KeyEvent, at timestamp: TimeInterval, new: Bool, tap: Bool = false, flags: UInt? = nil) -> Bool {
        let echo = KeyEchoes.Key(keyCode: key.keyCode, characters: key.characters, modifiers: flags ?? Self.flags(key.modifiers),
                                 isRepeat: key.isRepeat, timestamp: timestamp)
        if let answer = echoes.copy(of: echo, now: now, atTap: tap) { return answer }
        reached += 1
        let handled = new ? press(key) : session(key)
        echoes.answered(echo, now: now, handled: handled, atTap: tap)
        return handled
    }
}

extension KeyEchoesTests {
    @Test func aLetterHandedOverTwiceWhileComposing() async {
        await withInterfaceLanguage("en") {
            let engine = FakeEngine()
            var config = Config.default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
            var services = SessionServices(loadSettings: { config })
            services.levelOne = { .engine(engine) }
            let host = FakeHost(services: services)
            host.focus()
            let keys = KeyFeed(host)
            keys.type("ni")
            let outputs = host.outputs.count
            #expect(keys.again() == true)
            #expect(host.preedit == "ni" && engine.input == "ni", "\(host.preedit), \(engine.input)")
            #expect(host.outputs.count == outputs && keys.reached == 2)
            keys.type("hao")
            #expect(host.preedit == "nihao" && host.panel?.rows.first?.text == "你好", "\(host.preedit)")
        }
    }

    @Test func aKeyLetGoByHandedOverTwice() async {
        await withInterfaceLanguage("en") {
            var config = Config.default
            config.uiLanguage = "en"
            config.defaultInput = .english
            config.setOrder([Language.chinese, .english])
            let host = FakeHost(services: SessionServices(loadSettings: { config }))
            host.focus()
            let keys = KeyFeed(host)
            #expect(keys.key(SuggestionKeys.key("1")) == false)
            let outputs = host.outputs.count
            #expect(keys.again() == false)
            #expect(host.outputs.count == outputs && keys.reached == 1)
        }
    }
}
