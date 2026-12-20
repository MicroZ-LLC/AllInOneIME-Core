import Foundation

public extension Config {
    static let defaultVoiceLimitMinutes = 10
    static let voiceLimitMinutesRange = 1...60
    static let offeredVoiceLimits = [1, 5, 10, 30, 60]

    static func clampedVoiceLimit(_ minutes: Int) -> Int {
        min(max(minutes, voiceLimitMinutesRange.lowerBound), voiceLimitMinutesRange.upperBound)
    }

    var voiceLimit: TimeInterval { TimeInterval(Self.clampedVoiceLimit(voiceLimitMinutes) * 60) }

    var voiceLimitChoices: [Int] {
        let set = Self.clampedVoiceLimit(voiceLimitMinutes)
        return Self.offeredVoiceLimits.contains(set) ? Self.offeredVoiceLimits : (Self.offeredVoiceLimits + [set]).sorted()
    }
}

extension Config {
    static func decodeVoice(_ c: KeyedDecodingContainer<CodingKeys>, default d: Config) throws -> (Bool, Int) {
        let on = try c.decodeIfPresent(Bool.self, forKey: .voiceInput) ?? d.voiceInput
        let minutes = (try? c.decodeIfPresent(Int.self, forKey: .voiceLimitMinutes)).flatMap { $0 }
        return (on, minutes.map(clampedVoiceLimit) ?? d.voiceLimitMinutes)
    }

    func encodeVoice(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        try c.encode(voiceInput, forKey: .voiceInput)
        let minutes = Self.clampedVoiceLimit(voiceLimitMinutes)
        if minutes != Self.defaultVoiceLimitMinutes { try c.encode(minutes, forKey: .voiceLimitMinutes) }
    }
}

extension Config {
    static func whole(_ number: Double) -> Int { Int(exactly: number) ?? .min }
}
