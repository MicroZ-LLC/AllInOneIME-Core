import Foundation

extension InputSession {
    var currentField: FieldInfo { keyContext?.field ?? keyField ?? field }

    func prepareKeyField(_ context: FieldContext, keepsText: Bool = true) {
        if let current = context.field, !current.isSameField(as: keyField ?? field) { anotherField(current) }
        let staysHere = (context.field ?? field).textStaysHere
        if staysHere { englishModeWords = EnglishModeWords() }
        if let current = context.field, current != field, current.textStaysHere {
            autocompleteLeft(.unseen)
            suggestionsSecure()
        }
        takePasswordField(context)
        lastTyped.caretOffsetRead.secureOff = !context.secure && !field.secure
        if staysHere || context.secure || field.secure || fieldMayNotBeRead() {
            fieldText = nil
        } else if keepsText, context.read.contains(.text) {
            fieldText = context.text
        }
    }

    private func anotherField(_ current: FieldInfo) {
        keyField = FieldInfo(app: current.app, terminal: current.terminal)
        fieldSession += 1
        (passwordField, fieldText) = (nil, nil)
        if !secureInputActive(), !current.textStaysHere { askPasswordField() }
        if !current.secure { secureNoticeLeft() }
    }

    func secureNoticeLeft() {
        secureNoticeShown = false
        endSecureNotice()
    }

    func endSecureNotice() { _ = endNotice(composer.messages.secureInputPaused) }

    func fieldLeft() {
        fieldSession += 1
        (passwordField, fieldText, keyField) = (nil, nil, nil)
    }

    func fieldRead(_ context: FieldContext, id: Int, focus: Int?) {
        guard focus == nil || focus == fieldSession else { return }
        takePasswordField(context)
        if id <= PinyinOfferField.firstReading { return pinyinOfferFieldRead(context, id: id) }
        if id < 0 { suggestionsFieldRead(context, pause: Int(clamping: id.magnitude)) } else { autocompleteRead(context, id: id) }
    }

    public func nothingLeavesDevice() -> Bool {
        secureInputActive() || passwordField == .yes
    }

    func fieldMayNotBeRead() -> Bool {
        secureInputActive() || !Self.mayBeRead(passwordField, in: currentField)
    }

    func fieldMayBeRead(given context: FieldContext) -> Bool {
        guard !secureInputActive(), !context.secure else { return false }
        let known = passwordField(for: context), current = context.field ?? keyField ?? field
        guard let told = told(by: context) else { return Self.mayBeRead(known, in: current) }
        return Self.mayBeRead(Self.passwordField(told: told, over: known), in: current)
    }

    private static func mayBeRead(_ told: PasswordField?, in current: FieldInfo) -> Bool {
        told == .no || told == .unknown && current.tellsNoField
    }

    func passwordField(for context: FieldContext) -> PasswordField? {
        if let current = context.field, !current.isSameField(as: keyField ?? field) { return nil }
        return passwordField
    }

    public func fieldWants(forModifiers change: ModifierChange, given context: FieldContext) -> FieldContext.Parts {
        guard context.read.contains(.secure), !context.secure, !field.secure, composer.draftCommand == .reply,
            composer.actionKey == .optionTap, !(context.field ?? field).textStaysHere
        else { return [.secure] }
        if fieldMayBeRead(given: context) { return [.secure, .text, .selectedRange] }
        return passwordField(for: context) == nil ? [.secure, .passwordField] : [.secure]
    }

    func fieldMayBeReadOrAsks() -> Bool {
        askPasswordField()
        return !fieldMayNotBeRead()
    }

    func selectionMayBeRead() -> Bool {
        usesSelection(in: app, config: services.loadSettings()) && !fieldTextStaysHere && fieldMayBeReadOrAsks()
    }

    func selectionMayBeReadAfterKey() -> Bool {
        selectionMayBeRead() || usesSelection(in: app, config: services.loadSettings()) && !fieldTextStaysHere && readTellsField
    }

    func selectionFollowsKey() -> Bool {
        guard let context = keyContext, selectionMayBeReadAfterKey() else { return false }
        return context.read.contains(.selection) ? context.selectionFollows : readTellsField && context.selectedRange?.isEmpty == false
    }

