import Foundation

extension Composer {
    func oneAtInserts(_ text: String, letters: String?, now: Date, calendar: Calendar, glyphs: NamedGlyphs?) -> [OneAtInsert] {
        guard selection == nil else { return [] }
        let query = OneAtInserts.Query(text: text, letters: letters, composing: engineState.isComposing,
                                       chineseFirst: inputLanguages.first ?? .chinese == .chinese,
                                       traditional: chineseCharacters != .simplified, now: now, calendar: calendar,
                                       app: appInUse(), usage: commandUsage)
        return OneAtInserts.rows(query, glyphs: glyphs)
    }

    func putOneAt(_ insert: OneAtInsert) -> [Effect] {
        guard !secureInputActive() else { return finish(committing: insert.text) }
        commandUsage.record(insert.usageName, in: appInUse())
        return finish(committing: insert.text) + [.commandUsed(insert.usageName)]
    }
}
