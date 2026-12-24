import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum KeyCopyDifference: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case bit0x100
    case laterTime, earlierTime, noTime
    case noCharacters, otherCharacters
    case capsLock, numericPad, function
    case sideBit
    case everything

    var testDescription: String { rawValue }

    func apply(to key: KeyEchoes.Key) -> KeyEchoes.Key {
        var copy = key
        switch self {
        case .bit0x100: copy.modifiers |= 0x100
        case .laterTime: copy.timestamp += 0.004
        case .earlierTime: copy.timestamp -= 0.003
        case .noTime: copy.timestamp = 0
        case .noCharacters: copy.characters = ""
        case .otherCharacters: copy.characters = copy.characters == "x" ? "y" : "x"
        case .capsLock: copy.modifiers |= 0x1_0000
        case .numericPad: copy.modifiers |= 0x20_0000
        case .function: copy.modifiers |= 0x80_0000
        case .sideBit: copy.modifiers |= 0x2000
        case .everything:
            copy.modifiers |= 0x100 | 0x1_0000 | 0x20_0000 | 0x80_0000 | 0x2000
            copy.timestamp += 0.007
            copy.characters = ""
        }
        return copy
    }
}

enum MacFlags {
    static let shift: UInt = 0x2_0000, control: UInt = 0x4_0000, option: UInt = 0x8_0000, command: UInt = 0x10_0000

    static func of(_ modifiers: KeyModifiers) -> UInt {
        var raw: UInt = 0
        if modifiers.contains(.shift) { raw |= shift }
        if modifiers.contains(.control) { raw |= control }
        if modifiers.contains(.option) { raw |= option }
        if modifiers.contains(.command) { raw |= command }
        return raw
    }
}

@Suite struct KeyCountedOnceAcceptanceTests {
    struct Shell {
        var echoes = KeyEchoes()
        private(set) var keysHandled: [KeyEchoes.Key] = []

        mutating func atTap(_ key: KeyEchoes.Key, now: TimeInterval, handled: Bool) -> Bool {
            if let first = echoes.copy(of: key, now: now, atTap: true) { return first }
            keysHandled.append(key)
            echoes.answered(key, now: now, handled: handled, atTap: true)
            return handled
        }

        @discardableResult
        mutating func handedOver(_ key: KeyEchoes.Key, now: TimeInterval, handled: Bool = false) -> (new: Bool, handled: Bool) {
            if let first = echoes.copy(of: key, now: now) { return (false, first) }
            keysHandled.append(key)
            echoes.answered(key, now: now, handled: handled)
            return (true, handled)
        }
    }

    static let start: TimeInterval = 5_000

    static func key(_ code: UInt16, _ characters: String, _ modifiers: UInt = 0, at time: TimeInterval,
                    isRepeat: Bool = false) -> KeyEchoes.Key {
        KeyEchoes.Key(keyCode: code, characters: characters, modifiers: modifiers, isRepeat: isRepeat, timestamp: time)
    }

    static let minus: (UInt16, String) = (0x1B, "-"), letterL: (UInt16, String) = (0x25, "l")

    @Test(arguments: KeyCopyDifference.allCases)
    func aKeyLeftToTheAppIsDroppedWhenTheAppHandsItOver(_ difference: KeyCopyDifference) {
        for (code, characters, modifiers) in [(UInt16(0x1B), "-", UInt(0)), (0x08, "C", MacFlags.shift | 0x2),
                                              (0x14, "3", 0)] {
            var shell = Shell()
            let tap = Self.key(code, characters, modifiers, at: Self.start - 0.002)
            let atTap = shell.atTap(tap, now: Self.start, handled: false)
            #expect(atTap == false)
            let app = difference.apply(to: tap)
            let answer = shell.handedOver(app, now: Self.start + 0.006, handled: true)
            #expect(!answer.new, "\(characters), \(difference): the app's event of the tap's key is a copy")
            #expect(answer.handled == false, "\(characters), \(difference): answered as the tap answered it (the app's)")
            #expect(shell.keysHandled == [tap], "\(characters), \(difference): the session had it once: \(shell.keysHandled)")
        }
    }

