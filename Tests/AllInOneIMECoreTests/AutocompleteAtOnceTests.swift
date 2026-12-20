import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteAtOnceTests {
    final class Pointer: @unchecked Sendable {
        var used = false
    }

    static let backspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")

    func field(pointer: Pointer = Pointer()) -> (host: FakeHost, model: ContinuingModel, clock: Uptime) {
        var config = Config.default
        config.provider = .apple
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.setOrder([OutputLanguage.english, .chinese])
        config.autocomplete = true
        let fixed = config
        let model = ContinuingModel { prompt in
            let before = prompt.components(separatedBy: "</before>")[0].replacingOccurrences(of: "<before>", with: "")
            let sentence = "See you tomorrow at noon."
            return before.hasPrefix("See you") ? String(sentence.dropFirst(before.count)) : " and more."
        }
        let clock = Uptime()
        var services = SessionServices(converter: Converter(loadConfig: { fixed }, appleModel: model), loadSettings: { fixed })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        services.buttonUsedWithin = { _ in pointer.used }
        services.pointerUsedWithin = { _ in pointer.used }
        let host = FakeHost(services: services)
        host.appTypesKeys = true
        host.focus()
        return (host, model, clock)
    }

    func pauseEnds(_ host: FakeHost, _ clock: Uptime) {
        clock.advance(1)
        host.fireTimers { if case .autocomplete = $0 { true } else { false } }
        host.settle(timeout: 5) { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
    }

    func backspace(_ host: FakeHost) {
        host.press(Self.backspace)
        host.document.removeLast()
    }

    @Test func aKeptSuggestionIsUpOnTheKey() async {
        await withInterfaceLanguage("en") {
            let (host, model, clock) = field()
            host.type("See you")
            pauseEnds(host, clock)
            #expect(host.ghost == " tomorrow at noon." && model.requests.count == 1 && host.fieldReads == 1)
            host.type("x")
            #expect(host.ghost == nil)
            backspace(host)
            #expect(host.ghost == nil, "⌫ asks for nothing")
            host.type(" ")
            #expect(host.ghost == "tomorrow at noon.", "at once, on the key")
            #expect(model.requests.count == 1 && host.fieldReads == 1)
            host.type("to")
            #expect(host.ghost == "morrow at noon.")
        }
    }

    @Test func notAfterAClick() async {
        await withInterfaceLanguage("en") {
            let pointer = Pointer()
            let (host, model, clock) = field(pointer: pointer)
            host.type("See you")
            pauseEnds(host, clock)
            host.type("x")
            backspace(host)
            pointer.used = true
            host.type(" ")
            #expect(host.ghost == nil && host.fieldReads == 1)
            pointer.used = false
            pauseEnds(host, clock)
            #expect(host.fieldReads == 2 && host.ghost == "tomorrow at noon." && model.requests.count == 1, "the pause finds it kept")
        }
    }

    @Test func notAfterAKeyThatMayHaveChangedMore() async {
        await withInterfaceLanguage("en") {
            let (host, _, clock) = field()
            host.type("See you")
            pauseEnds(host, clock)
            host.type("x")
            host.press(Self.left)
            host.press(KeyEvent(keyCode: 0x7C, characters: "\u{F703}"))
            backspace(host)
            host.type(" ")
            #expect(host.ghost == nil && host.fieldReads == 1)

            let (other, _, otherClock) = field()
            other.type("See you")
            pauseEnds(other, otherClock)
            other.type("e\u{301}")
            backspace(other)
            other.document = "See you"
            other.type(" ")
            #expect(other.ghost == nil && other.fieldReads == 1)
        }
    }

    @Test func notAfterAWhileWithNoKey() async {
        await withInterfaceLanguage("en") {
            let (host, _, clock) = field()
            host.type("See you")
            pauseEnds(host, clock)
            host.type("x")
            backspace(host)
            clock.advance(AutocompleteField.knownFor + 1)
            host.type(" ")
            #expect(host.ghost == nil && host.fieldReads == 1)
        }
    }

    @Test func notAfterTextPutInElsewhere() async {
        await withInterfaceLanguage("en") {
            let (host, _, clock) = field()
            host.type("See you")
            pauseEnds(host, clock)
            host.type("x")
            backspace(host)
            host.session.autocompleteFollow(.replace("later", range: 0..<3))
            host.type(" ")
            #expect(host.ghost == nil && host.fieldReads == 1)
        }
    }
}
