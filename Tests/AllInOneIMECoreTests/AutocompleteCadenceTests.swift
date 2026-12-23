import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class CadenceClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 2000
    var now: TimeInterval {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

@Suite(.serialized)
struct AutocompleteCadenceTests {
    struct Typist {
        let host: FakeHost
        let model: ContinuingModel
        let clock: CadenceClock
        let store: AutocompleteStore
        private(set) var pending: [(timer: TimerID, at: TimeInterval)] = []
        private(set) var lastPause: TimeInterval?
        private var seen = 0

        init(answer: String = " and more.", store: AutocompleteStore = AutocompleteStore(), _ settings: Config? = nil) {
            var config = settings ?? .default
            if settings == nil {
                config.provider = .apple
                config.uiLanguage = "en"
                config.setOrder([Language.english])
                config.setOrder([OutputLanguage.english, .chinese])
                config.autocomplete = true
            }
            let fixed = config
            model = ContinuingModel { _ in answer }
            clock = CadenceClock()
            self.store = store
            var services = SessionServices(converter: Converter(loadConfig: { fixed }, appleModel: model), loadSettings: { fixed })
            let engine = FakeEngine()
            services.levelOne = { .engine(engine) }
            let clock = clock
            services.uptime = { clock.now }
            services.autocomplete = store
            host = FakeHost(services: services)
            host.app = "com.apple.TextEdit"
            host.appTypesKeys = true
            host.focus()
        }

        private mutating func note() {
            for timer in host.timers.dropFirst(seen) {
                guard case .autocomplete = timer else { continue }
                lastPause = host.timerDelays[timer]
                pending.append((timer, clock.now + (lastPause ?? 0)))
            }
            seen = host.timers.count
        }

        mutating func wait(until time: TimeInterval) {
            while let next = pending.filter({ $0.at <= time }).min(by: { $0.at < $1.at }) {
                pending.removeAll { $0.timer == next.timer }
                clock.now = max(clock.now, next.at)
                host.fireTimers { $0 == next.timer }
                seen = host.timers.count
                host.settle(timeout: 20) { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
                note()
            }
            clock.now = max(clock.now, time)
        }

        mutating func type(_ text: String, every interval: TimeInterval, rest: TimeInterval = 0) {
            for (index, character) in text.enumerated() {
                if index > 0 { wait(until: clock.now + interval) }
                host.type(String(character))
                note()
            }
            wait(until: clock.now + max(rest, interval))
        }

        var reads: Int { host.fieldReads }
        var requests: Int { store.metrics.asked }
    }

    static let sentences = ["Thanks for the update.", " The report you wrote was a pleasure to read.", " Let me know if you have any questions."]

    @Test(.bug(id: "AC-12", "the pause is shorter than the time between keys: a read and a request for nearly every key"),
          arguments: [" and more.", ""])
    func typingThreeSentencesAtFiveKeysASecondAsksOnlyAtThePauses(_ answer: String) async {
        await withInterfaceLanguage("en") {
            var typist = Typist(answer: answer)
            for sentence in Self.sentences { typist.type(sentence, every: 0.2, rest: 1) }
            let keys = Self.sentences.joined().count
            print("AC-12 cadence (answer \(answer.debugDescription)): \(keys) keys at 5 a second, 1 s after each sentence: \(typist.reads) reads, \(typist.requests) requests")
            #expect(typist.reads == 3 && typist.requests == 3, "\(keys) keys: \(typist.reads) reads, \(typist.requests) requests")
        }
    }

    @Test(.bug(id: "AC-12", "the pause doesn't follow the user's typing"))
    func thePauseFollowsTheUsersRhythm() async {
        await withInterfaceLanguage("en") {
            var typist = Typist(answer: "")
            typist.type(Self.sentences[0], every: 0.4, rest: 1)
            let (reads, requests) = (typist.reads, typist.requests)
            typist.type(Self.sentences[1], every: 0.4, rest: 1)
            #expect(typist.reads - reads == 1 && typist.requests - requests == 1, "\(typist.reads - reads) reads, \(typist.requests - requests) requests")
            #expect(typist.lastPause.map { abs($0 - 0.6) < 0.001 } == true, "\(String(describing: typist.lastPause))")
        }
        var rhythm = Autocomplete.Rhythm()
        #expect(rhythm.pause(0.35) == 0.35)
        for n in 0..<4 { rhythm.key(at: Double(n) * 0.1) }
        #expect(rhythm.median == nil && rhythm.pause(0.35) == 0.35)
        for n in 4..<10 { rhythm.key(at: Double(n) * 0.1) }
        #expect(rhythm.pause(0.35) == 0.35 && rhythm.pause(0.5) == 0.5)
        var slow = Autocomplete.Rhythm()
        for n in 0..<10 { slow.key(at: Double(n) * 0.5) }
        #expect(slow.pause(0.35) == 0.75)
        slow.key(at: 100)
        #expect(slow.intervals.count == 9)
        var slowest = Autocomplete.Rhythm()
        for n in 0..<10 { slowest.key(at: Double(n) * 1.4) }
        #expect(slowest.pause(0.35) == Autocomplete.Rhythm.longest)
    }

    @Test(.bug(id: "AC-12", "one or two letters in an empty field are asked about"))
    func aWordToGoOnFromFirst() async {
        func asks(_ before: String) -> Bool { Autocomplete.context(FieldText(before: before, after: "")) != nil }
        #expect(!asks("is") && !asks("Hi") && !asks("Long line\nok") && !asks("你"))
        #expect(asks("iss") && asks("Hi ") && asks("Hi,") && asks("I w") && asks("你好") && asks("Hello wor") && asks("Line\nI am"))
        await withInterfaceLanguage("en") {
            var typist = Typist(answer: "a")
            typist.type("is", every: 0.2, rest: 1)
            #expect(typist.reads == 1 && typist.requests == 0 && typist.host.ghost == nil)
        }
    }

    @Test(.bug(id: "AC-12", "a longer pause leaves the model less time"))
    func tooLateCountsFromTheRequest() async {
        await withInterfaceLanguage("en") {
            let typist = Typist(answer: "")
            typist.model.hold = true
            typist.host.type("Hello wor")
            typist.clock.now += 1.2
            typist.host.fireTimers { if case .autocomplete = $0 { true } else { false } }
            #expect(typist.host.settle(timeout: 20, until: typist.model.isWaiting))
            typist.clock.now += 1.5
            typist.model.release("ld, how are you?")
            #expect(typist.host.settle(timeout: 20) { typist.host.ghost != nil })
            #expect(typist.host.ghost == "ld, how are you?" && typist.store.metrics.late == 0)
        }
    }
}
