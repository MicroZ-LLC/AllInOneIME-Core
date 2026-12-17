import Crypto
import Foundation

extension LearnedStore.Contents {
    /// What a move of `apps` and `picks` is known by (`movedIn`): a hash of them, so the same legacy file moved again is
    /// the same move, and nothing else is.
    static func source(_ apps: [String], _ picks: [SuggestionPick]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = (try? encoder.encode(picks)) ?? Data()
        let all = Data(apps.map { $0.lowercased() }.sorted().joined(separator: "\n").utf8) + Data([0]) + bytes
        return SHA256.hash(data: all).map { String(format: "%02x", $0) }.joined()
    }

    /// `apps` and `picks` moved in (`LearnedStore.moveIn`) from `source`: the apps not listed yet, the picks first, the
    /// move marked; nothing when this source was moved in already. What was added.
    mutating func moveIn(_ apps: [String], _ picks: [SuggestionPick], from source: String, at date: Date) -> LearnedStore.MovedIn {
        var added = LearnedStore.MovedIn()
        guard !movedIn.contains(source) else { return added }
        for app in apps where !app.isEmpty && typosOff[app.lowercased()] == nil {
            let entry = LearnedStore.TyposOff(app: app, since: date)
            typosOff[app.lowercased()] = entry
            added.apps[app.lowercased()] = entry
        }
        let all = picks + self.picks
        self.picks = Array(all.suffix(LearnedStore.picksKept))
        added.picks = Array(picks.dropFirst(all.count - self.picks.count))  // those of them cut by the limit: not added
        movedIn.append(source)
        added.source = source
        return added
    }

    /// `added` taken out again (what was changed since kept): the apps as they were added, the picks if still first, the
    /// move's mark.
    mutating func undo(_ added: LearnedStore.MovedIn) {
        for (key, entry) in added.apps where typosOff[key] == entry { typosOff[key] = nil }
        if !added.picks.isEmpty, picks.starts(with: added.picks) { picks.removeFirst(added.picks.count) }
        if let source = added.source { movedIn.removeAll { $0 == source } }
    }
}
