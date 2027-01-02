import Testing

@testable import AllInOneIMECore

struct VoiceModeTests {
    private func recording(stoppedIn field: String?, startedIn first: String? = nil) -> VoiceMode {
        var mode = VoiceMode()
        #expect(mode.press(field: first, now: 0) == [.start(id: 1)])
        mode.hears("你好", id: 1, now: 1)
        #expect(mode.press(field: field, now: 2) == [.stop(id: 1)])
        return mode
    }

    private func finish(_ mode: inout VoiceMode, _ text: String, field: String?, id: Int = 1) -> [VoiceMode.Action] {
        mode.finished(text, id: id, field: field, now: 3, nothingHeard: "nothing")
    }

    @Test func theTextGoesWhereTheCaretIsWhenItStops() {
        var mode = recording(stoppedIn: "B", startedIn: "A")
        #expect(finish(&mode, "你好。", field: "B") == [.put("你好。")])
        #expect(mode.phase == .kept)
        mode.placed(now: 3)
        #expect(mode.phase == .placed)
        #expect(mode.tick(now: 10, limit: 600, nothingHeard: "").isEmpty)
        #expect(mode.phase == .ready && mode.text.isEmpty)
    }

    private func unsure() -> VoiceMode {
        var mode = recording(stoppedIn: "A")
        _ = finish(&mode, "你好。", field: "A")
        mode.notSeen(now: 3)
        return mode
    }

    @Test func textNotSeenInTheFieldStaysUntilItIsDealtWith() {
        var mode = unsure()
        #expect(mode.phase == .unsure)
        #expect(mode.tick(now: 1000, limit: 600, nothingHeard: "").isEmpty)
        #expect(mode.phase == .unsure && mode.text == "你好。")
        #expect(mode.copy() == [.copy("你好。")])
        #expect(mode.phase == .ready && mode.text.isEmpty)
    }

    @Test func theLastTextCanBeCopiedUntilTheNextRecording() {
        var mode = unsure()
        mode.placed(now: 4)
        #expect(mode.phase == .placed)
        _ = mode.tick(now: 100, limit: 600, nothingHeard: "")
        #expect(mode.phase == .ready && mode.text.isEmpty && mode.copyable == "你好。")
        #expect(mode.copy() == [.copy("你好。")])
        #expect(mode.copy() == [.copy("你好。")])
        _ = mode.press(field: "A", now: 101)
        #expect(mode.text.isEmpty && mode.copyable.isEmpty)
    }

    @Test func discardingForgetsTheLastText() {
        var mode = unsure()
        mode.placed(now: 4)
        _ = mode.tick(now: 100, limit: 600, nothingHeard: "")
        #expect(mode.discard().isEmpty)
        #expect(mode.phase == .ready && mode.copyable.isEmpty && mode.copy().isEmpty)
    }

    @Test func textNotSeenInTheFieldCanBePutAgain() {
        var mode = unsure()
        #expect(mode.putKept() == [.put("你好。")])
        mode.placed(now: 4)
        #expect(mode.phase == .placed)
    }

    @Test func textNotSeenInTheFieldIsNotPutTwiceByTheNextRecording() {
        var mode = unsure()
        #expect(mode.press(field: "A", now: 5) == [.start(id: 2)])
        _ = mode.press(field: "A", now: 6)
        #expect(finish(&mode, "再见。", field: "A", id: 2) == [.put("再见。")])
    }

    @Test(arguments: [("A", "B"), ("A", nil), (nil, "A"), (nil, nil)] as [(String?, String?)])
    func aFieldLeftOrMissingKeepsTheText(stopped: String?, now: String?) {
        var mode = recording(stoppedIn: stopped)
        #expect(finish(&mode, "你好", field: now).isEmpty)
        #expect(mode.phase == .kept && mode.text == "你好")
        #expect(mode.tick(now: 9999, limit: 1, nothingHeard: "").isEmpty)
        #expect(mode.putKept() == [.put("你好")])
        #expect(mode.copy() == [.copy("你好")])
        #expect(mode.phase == .ready && mode.text.isEmpty)
    }

    @Test func whatIsKeptIsCarriedIntoTheNextRecording() {
        var mode = recording(stoppedIn: nil)
        _ = finish(&mode, "Hello", field: nil)
        #expect(mode.press(field: "A", now: 5) == [.start(id: 2)])
        mode.hears("world", id: 2, now: 6)
        #expect(mode.text == "Hello world")
        #expect(mode.discard() == [.cancel(id: 2)])
        #expect(mode.phase == .kept && mode.text == "Hello")
        #expect(mode.press(field: "A", now: 7) == [.start(id: 3)])
        #expect(mode.press(field: "A", now: 8) == [.stop(id: 3)])
        #expect(finish(&mode, "again", field: "A", id: 3) == [.put("Hello again")])
    }

    @Test func aFailureKeepsWhatWasHeard() {
        var mode = recording(stoppedIn: "A")
        mode.failed("no microphone", id: 1, now: 3)
        #expect(mode.phase == .failed("no microphone") && mode.text == "你好")
        #expect(mode.tick(now: 20, limit: 600, nothingHeard: "").isEmpty)
        #expect(mode.phase == .kept)
    }

    @Test func nothingHeardIsSaidAndGoesAway() {
        var mode = recording(stoppedIn: "A")
        #expect(finish(&mode, " \n", field: "A").isEmpty)
        #expect(mode.phase == .failed("nothing"))
        _ = mode.tick(now: 20, limit: 600, nothingHeard: "")
        #expect(mode.phase == .ready)
    }

    @Test func anOldRecordingIsNotHeard() {
        var mode = recording(stoppedIn: "A")
        #expect(mode.discard() == [.cancel(id: 1)])
        #expect(mode.press(field: "A", now: 4) == [.start(id: 2)])
        mode.hears("old", id: 1, now: 5)
        #expect(finish(&mode, "old", field: "A").isEmpty)
        #expect(mode.phase == .listening && mode.text.isEmpty)
    }

    @Test func silenceTheLimitAndLeavingStopWithoutPutting() {
        for (now, limit) in [(31.0, 600.0), (20.0, 15.0)] {
            var mode = VoiceMode()
            _ = mode.press(field: "A", now: 0)
            mode.hears("你好", id: 1, now: 1)
            #expect(mode.tick(now: 14, limit: 600, nothingHeard: "").isEmpty)
            #expect(mode.tick(now: now, limit: limit, nothingHeard: "") == [.stop(id: 1)])
            #expect(finish(&mode, "你好", field: "A").isEmpty)
            #expect(mode.phase == .kept)
        }
        var mode = VoiceMode()
        _ = mode.press(field: "A", now: 0)
        #expect(mode.away(now: 1) == [.stop(id: 1)])
    }

    @Test func anAnswerThatNeverComesKeepsWhatWasHeard() {
        var mode = recording(stoppedIn: "A")
        #expect(mode.press(field: "A", now: 3).isEmpty)
        #expect(mode.tick(now: 27, limit: 600, nothingHeard: "") == [.cancel(id: 1)])
        #expect(mode.phase == .kept && mode.text == "你好")
    }
}
