import Foundation

public struct SpeechTimeline: Sendable {
    public struct Piece: Equatable, Sendable {
        public var samples: [Float]
        public var settles: Bool
        var end: Int
    }

    public static let sampleRate = 16_000
    static let frame = sampleRate / 50
    static let betweenLooks = sampleRate
    static let settlesFrom = 12 * sampleRate
    static let settlesBy = 28 * sampleRate
    static let pauseFrames = 15
    static let shortest = sampleRate / 2
    static let quiet: Float = 0.003

    private var samples: [Float] = []
    private var loudness: [Float] = []
    private var lookedAt = 0
    private var settled = ""
    private var latest = ""

    public init() {}

    public var text: String { SpeechText.joined(settled, latest) }

    public mutating func add(_ more: [Float]) {
        samples += more
        while (loudness.count + 1) * Self.frame <= samples.count {
            let start = loudness.count * Self.frame
            let power = samples[start..<(start + Self.frame)].reduce(Float(0)) { $0 + $1 * $1 } / Float(Self.frame)
            loudness.append(power.squareRoot())
        }
    }

    public mutating func nextPiece() -> Piece? {
        if let cut = settlingPoint() { return piece(upTo: cut, settles: true) }
        guard samples.count - lookedAt >= Self.betweenLooks else { return nil }
        lookedAt = samples.count
        return hasSpeech(upTo: samples.count) ? piece(upTo: samples.count, settles: false) : nil
    }

    public func lastPiece() -> Piece? {
        guard samples.count >= Self.shortest, hasSpeech(upTo: samples.count) else { return nil }
        return piece(upTo: samples.count, settles: true)
    }

    public mutating func heard(_ said: String, in piece: Piece) {
        guard piece.settles else {
            latest = SpeechText.unfinished(said)
            return
        }
        (settled, latest) = (SpeechText.joined(settled, said), "")
        samples.removeFirst(min(piece.end, samples.count))
        loudness.removeAll()
        lookedAt = 0
        add([])
    }

    private func piece(upTo end: Int, settles: Bool) -> Piece {
        Piece(samples: Array(samples[..<end]), settles: settles, end: end)
    }

    private func hasSpeech(upTo end: Int) -> Bool {
        loudness.prefix(end / Self.frame).contains { $0 > Self.quiet }
    }

    private func settlingPoint() -> Int? {
        guard samples.count >= Self.settlesFrom else { return nil }
        if let pause = lastPause() { return pause * Self.frame }
        guard samples.count >= Self.settlesBy else { return nil }
        let recent = loudness.indices.suffix(loudness.count / 3)
        return recent.min { loudness[$0] < loudness[$1] }.map { ($0 + 1) * Self.frame }
    }

    private func lastPause() -> Int? {
        var run = 0
        for index in loudness.indices.reversed() {
            run = loudness[index] <= Self.quiet ? run + 1 : 0
            if run == Self.pauseFrames, index * Self.frame >= Self.settlesFrom / 3 { return index + Self.pauseFrames / 2 }
        }
        return nil
    }
}
