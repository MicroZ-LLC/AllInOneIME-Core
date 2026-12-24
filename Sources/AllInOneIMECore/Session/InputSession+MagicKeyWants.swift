import Foundation

extension InputSession {
    func magicKeyWants(for key: KeyEvent, given context: FieldContext, config: Config, mayRead: Bool) -> FieldContext.Parts {
        guard !composer.isLevelTwo, composer.draft.isEmpty, let engine = composer.engine, !engine.snapshot().isComposing else { return [] }
        let byCharacter = config.commandTriggerOn && key.printableText == config.commandTrigger
        guard byCharacter || config.magicChord?.matches(key, roles: composer.modifierRoles) == true else { return [] }
        var wants: FieldContext.Parts = []
        let staysHere = (context.field ?? field).textStaysHere
        if !staysHere {
            if byCharacter { wants.formUnion(lastTyped.caretOffsetRead.sentText == nil ? .beforeCaret : [.beforeCaret, .selectedRange]) }
            if mayRead || selectionRangeMayBeRead(given: context) { wants.insert(.selectedRange) }
        }
        if passwordField(for: context) == nil { wants.insert(.passwordField) }
        if !staysHere, mayRead, !byCharacter || characterOpensHere(context: context, key: key, wants: wants),
           usesSelection(in: (context.field ?? field).app, config: config) {
            wants.formUnion([.selection, .selectedRange])
        }
        return wants
    }

    private func characterOpensHere(context: FieldContext, key: KeyEvent, wants: FieldContext.Parts) -> Bool {
        let notAtStart = context.read.contains(.beforeCaret) && !Composer.opensList(after: characterBeforeCaret(in: context, key: key))
        return (!wants.contains(.beforeCaret) || context.read.contains(.beforeCaret)) && !notAtStart
    }
}