    func connectSelectionFacts() {
        composer.selectionFollows = { [weak self] in self?.selectionFollowsKey() ?? false }
        composer.selectionRangeTold = { [weak self] in self.map { $0.selectionRangeToldWithKey() } ?? false }
        composer.selectionNeedsPermission = { [weak self] in self?.selectionNeedsPermission() ?? false }
        composer.selectionToldIsTheFirstCharacter = { [weak self] in self?.keyContext?.selectedRange == 0..<1 }
    }

    private func selectionNeedsPermission() -> Bool {
        !services.frontContextAllowed() && usesSelection(in: app, config: services.loadSettings()) && !fieldTextStaysHere
            && passwordField != .yes && !secureInputActive()
    }

    func selectionRangeToldWithKey() -> Bool? { currentField.terminal ? false : keyContext?.selectedRange.map { !$0.isEmpty } }

    func selectionRangeMayBeRead(given context: FieldContext) -> Bool {
        guard passwordField(for: context) == .unknown, !secureInputActive() else { return false }
        return !services.frontContextAllowed() || readTellsField && currentField.chromiumBrowser
    }

    func usable(_ selected: Composer.Selection?) -> Composer.Selection? {
        guard let selected, !selected.text.isEmpty, selectionMayBeReadAfterKey() else { return nil }
        return selected
    }

    func readFieldText() -> FieldText? {
        guard !fieldTextStaysHere, fieldMayBeReadOrAsks() else { return nil }
        if let context = keyContext, context.read.contains(.text) { return context.text }
        return fieldText
    }

    enum PasswordField: Equatable {
        case yes
        case no
        case unknown
    }

    func fieldIsPrivate(unknown: Bool, untold: Bool = false) -> Bool {
        guard !secureInputActive() else { return true }
        switch passwordField {
        case .yes?: return true
        case .no?: return false
        case .unknown?: return untold
        case nil: return unknown
        }
    }

    func takePasswordField(_ context: FieldContext) {
        guard context.read.contains(.secure), !context.secure else { return }
        if let told = told(by: context) {
            takePasswordField(told)
        } else if context.passwordFieldFollows {
            askPasswordField()
        }
    }

    private func told(by context: FieldContext) -> PasswordField? {
        guard context.read.contains(.secure), !context.secure else { return nil }
        if context.field?.secure == true { return .yes }
        guard !context.passwordFieldFollows, context.read.contains(.passwordField),
            context.field != nil || context.passwordFieldUnknown || !passwordFieldAwaited
        else { return nil }
        return context.passwordFieldUnknown ? .unknown : .no
    }

    private static func passwordField(told: PasswordField, over known: PasswordField?) -> PasswordField? {
        switch (told, known) {
        case (.yes, _), (_, nil), (.no, .unknown?): return told
        default: return known
        }
    }

    func takePasswordField(_ told: PasswordField) {
        let before = passwordField
        passwordField = Self.passwordField(told: told, over: passwordField)
        guard before != .yes, passwordField == .yes else { return }
        withholdLaunches()
        autocompleteLeft(.unseen)
        suggestionsSecure()
        agentResultHide()
        let ahead = composer.aheadGateChanged()
        if !ahead.isEmpty { perform(ahead) } else if composer.oneAt != nil { perform([.showPanel]) }
    }

    public var passwordFieldAwaited: Bool { passwordFieldAsked == fieldSession && passwordField == nil }

    func passwordFieldFocused() {
        (passwordField, keyField) = (nil, nil)
        lastTyped.caretOffsetRead.secureOff = false
        if !secureInputActive(), !field.textStaysHere { askPasswordField() }
        askCaretOffset(atFocus: true)
    }

    func askPasswordField() {
        guard passwordField == nil, passwordFieldAsked != fieldSession, !secureInputActive() else { return }
        passwordFieldAsked = fieldSession
        emit(.readPasswordField(focus: fieldSession))
    }

    func passwordFieldTold(_ told: Bool?, focus: Int) {
        if told == true, focus != fieldSession, waitsForPage { launchesWithheld.insert(focus) }
        defer {
            releaseLaunches(focus)
            frontFieldAnswered(focus: focus)
        }
        guard focus == fieldSession else { return }
        let before = passwordField
        takePasswordField(told.map { $0 ? .yes : .no } ?? .unknown)
        if before == nil, passwordField != .yes, !composesBesidesCodeWord { suggestionsUpdate() }
        autoLanguagePasswordTold()
        perform(composer.aheadGateChanged())
    }
}
