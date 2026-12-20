import Foundation

extension Config {
    static func decodeMagicKey(_ c: KeyedDecodingContainer<CodingKeys>) -> (commandTrigger: String, magicChord: KeyShortcut?) {
        let trigger = (try? c.decodeIfPresent(String.self, forKey: .commandTrigger)).flatMap { $0 } ?? "@"
        let chord = (try? c.decodeIfPresent(KeyShortcut.self, forKey: .magicChord)).flatMap { $0 }
        return (validCommandTrigger(trigger) ? trigger : "@", chord.flatMap(keptChord))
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