    @Test func withinTheWindowACopyPastItAKey() {
        let late = KeyEchoes.window * 0.9
        var shell = Shell()
        let tap = Self.key(0x1B, "-", at: Self.start - 0.002)
        _ = shell.atTap(tap, now: Self.start, handled: false)
        let lateOne = shell.handedOver(KeyCopyDifference.bit0x100.apply(to: tap), now: Self.start + late)
        #expect(!lateOne.new, "\(late) s later: a copy")

        var after = Shell()
        _ = after.atTap(tap, now: Self.start, handled: false)
        var app = KeyCopyDifference.bit0x100.apply(to: tap)
        app.timestamp = Self.start + KeyEchoes.window + 0.5
        let past = after.handedOver(app, now: Self.start + KeyEchoes.window + 0.5)
        #expect(past.new, "past the window: a key of its own")
    }

    @Test func aDifferentKeyIsNeverACopy() {
        for (code, characters) in [(UInt16(0x18), "="), (0x25, "l"), (0x1D, "0")] {
            var shell = Shell()
            let tap = Self.key(0x1B, "-", at: Self.start - 0.002)
            _ = shell.atTap(tap, now: Self.start, handled: false)
            let other = Self.key(code, characters, 0x100, at: Self.start - 0.002)
            let answer = shell.handedOver(other, now: Self.start + 0.004)
            #expect(answer.new, "\(characters) after the tap's \"-\": a key")
        }
    }

