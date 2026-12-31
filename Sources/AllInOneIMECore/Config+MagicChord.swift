import Foundation

extension Config {
    static func decodeMagicKey(_ c: KeyedDecodingContainer<CodingKeys>) -> (commandTrigger: String, magicChord: KeyShortcut?) {
        let trigger = (try? c.decodeIfPresent(String.self, forKey: .commandTrigger)).flatMap { $0 } ?? "@"
        let chord = (try? c.decodeIfPresent(KeyShortcut.self, forKey: .magicChord)).flatMap { $0 }
        return (validCommandTrigger(trigger) ? trigger : "@", chord.map(withUsage).flatMap(keptChord))
    }

    public var triggerWhileOn: String? { commandTriggerOn ? commandTrigger : nil }

    public var commandPrefix: String { triggerWhileOn ?? "" }

    public func triggered(_ text: String, terms: PlatformTerms = Platform.current.terms) -> String {
        UIText.triggered(text, trigger: commandTrigger, chord: magicChord, terms: terms)
    }

    public mutating func chooseCommandTrigger(_ symbol: String) {
        commandTrigger = symbol
        magicChord = nil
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
    }
}
