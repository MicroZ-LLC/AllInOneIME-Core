import Foundation

extension LearnedStore.Contents {
    /// `apps` and `picks` moved in (`LearnedStore.moveIn`): the apps not listed yet, the picks first, unless the picks
    /// kept start with them already (a move whose write went through, the shell's removal not): what was added.
    mutating func moveIn(_ apps: [String], _ picks: [SuggestionPick], at date: Date) -> LearnedStore.MovedIn {
        var added = LearnedStore.MovedIn()
        for app in apps where !app.isEmpty && typosOff[app.lowercased()] == nil {
            let entry = LearnedStore.TyposOff(app: app, since: date)
            typosOff[app.lowercased()] = entry
            added.apps[app.lowercased()] = entry
        }
        guard !self.picks.starts(with: picks) else { return added }
        let all = picks + self.picks
        self.picks = Array(all.suffix(LearnedStore.picksKept))
        added.picks = Array(picks.dropFirst(all.count - self.picks.count))  // those of them cut by the limit: not added
        return added
    }

    /// `added` taken out again (what was changed since kept): the apps as they were added, the picks if still first.
    mutating func undo(_ added: LearnedStore.MovedIn) {
        for (key, entry) in added.apps where typosOff[key] == entry { typosOff[key] = nil }
        if !added.picks.isEmpty, picks.starts(with: added.picks) { picks.removeFirst(added.picks.count) }
    }
}
