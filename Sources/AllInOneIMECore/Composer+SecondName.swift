import Foundation

extension Composer {
    typealias SecondName = (query: String, at: String.Index)

    struct SecondNames {
        var offered: (generation: Int, commands: [Command]) = (-1, [])
        var matched: (for: Key, commands: [Command])?

        struct Key: Equatable {
            var draft: String
            var generation: Int
            var usage: CommandUsage
            var app: String?
        }
    }

    var palette: SecondName? { secondName.flatMap { matches(for: $0).isEmpty ? nil : $0 } }

    var secondName: SecondName? {
        guard commandTriggerOn, !isLevelTwo, voice == .off, !engineState.isComposing, tail.isEmpty, let at = triggerBeforeName,
            at != draft.startIndex
        else { return nil }
        let query = draft[draft.index(after: at)...]
        guard query.first?.isNumber != true else { return nil }
        let before = draft[draft.index(before: at)]
        guard draftCommand != nil, !takesTextAsTyped, WritingMode.mayStandBeforeAName(before) else { return nil }
        return (String(query), at)
    }

    private var triggerBeforeName: String.Index? {
        let trigger = triggerCharacter
        var at = draft.endIndex
        while at > draft.startIndex {
            at = draft.index(before: at)
            let c = draft[at]
            if c == trigger { return at }
            guard c.isASCII, c.isLetter || c.isNumber else { return nil }
        }
        return nil
    }

    func matches(for name: SecondName) -> [Command] {
        let key = SecondNames.Key(draft: draft, generation: commandsGeneration, usage: commandUsage, app: appInUse())
        if let known = secondNames.matched, known.for == key { return known.commands }
        let found = named(name.query, in: commands(after: draft[..<name.at]))
        secondNames.matched = (key, found)
        return found
    }

    func named(_ query: String, in commands: [Command]) -> [Command] {
        let found = Command.palette(query, in: commands, usage: commandUsage, app: appInUse(), limit: .max), start = query.lowercased()
        let begins = found.contains {
            $0.name.lowercased().hasPrefix(start) || $0.script?.searchTerms.contains { $0.hasPrefix(start) } == true
        }
        return begins ? found : []
    }

    func commands(after written: Substring) -> [Command] {
        if secondNames.offered.generation != commandsGeneration {
            secondNames.offered = (commandsGeneration, commands.filter(CommandPlan.canBeInner))
        }
        guard let draftCommand, draftCommand.kind == .convert else { return secondNames.offered.commands }
        let pairs = commands.prefix { $0.custom == nil && $0.plugin == nil && $0.script == nil }
            .filter { $0.kind == .convert && $0 != draftCommand && WritingMode.place(of: commandTrigger + $0.name, in: written) == nil }
        return pairs + secondNames.offered.commands
    }
}
