import Foundation
import Testing

@testable import AllInOneIMECore

struct SpeechTimelineTests {
    private func talk(_ seconds: Double) -> [Float] {
        (0..<Int(seconds * Double(SpeechTimeline.sampleRate))).map { 0.1 * sin(Float($0) * 0.1) }
    }

    private func silence(_ seconds: Double) -> [Float] { Array(repeating: 0, count: Int(seconds * Double(SpeechTimeline.sampleRate))) }

    @Test func looksAgainOnceASecond() throws {
        var line = SpeechTimeline()
        line.add(talk(0.9))
        let tooEarly = line.nextPiece()
        #expect(tooEarly == nil)
        line.add(talk(0.2))
        let firstFound = line.nextPiece()
        let first = try #require(firstFound)
        #expect(!first.settles)
        line.heard("你好。", in: first)
        #expect(line.text == "你好")
        let tooSoon = line.nextPiece()
        #expect(tooSoon == nil)
        line.add(talk(1))
        let secondFound = line.nextPiece()
        let second = try #require(secondFound)
        #expect(second.samples.count > first.samples.count)
        line.heard("你好吗", in: second)
        #expect(line.text == "你好吗")
    }

    @Test func silenceIsNeverRecognized() {
        var line = SpeechTimeline()
        line.add(silence(3))
        let next = line.nextPiece()
        #expect(next == nil && line.lastPiece() == nil && line.text.isEmpty)
    }

    @Test func aSliverOfSoundIsLeftOut() {
        var line = SpeechTimeline()
        line.add(talk(0.4))
        #expect(line.lastPiece() == nil)
        line.add(talk(0.2))
        #expect(line.lastPiece() != nil)
    }

    @Test func theLastPieceKeepsItsPunctuation() throws {
        var line = SpeechTimeline()
        line.add(talk(2))
        let last = try #require(line.lastPiece())
        line.heard("我们开会吧。", in: last)
        #expect(line.text == "我们开会吧。")
    }

    @Test func aLongTalkSettlesAtAPauseAndGoesOn() throws {
        var line = SpeechTimeline()
        line.add(talk(10) + silence(1) + talk(5))
        let pieceFound = line.nextPiece()
        let piece = try #require(pieceFound)
        #expect(piece.settles)
        let seconds = Double(piece.samples.count) / Double(SpeechTimeline.sampleRate)
        #expect(seconds > 10 && seconds < 11, "\(seconds)")
        line.heard("first part.", in: piece)
        let lastFound = line.lastPiece()
        let last = try #require(lastFound)
        #expect(last.samples.count + piece.samples.count == Int(16 * Double(SpeechTimeline.sampleRate)))
        line.heard("Second part", in: last)
        #expect(line.text == "first part. Second part")
    }

    @Test func talkWithNoPauseSettlesBeforeItGetsTooLong() throws {
        var line = SpeechTimeline()
        line.add(talk(20))
        let earlyFound = line.nextPiece()
        let early = try #require(earlyFound)
        #expect(!early.settles)
        line.add(talk(9))
        let pieceFound = line.nextPiece()
        let piece = try #require(pieceFound)
        #expect(piece.settles && piece.samples.count <= 29 * SpeechTimeline.sampleRate)
    }

    @Test func theAnswersFormIsTakenOff() {
        #expect(SpeechText.heard(in: "language Chinese<asr_text>我们开会吧。 ", words: "") == "我们开会吧。")
        #expect(SpeechText.heard(in: "我们开会吧。", words: "甲、乙") == "我们开会吧。")
    }

    @Test(arguments: [" ", "、", ", "]) func theWordListNeverGoesIn(_ separator: String) {
        let words = ["AllInOneIME", "merge", "API", "timeout", "deploy"]
        let said = "你让张梓涵把 " + words.joined(separator: separator)
        #expect(SpeechText.heard(in: said, words: words.joined(separator: " ")) == "你让张梓涵把")
        #expect(SpeechText.heard(in: "API 没问题就 merge", words: words.joined(separator: " ")) == "API 没问题就 merge")
    }

    @Test func theWordListStaysShort() {
        let many = (0..<150).map { JargonEntry(term: "term number \($0)", meaning: "kept out") }
        let list = SpeechWords.list(from: many)
        #expect(list.count <= SpeechWords.longest && list.hasPrefix("term number 0 term number 1") && !list.contains("kept out"))
        #expect(SpeechWords.list(from: []).isEmpty)
    }
}
