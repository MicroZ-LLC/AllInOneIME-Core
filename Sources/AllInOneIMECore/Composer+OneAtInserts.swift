import Foundation

extension Composer {
    func oneAtInserts(_ text: String, letters: String?, now: Date, calendar: Calendar, glyphs: NamedGlyphs?) -> [OneAtInsert] {
        guard selection == nil else { return [] }
        let query = OneAtInserts.Query(
            text: text, letters: letters, composing: engineState.isComposing,
            chineseFirst: inputLanguages.first ?? .chinese == .chinese,
            traditional: chineseCharacters != .simplified, now: now, calendar: calendar,
            app: appInUse(), usage: commandUsage)
        return OneAtInserts.rows(query, glyphs: glyphs)
    }

    func lettersName(_ insert: OneAtInsert, _ letters: String) -> Bool {
        guard engineState.isComposing else { return true }
        let named = oneAtInserts(
            letters, letters: nil, now: Platform.current.clock.now, calendar: Calendar(identifier: .gregorian), glyphs: NamedGlyphs.loaded)
        return named.contains { $0.strong && $0.text == insert.text }
    }

    func lettersName(_ result: SearchResult, _ letters: String) -> Bool {
        guard engineState.isComposing else { return true }
        return OneAt.unlisted([result], after: instantResults(letters)).isEmpty
    }

    func lettersName(_ command: Command, _ letters: String) -> Bool {
        if command == .lockKeyboard { return KeyboardLockName.isMeant(by: [letters], language: messages.language) }
        let name = command.name.lowercased()
        if name.hasPrefix(letters) || command.script?.searchTerms.contains(where: { $0.hasPrefix(letters) }) == true { return true }
        guard !name.contains(letters) else { return false }
        return !engineState.isComposing || commandWords()(command).contains { $0.hasPrefix(letters) }
    }

    func putOneAt(_ insert: OneAtInsert) -> [Effect] {
        guard !secureInputActive() else { return finish(committing: insert.text) }
        commandUsage.record(insert.usageName, in: appInUse())
        return finish(committing: insert.text) + [.commandUsed(insert.usageName)]
    }
}
