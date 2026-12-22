import Foundation
import Testing
@testable import AllInOneIMECore

private let pairs = [PluginSample(typed: "100 USD CNY", result: "100 USD = 670.69 CNY"),
                     PluginSample(typed: "1000 日元 人民币", result: "1000 JPY = 47 CNY"),
                     PluginSample(typed: "USD JPY", result: "1 USD = 150 JPY")]

private struct Frame: Equatable {
    var sample: Int
    var typed: String
    var result: String?
}

private func frame(_ samples: [PluginSample], _ seconds: TimeInterval, still: Bool = false) -> Frame {
    let got = PluginStage.demoFrame(samples, at: seconds, reduceMotion: still)
    return Frame(sample: got.sample, typed: got.typed, result: got.result)
}

private let times = stride(from: 0.0, through: 120.0, by: 0.02).map { $0 }

private func expectConsistent(_ shown: Frame, _ samples: [PluginSample]) throws {
    try #require(samples.indices.contains(shown.sample))
    let sample = samples[shown.sample]
    #expect(sample.typed.hasPrefix(shown.typed))
    if let result = shown.result {
        #expect(result == sample.result)
        #expect(shown.typed == sample.typed)
    }
}

@Suite("PluginLibraryPage079: demo frames")
struct PluginLibraryPage079DemoAcceptanceTests {
    @Test("every frame is a sample being typed, the result only after all of it")
    func consistent() throws {
        for seconds in times {
            try expectConsistent(frame(pairs, seconds), pairs)
        }
        try expectConsistent(frame(pairs, 1_000_000), pairs)
    }

    @Test("it starts on the first sample with no result")
    func start() {
        let first = frame(pairs, 0)
        #expect(first.sample == 0)
        #expect(first.result == nil)
        #expect(first.typed.count < pairs[0].typed.count)
    }

    @Test("every sample is typed out and then shows its result")
    func playsAll() {
        let frames = times.map { frame(pairs, $0) }
        for (number, sample) in pairs.enumerated() {
            let mine = frames.filter { $0.sample == number }
            #expect(mine.contains { !$0.typed.isEmpty && $0.typed.count < sample.typed.count && $0.result == nil })
            #expect(mine.contains { $0.typed == sample.typed && $0.result == sample.result })
        }
    }

    @Test("the same time gives the same frame")
    func pure() {
        for seconds in [0, 0.5, 3, 17.25] as [TimeInterval] {
            #expect(frame(pairs, seconds) == frame(pairs, seconds))
        }
    }

    @Test("a link plugin's samples are typed with no result")
    func link() throws {
        let samples = [PluginSample(typed: "see you Friday", result: nil)]
        let frames = times.map { frame(samples, $0) }
        for shown in frames {
            try expectConsistent(shown, samples)
            #expect(shown.result == nil)
        }
        #expect(frames.contains { $0.typed == "see you Friday" })
    }

    @Test("with Reduce Motion it is a still: one sample typed, with its result")
    func still() throws {
        let first = frame(pairs, 0, still: true)
        try #require(pairs.indices.contains(first.sample))
        #expect(first.typed == pairs[first.sample].typed)
        #expect(first.result == pairs[first.sample].result)
        for seconds in times {
            #expect(frame(pairs, seconds, still: true) == first)
        }
    }

    @Test("with Reduce Motion a link sample is a still without a result")
    func stillLink() {
        let samples = [PluginSample(typed: "hello", result: nil)]
        #expect(frame(samples, 0, still: true) == Frame(sample: 0, typed: "hello", result: nil))
        #expect(frame(samples, 60, still: true) == Frame(sample: 0, typed: "hello", result: nil))
    }

    @Test("no samples give an empty frame", arguments: [false, true])
    func none(still: Bool) {
        for seconds in [0, 1, 100] as [TimeInterval] {
            let shown = frame([], seconds, still: still)
            #expect(shown.typed.isEmpty)
            #expect(shown.result == nil)
        }
    }
}
