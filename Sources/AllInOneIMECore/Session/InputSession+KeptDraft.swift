import Foundation

extension InputSession {
    public enum Leaving: Sendable { case keepsDraft, putsLettersIn, dropsDraft }

    struct KeptDraft {
        var field: FieldInfo
        var since: TimeInterval
        var held = false
    }

    public static let keptDraftLife: TimeInterval = 600

    public var keepsDraft: Bool { keptDraft != nil }

    public func holdKeptDraft() {
        keptDraft?.held = true
    }

    public func releaseKeptDraft() -> [SessionOutput] {
        collect {
            keptDraft?.held = false
            showKeptDraft()
        }
    }

    public func dropsKeptDraft() -> [SessionOutput] { collect { dropKeptDraft() } }

    func selectionReadEnds(before event: KeyEvent, _ context: FieldContext) -> [Composer.Effect] {
        if context.read.contains(.selectedRange) { composer.rangeToldAgain(context.selectedRange) }
        var ahead = deadKeys
        return composer.settleSelectionRead(before: ahead.compose(event, in: services.keyTranslator()))
    }

    func blurred() {
        endSecureNotice()
        composer.dropAheadPending()
        autocompleteLeft(.ignored)
        caretPanelsHide()
        suggestionsLeft()
        if keptDraft == nil { perform(composer.leftWhileListening(.focusLost)) }
        if keptDraft == nil {
            composer.leaveSelectionUnread()
            if composer.dropsCommandDraft || composer.oneAt != nil { composer.typePendingAccent() }
            if onLeaving == .keepsDraft, composer.waitsForField {
                composer.modifierChangesMissed()
                keptDraft = KeptDraft(field: field, since: services.uptime())
                emit(.panel(nil))
            } else {
                perform(onLeaving == .putsLettersIn ? composer.leaveFieldThatKeepsNothing() : composer.leaveField())
            }
        }
        fieldSession += 1
        fieldText = nil
    }

    func closedKeptDraftAndAutocomplete() {
        dropKeptDraft()
        autocompleteLeft(.unseen)
    }

    func dropKeptDraft(unlessIn field: FieldInfo? = nil) {
        guard let kept = keptDraft, kept.field != field else { return }
        keptDraft = nil
        perform(composer.appTookMarkedText())
    }

    func keptDraftTypedIn(_ context: FieldContext) {
        if context.secure { services.keptResults.clear() }
        guard let kept = keptDraft else { return }
        if kept.held || keptDraftMustGo(context) { dropKeptDraft() } else { showKeptDraft() }
    }

    func keptDraftBeforeModifiers(_ change: ModifierChange, _ context: FieldContext) {
        if context.secure { services.keptResults.clear() }
        guard let kept = keptDraft else { return }
        if keptDraftMustGo(context) { return dropKeptDraft() }
        guard kept.held else { return showKeptDraft() }
        if !releasesIdly(change) { dropKeptDraft() }
    }

    private func keptDraftMustGo(_ context: FieldContext) -> Bool {
        context.secure || context.field?.secure == true || nothingLeavesDevice()
            || context.read.contains(.passwordField) && context.passwordFieldUnknown && !context.passwordFieldFollows
    }

    private func releasesIdly(_ change: ModifierChange) -> Bool {
        guard case let .modifier(kind, _) = change.key, !change.modifiers.contains(Modifiers.kind(kind)) else { return false }
        return kind != .shift && kind != composer.modifierRoles.actionTap
    }

    func focusing(_ info: FieldInfo, _ focus: () -> Void) {
        dropKeptDraft(unlessIn: info)
        if info.secure || services.secureInputActive() { dropKeptDraft() }
        agentResultHide()
        focus()
        if !info.secure { secureNoticeLeft() }
        autoLanguageFocused()
        showKeptDraft()
    }

    func showKeptDraft() {
        guard let kept = keptDraft, !kept.held else { return }
        if nothingLeavesDevice() || services.uptime() - kept.since > Self.keptDraftLife { return dropKeptDraft() }
        keptDraft = nil
        guard composer.isComposing else { return }
        showPanel()
    }
}
