import Foundation
import Testing
import AllInOneIMECore

struct Review076HostCallRecordingTests {

    @Test func aRectThatIsNotFiniteIsRecordedWithoutCrashing() async {
        await #expect(processExitsWith: .success, "recording NSRect.null's infinite origin") {
            let recording = HostCallRecording(keepsText: false)
            let line = recording.call("firstRect", at: 1, [
                "range": .range(location: 3, length: 0),
                "answer": .rect(x: .infinity, y: .infinity, width: 0, height: 0),
            ])
            guard let read = HostCallRecording.parse(line), read.kind == .call, read.name == "firstRect",
                  read.range("range") == 3..<3 else { exit(EXIT_FAILURE) }
        }
    }

    @Test func aNaNOrAnInfinitePointIsRecordedWithoutCrashing() async {
        await #expect(processExitsWith: .success, "recording a NaN rect and an infinite point") {
            let recording = HostCallRecording(keepsText: false)
            let lines = [
                recording.call("firstRect", at: 1, ["answer": .rect(x: 0, y: .nan, width: 10, height: 18), "count": .int(2)]),
                recording.call("characterIndex", at: 1, ["point": .point(x: -.infinity, y: 4), "count": .int(2)]),
            ]
            for line in lines {
                guard let read = HostCallRecording.parse(line), read.number("count") == 2 else { exit(EXIT_FAILURE) }
            }
        }
    }

    @Test(arguments: [
        KeyEvent(keyCode: 0x0E, characters: "", charactersIgnoringModifiers: "", modifiers: [.option, .leftOption]),
        KeyEvent(keyCode: 0x21, characters: "", charactersIgnoringModifiers: ""),
        KeyEvent(keyCode: 0x21, characters: "", charactersIgnoringModifiers: "", modifiers: [.shift, .leftShift]),
    ])
    func aDeadKeyIsRecordedWithoutItsKeyCode(_ deadKey: KeyEvent) throws {
        try #require(deadKey.characters.isEmpty && deadKey.charactersIgnoringModifiers.isEmpty)
        let redacted = HostCallRecording(keepsText: false)
        let line = redacted.event("keyDown", at: 0, redacted.key(deadKey))
        let read = try #require(HostCallRecording.parse(line))
        #expect(read.fields["code"] == nil && read.number("code") == nil && !line.contains("\"code\""),
                "a dead key's hardware key code is in a recording that keeps no text: \(line)")
        #expect(read.string("chars") == nil, "its characters are recorded: \(line)")

        var marked = deadKey
        marked.isDeadKey = true
        marked.characters = "´"
        let markedLine = redacted.event("keyDown", at: 0, redacted.key(marked))
        let markedRead = try #require(HostCallRecording.parse(markedLine))
        #expect(markedRead.fields["code"] == nil && !markedLine.contains("\"code\"") && markedRead.string("chars") == nil
                    && !markedLine.contains("´"),
                "a key marked dead is recorded with its code or accent: \(markedLine)")

        let kept = HostCallRecording(keepsText: true)
        let keptRead = try #require(HostCallRecording.parse(kept.event("keyDown", at: 0, kept.key(deadKey))))
        #expect(keptRead.number("code") == Double(deadKey.keyCode), "the recording that keeps text has the key code")
    }

    @Test func keysThatTypeNothingKeepTheirCodes() throws {
        let redacted = HostCallRecording(keepsText: false)
        let enter = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r")
        let read = try #require(HostCallRecording.parse(redacted.event("keyDown", at: 0, redacted.key(enter))))
        #expect(read.string("key") == "enter" && read.number("code") == Double(VirtualKey.returnKey))
        let paste = KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)
        let shortcut = try #require(HostCallRecording.parse(redacted.event("keyDown", at: 0, redacted.key(paste))))
        #expect(shortcut.string("chars") == "v" && shortcut.number("code") == 9)
    }

    @Test(arguments: ["[1e100,0]", "[0,1e100]", "[5,-9]", "[9.2e18,9.2e18]", "[-1e100,3]"])
    func aMalformedRangeReadsBackAsNone(_ range: String) async {
        await #expect(processExitsWith: .success, "reading back the range \(range)") { [range] in
            guard let line = HostCallRecording.parse("{\"call\":\"selectedRange\",\"t\":0.5,\"answer\":\(range)}") else {
                exit(EXIT_FAILURE)
            }
            exit(line.range("answer") == nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func aMalformedLengthReadsBackAsNone() async {
        await #expect(processExitsWith: .success, "reading back the length 1e100") {
            guard let line = HostCallRecording.parse("{\"call\":\"insertText\",\"t\":0.5,\"text\":{\"len\":1e100}}") else {
                exit(EXIT_FAILURE)
            }
            exit(line.length("text") == nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func wellFormedRangesStillReadBack() throws {
        let line = try #require(HostCallRecording.parse("{\"call\":\"selectedRange\",\"t\":0.5,\"answer\":[3,4],\"none\":null}"))
        #expect(line.range("answer") == 3..<7 && line.range("none") == nil && line.range("missing") == nil)
    }
}
