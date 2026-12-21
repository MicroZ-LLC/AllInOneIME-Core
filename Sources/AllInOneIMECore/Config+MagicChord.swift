import Foundation

extension Config {
    static func decodeMagicKey(_ c: KeyedDecodingContainer<CodingKeys>) -> (commandTrigger: String, magicChord: KeyShortcut?, commandTriggerOn: Bool) {
        let trigger = (try? c.decodeIfPresent(String.self, forKey: .commandTrigger)).flatMap { $0 } ?? "@"
        let chord = (try? c.decodeIfPresent(KeyShortcut.self, forKey: .magicChord)).flatMap { $0 }
        let kept = chord.map(withUsage).flatMap(keptChord)
        let on = kept == nil || ((try? c.decodeIfPresent(Bool.self, forKey: .commandTriggerOn)).flatMap { $0 } ?? true)
        return (validCommandTrigger(trigger) ? trigger : "@", kept, on)
    }

    var triggerWhileOn: String? { commandTriggerOn ? commandTrigger : nil }

    public mutating func chooseCommandTrigger(_ symbol: String) {
        commandTrigger = symbol
        commandTriggerOn = true
    }

    private static func withUsage(_ chord: KeyShortcut) -> KeyShortcut {
        guard chord.usage == 0 else { return chord }
        var completed = chord
        completed.usage = MacKeyCodes.usage(chord.keyCode)
        return completed
    }

    private static func keptChord(_ chord: KeyShortcut) -> KeyShortcut? {
        guard let problem = MagicChord.problem(chord, actionKey: nil) else { return chord }
        log.notice("magicChord dropped: \(String(describing: problem))")
        return nil
    }

    func encodeMagicKey(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        if commandTrigger != "@" { try c.encode(commandTrigger, forKey: .commandTrigger) }
        try c.encodeIfPresent(magicChord, forKey: .magicChord)
        if !commandTriggerOn { try c.encode(false, forKey: .commandTriggerOn) }
    }
}