    @Test(arguments: [MacFlags.shift, MacFlags.control, MacFlags.option, MacFlags.command])
    func differentShiftControlOptionOrCommandIsNeverACopy(_ flag: UInt) {
        for (tapFlags, appFlags) in [(UInt(0), flag), (flag, 0), (MacFlags.shift, MacFlags.shift | flag)] where tapFlags != appFlags {
            var shell = Shell()
            let tap = Self.key(0x1B, "-", tapFlags, at: Self.start - 0.002)
            _ = shell.atTap(tap, now: Self.start, handled: false)
            let app = Self.key(0x1B, "-", appFlags | 0x100, at: Self.start - 0.002)
            let answer = shell.handedOver(app, now: Self.start + 0.004)
            #expect(answer.new,
                    "flags 0x\(String(tapFlags, radix: 16)) at the tap, 0x\(String(appFlags, radix: 16)) handed over: a key of its own")
        }
    }

    @Test func twoQuickPressesOfOneKeyAreTwoKeys() {
        for (code, characters) in [Self.minus, Self.letterL] {
            for appBehind in [false, true] {
                var shell = Shell()
                let first = Self.key(code, characters, at: Self.start - 0.001)
                let second = Self.key(code, characters, at: Self.start + 0.039)
                let copies = [first, second].map { KeyCopyDifference.bit0x100.apply(to: $0) }
                var newOnes: [Bool] = []
                if appBehind {
                    _ = shell.atTap(first, now: Self.start, handled: false)
                    _ = shell.atTap(second, now: Self.start + 0.040, handled: false)
                    newOnes.append(shell.handedOver(copies[0], now: Self.start + 0.050).new)
                    newOnes.append(shell.handedOver(copies[1], now: Self.start + 0.052).new)
                } else {
                    _ = shell.atTap(first, now: Self.start, handled: false)
                    newOnes.append(shell.handedOver(copies[0], now: Self.start + 0.004).new)
                    _ = shell.atTap(second, now: Self.start + 0.040, handled: false)
                    newOnes.append(shell.handedOver(copies[1], now: Self.start + 0.044).new)
                }
                #expect(newOnes == [false, false], "\(characters)\(characters), app behind \(appBehind): copies \(newOnes)")
                #expect(shell.keysHandled == [first, second], "\(characters)\(characters), app behind \(appBehind): two keys")
            }
        }

        var shell = Shell()
        for (index, time) in [Self.start - 0.001, Self.start + 0.035].enumerated() {
            let press = Self.key(0x1B, "-", 0x100, at: time)
            let answer = shell.handedOver(press, now: time + 0.003)
            #expect(answer.new, "press \(index + 1) of \"--\" with no rows: a key")
        }
        #expect(shell.keysHandled.count == 2)
    }

    @Test func aHeldKeysRepeatsAreKeys() {
        var tapped = Shell()
        for index in 0..<5 {
            let time = Self.start + Double(index) * 0.033
            let press = Self.key(0x1B, "-", at: time, isRepeat: index > 0)
            _ = tapped.atTap(press, now: time + 0.001, handled: false)
            let answer = tapped.handedOver(KeyCopyDifference.bit0x100.apply(to: press), now: time + 0.004)
            #expect(!answer.new, "the app's event of press \(index): a copy")
        }
        #expect(tapped.keysHandled.count == 5, "the press and its 4 repeats, once each: \(tapped.keysHandled.count)")

        var untapped = Shell()
        for index in 0..<5 {
            let time = Self.start + Double(index) * 0.033
            let press = Self.key(0x1B, "-", 0x100, at: time, isRepeat: index > 0)
            let answer = untapped.handedOver(press, now: time + 0.003)
            #expect(answer.new, "press \(index) with no rows: a key")
        }
        #expect(untapped.keysHandled.count == 5)
    }

    @Test func aKeyTheTapTookIsNeverExpectedBack() {
        for (code, characters) in [(UInt16(0x30), "\t"), (0x7D, "\u{F701}"), (0x1B, "-")] {
            var shell = Shell()
            let taken = Self.key(code, characters, at: Self.start - 0.001)
            let atTap = shell.atTap(taken, now: Self.start, handled: true)
            #expect(atTap)
            let next = Self.key(code, characters, 0x100, at: Self.start + 0.150)
            let answer = shell.handedOver(next, now: Self.start + 0.152, handled: false)
            #expect(answer.new && answer.handled == false, "\(characters.debugDescription) pressed again: a key, the app's")
            #expect(shell.keysHandled == [taken, next])
        }
    }

    @Test func aKeyTheTapNeverSawAwaitsNoCopy() {
        var shell = Shell()
        let first = Self.key(0x1B, "-", 0x100, at: Self.start - 0.001)
        let firstAnswer = shell.handedOver(first, now: Self.start)
        #expect(firstAnswer.new)
        let second = Self.key(0x1B, "-", 0, at: Self.start + 0.120)
        let secondAnswer = shell.handedOver(second, now: Self.start + 0.122)
        #expect(secondAnswer.new, "a second press, its bits other: a key")
        #expect(shell.keysHandled == [first, second])
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct KeyCountedOnceSessionAcceptanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    final class TappedField {
        let field: SuggestionsField
        let difference: KeyCopyDifference
        private var echoes = KeyEchoes()
        private var clock: TimeInterval = 3_000
        private(set) var keysToSession = 0

        init(_ field: SuggestionsField, difference: KeyCopyDifference = .bit0x100) {
            self.field = field
            self.difference = difference
        }

        @discardableResult
        func press(_ key: KeyEvent, apart: TimeInterval = 0.15) -> Bool {
            clock += apart
            let tapKey = KeyEchoes.Key(keyCode: key.keyCode, characters: key.characters, modifiers: MacFlags.of(key.modifiers),
                                       isRepeat: key.isRepeat, timestamp: clock)
            if !field.rows.isEmpty, answer(key, as: tapKey, now: clock + 0.001, atTap: true) {
                field.noteTimers()
                return true
            }
            let handled = answer(key, as: difference.apply(to: tapKey), now: clock + 0.005, atTap: false)
            if !handled, let text = key.printableText { field.host.document += text }
            field.noteTimers()
            return handled
        }

        func type(_ text: String, apart: TimeInterval = 0.15) {
            for character in text { press(SuggestionKeys.key(character), apart: apart) }
        }

        private func answer(_ key: KeyEvent, as echo: KeyEchoes.Key, now: TimeInterval, atTap: Bool) -> Bool {
            if let first = echoes.copy(of: echo, now: now, atTap: atTap) { return first }
            keysToSession += 1
            let handled = field.host.press(key)
            echoes.answered(echo, now: now, handled: handled, atTap: atTap)
            return handled
        }
    }

    static func review(_ number: Int, _ title: String) -> CompletionItem {
        let match = "CR-\(number)", url = "https://reviews.example.com/\(match)"
        return CompletionItem(match: match, title: title, arg: match, variables: ["title": title, "url": url])
    }

    static let reviews = [review(3261, "Fix the login form"), review(3262, "Faster startup"), review(3270, "Docs"),
                          review(3311, "Dark mode")]

    static func link(_ item: CompletionItem) -> String { "[\(item.title ?? "")](\(item.variables?["url"] ?? ""))" }

    static let manifest = """
        { "name": "reviews", "version": "1.0.0", "type": "script", "script": "main.js", "hosts": ["reviews.example.com"],
          "completions": [
            { "name": "reviews", "title": "Code reviews", "prefix": "CR", "minChars": 0, "compare": "prefix", "list": true,
              "insert": { "default": "[{title}]({url})" } } ] }
        """

    static func world() throws -> SuggestionsWorld {
        let world = SuggestionsWorld()
        let plugin = try #require(try SuggestionsPlugins.install(manifest, in: world.folder))
        world.plugins.append(plugin)
        world.runtime.list("reviews", items: reviews)
        world.enable(plugin, "reviews")
        return world
    }

    static func replacements(_ field: SuggestionsField, since start: Int) -> [(text: String, range: Range<Int>?)] {
        field.host.outputs.dropFirst(start).compactMap { output in
            if case let .replace(text, range) = output { (text, range) } else { nil }
        }
    }

    @Test(arguments: KeyCopyDifference.allCases)
    func typingCR3262WithRowsShowingCountsEachKeyOnce(_ difference: KeyCopyDifference) async throws {
        try await inEnglish {
            let world = try Self.world()
            let tapped = TappedField(world.field(), difference: difference)
            let field = tapped.field
            tapped.type("CR")
            #expect(field.settle { !field.rows.isEmpty }, "rows for \"CR\": \(field.rows.map(\.text))")
            for character in "-3262" {
                tapped.press(SuggestionKeys.key(character))
                #expect(field.settle { !field.rows.isEmpty }, "rows after \(character): \(field.rows.map(\.text))")
            }
            #expect(field.document == "CR-3262", "\(difference): \(field.document)")
            #expect(field.host.session.suggesting.token == "CR-3262", "\(difference): \(field.host.session.suggesting.token)")
            #expect(tapped.keysToSession == 7, "\(difference): each key once: \(tapped.keysToSession)")
            #expect(field.settle { field.rows.map(\.text).contains { $0.contains("CR-3262") } }, "\(field.rows.map(\.text))")

            let before = field.host.outputs.count
            #expect(tapped.press(SuggestionKeys.tab), "Tab picks the row (at the tap)")
            let replaced = Self.replacements(field, since: before)
            #expect(replaced.count == 1 && replaced.first?.range?.count == 7,
                    "\(difference): one replacement of 7 characters: \(replaced.map { "\($0.text) \(String(describing: $0.range))" })")
            #expect(replaced.first?.range?.lowerBound == 0, "\(difference): \(String(describing: replaced.first?.range))")
            #expect(field.document == Self.link(Self.reviews[1]), "\(difference): \(field.document)")
        }
    }

    @Test func inSlackToo() async throws {
        try await inEnglish {
            let world = try Self.world()
            let tapped = TappedField(world.field(app: SuggestionsApps.slack))
            let field = tapped.field
            tapped.type("CR")
            #expect(field.settle { !field.rows.isEmpty }, "rows for \"CR\": \(field.rows.map(\.text))")
            for character in "-3262" {
                tapped.press(SuggestionKeys.key(character))
                _ = field.settle { !field.rows.isEmpty }
            }
            #expect(field.document == "CR-3262" && field.host.session.suggesting.token == "CR-3262",
                    "\(field.document), \(field.host.session.suggesting.token)")
            let before = field.host.outputs.count
            #expect(tapped.press(SuggestionKeys.tab))
            #expect(Self.replacements(field, since: before).map { $0.range?.count } == [7], "\(field.host.outputs.dropFirst(before))")
            #expect(field.document == Self.link(Self.reviews[1]), "\(field.document)")
        }
    }

    @Test func twoQuickPressesWhileRowsShowAreTwoKeys() async throws {
        try await inEnglish {
            let world = try Self.world()
            let tapped = TappedField(world.field())
            let field = tapped.field
            tapped.type("CR")
            #expect(field.settle { !field.rows.isEmpty })
            tapped.type("-3311", apart: 0.04)
            _ = field.settle { !field.rows.isEmpty }
            #expect(field.document == "CR-3311" && field.host.session.suggesting.token == "CR-3311",
                    "\(field.document), \(field.host.session.suggesting.token)")
            #expect(tapped.keysToSession == 7, "\(tapped.keysToSession)")
            let before = field.host.outputs.count
            #expect(tapped.press(SuggestionKeys.tab))
            #expect(Self.replacements(field, since: before).map { $0.range?.count } == [7], "\(field.host.outputs.dropFirst(before))")
            #expect(field.document == Self.link(Self.reviews[3]), "\(field.document)")
        }
    }

    static func logged(_ body: () -> Void) -> [String] {
        let heard = Locked<[String]>(initialState: [])
        let stop = CoreLog.listen { line in heard.withLock { $0.append(line) } }
        body()
        stop()
        return heard.withLock { $0 }
    }

    static let typed = ["CR-", "3262", "326", "Faster startup", "reviews.example.com"]

    @Test func aTokenLongerThanTheTextBeforeTheCaretPutsNothingWrongIn() async throws {
        try await inEnglish {
            let world = try Self.world()
            let field = world.field()
            field.type("CR")
            #expect(field.settle { !field.rows.isEmpty })
            for character in "-3262" {
                field.press(SuggestionKeys.key(character))
                _ = field.settle { !field.rows.isEmpty }
            }
            #expect(field.host.session.suggesting.token == "CR-3262", "\(field.host.session.suggesting.token)")
            #expect(field.rows.map(\.text).contains { $0.contains("CR-3262") }, "\(field.rows.map(\.text))")
            field.host.document = "R-3262"

            let before = field.host.outputs.count
            let lines = Self.logged { _ = field.press(SuggestionKeys.tab) }
            let replaced = Self.replacements(field, since: before)
            #expect(!replaced.contains { ($0.range?.lowerBound ?? 0) < 0 }, "a negative start: \(replaced.map { String(describing: $0.range) })")
            #expect(replaced.isEmpty, "the token isn't before the caret: nothing replaced: \(replaced.map(\.text))")
            #expect(field.document == "R-3262", "nothing wrong put in: \(field.document)")
            Self.expectSaysWhy(lines)
        }
    }

    @Test func aTokenThatIsNotBeforeTheCaretPutsNothingWrongIn() async throws {
        try await inEnglish {
            let world = try Self.world()
            let field = world.field()
            field.type("CR")
            #expect(field.settle { !field.rows.isEmpty })
            for character in "-326" {
                field.press(SuggestionKeys.key(character))
                _ = field.settle { !field.rows.isEmpty }
            }
            #expect(field.settle { field.rows.map(\.text).contains { $0.contains("CR-3261") } }, "\(field.rows.map(\.text))")
            field.host.document += "2"

            let lines = Self.logged { _ = field.press(SuggestionKeys.tab) }
            let link = Self.link(Self.reviews[0])
            #expect(field.document == "CR-3262" || field.document == link, "nothing wrong put in: \(field.document)")
            if field.document == "CR-3262" { Self.expectSaysWhy(lines) }
        }
    }

    static func expectSaysWhy(_ lines: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        let suggestions = lines.filter { $0.localizedCaseInsensitiveContains("suggestions") }
        #expect(suggestions.contains { $0.localizedCaseInsensitiveContains("token") || $0.localizedCaseInsensitiveContains("caret") },
                "the log says why: \(suggestions)", sourceLocation: sourceLocation)
        #expect(!lines.contains { $0.contains("(0 characters)") }, "silently 0 characters: \(lines)", sourceLocation: sourceLocation)
        for text in typed {
            #expect(!lines.contains { $0.contains(text) }, "\"\(text)\" logged: \(lines.filter { $0.contains(text) })",
                    sourceLocation: sourceLocation)
        }
    }
}
