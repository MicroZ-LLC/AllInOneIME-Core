import Foundation

public enum Trial: String, CaseIterable, Identifiable, Sendable {
    case scriptMaker, pinyinOffer, reselect, voiceModel, voiceMode, newMarks, startGame

    public var id: String { rawValue }

    enum FileKey: String, CodingKey { case trials }

    static func read(from decoder: Decoder) -> Set<Trial> {
        let names = (try? decoder.container(keyedBy: FileKey.self).decodeIfPresent([String].self, forKey: .trials)).flatMap { $0 } ?? []
        return Set(names.compactMap(Trial.init(rawValue:)))
    }

    static func write(_ trials: Set<Trial>, to encoder: Encoder) throws {
        guard !trials.isEmpty else { return }
        var file = encoder.container(keyedBy: FileKey.self)
        try file.encode(trials.map(\.rawValue).sorted(), forKey: .trials)
    }
}

public extension Config {
    func tries(_ trial: Trial) -> Bool { trials.contains(trial) }

    mutating func setTrial(_ trial: Trial, on: Bool) {
        if on { trials.insert(trial) } else { trials.remove(trial) }
    }
}
