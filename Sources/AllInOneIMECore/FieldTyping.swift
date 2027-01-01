import Foundation

package final class FieldTyping {
    package struct Place {
        var app: String?
        var learns: Bool
        var spaces: Bool
        var learned: LearnedStore
        var config: () -> Config

        package init(app: String?, field: FieldInfo?, program: String, learned: LearnedStore, config: @escaping () -> Config) {
            let open = field.map { !$0.secure && !$0.terminal } ?? false
            (self.app, self.learned, self.config) = (app, learned, config)
            learns = field?.secure != true
            spaces = open && !CodeEditors.contains(program) && !CodeEditors.contains(app)
        }
    }

    package struct Told {
        package var notice: String?
        package var words: [String] = []
    }

    static let hintDelay: TimeInterval = InputSession.switchHintDelay

    private unowned let composer: Composer
    private let now: () -> TimeInterval
    private var place: Place?
    private var start = StartingCorrection()
    private var hintToken = 0
    private var hintFrom: Input?
    private var text = CaretText()
    private var mixed = MixedSpacingTracker()
    private var before: String?
    private var words = EnglishModeWords()
    private var english = false
    private var learns = true

    package init(composer: Composer, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        (self.composer, self.now) = (composer, now)
    }

    package func focused(_ place: Place?, learns: Bool = true) {
        (self.place, self.learns) = (place, learns)
        let corrects = learns && place.map { $0.learns && $0.app?.isEmpty == false } ?? false
        start = StartingCorrection(started: corrects ? composer.input : nil)
        hintToken += 1
        hintFrom = nil
        (text, mixed, words, before) = (CaretText(), MixedSpacingTracker(), EnglishModeWords(), nil)
        follow()
    }

    package func left() -> [String] { words.leftField() }

    package func beforeKey(_ key: KeyEvent, before read: String?, caret: Int?, selects: Bool) -> String? {
        let told = learnedStart(typing: key)
        english = engine != nil && !composer.isComposing && composer.inputLanguage == .english && !composer.coding
        guard !composer.isComposing else { return told }
        if selects { forget() }
        text.wordEnded()
        let readable = read.map { !$0.isEmpty || caret == 0 } ?? false
        let follows = readable && text.saw(text: read, caret: caret)
        if !follows {
            if !readable { text.lost() }
            mixed.moved()
            startWords(after: readable ? read : nil)
        }
        before = readable ? read : nil
        follow()
        return told
    }

    package func afterKey(_ key: KeyEvent, handled: Bool, inserted: String) -> Told {
        var told = Told()
        told.words =
            handled
            ? words.inputMethodTook(inserting: inserted.isEmpty ? nil : inserted, at: now(), pointerUsedSince: { _ in false })
            : words.typed(key, english: english, at: now(), pointerUsedSince: { _ in false })
        told.notice = inserted.isEmpty ? followSpacing("") : put(inserted)
        if inserted.isEmpty, !handled, key.printableText == nil { moved(by: key) }
        follow()
        return told
    }

    package func picked(_ inserted: String) -> Told {
        let stood = words.inputMethodTook(inserting: inserted, at: now(), pointerUsedSince: { _ in false })
        defer { follow() }
        return Told(notice: put(inserted), words: stood)
    }

    package func ourInsertCame() {
        forget()
        text.ourInsertCame()
        startWords(after: nil)
        follow()
    }

    package func switched(from old: Input) -> (words: [String], hintAfter: (token: Int, seconds: TimeInterval)?) {
        guard composer.input != old else { return ([], nil) }
        let stood = old == .language(.english) ? words.leftEnglish(at: now(), pointerUsedSince: { _ in false }) : []
        let firstInField = start.started != nil && start.switchedTo == nil
        if firstInField { start.started = old }
        if start.started != nil { start.switchedTo = composer.input }
        hintToken += 1
        (hintFrom, start.hinted) = (nil, false)
        guard firstInField, composer.translateMode == nil, let place, let app = place.app, startsByItself(in: old, place),
            place.learned.mayHintSwitch(in: app)
        else { return (stood, nil) }
        hintFrom = old
        return (stood, (hintToken, Self.hintDelay))
    }

    package func hintDue(_ token: Int, key: SwitchKey) -> String? {
        guard token == hintToken, let from = hintFrom else { return nil }
        hintFrom = nil
        guard start.switchedTo == composer.input, !composer.isComposing, let place, let app = place.app,
            place.learned.takeSwitchHint(in: app)
        else { return nil }
        start.hinted = true
        return SwitchHintMessages(language: composer.messages.language)
            .notNeeded(switchedTo: name(composer.input, place), startsIn: name(from, place), key: key)
    }

    private var engine: EnglishWordsEngine? { composer.primaryEngine as? EnglishWordsEngine }

    private func learnedStart(typing key: KeyEvent) -> String? {
        guard start.started != nil, key.printableText != nil || key.isDeadKey else { return nil }
        let typed = start
        start = StartingCorrection()
        guard let place, let app = place.app, let input = typed.switchedTo, input == composer.input, input != typed.started,
            place.learned.corrected(app, to: input), !typed.hinted
        else { return nil }
        return LearnedMessages(language: composer.messages.language).startsIn(SettingsSchema.appName(app), name(input, place))
    }

    private func name(_ input: Input, _ place: Place) -> String {
        let config = place.config()
        return SessionText.inputName(
            input, language: composer.messages.language, coding: config.codingLanguage.map { CodingLanguagePack.title(of: $0) },
            chinese: config.typedChinese)
    }

    private func startsByItself(in input: Input, _ place: Place) -> Bool {
        let config = place.config(), languages = composer.inputLanguages, code = composer.hasCode
        let learned = place.learned.startingInput(in: place.app)
        return config.startingInput(in: place.app, among: languages, code: code, learned: learned) == input
            && config.startingInput(in: nil, among: languages, code: code) != input
    }

    private func startWords(after text: String?) {
        words = EnglishModeWords()
        if let text, text.last?.isWhitespace != false { return }
        _ = words.inputMethodTook(inserting: "-", at: now(), pointerUsedSince: { _ in false })
    }

    private func put(_ inserted: String) -> String? {
        let notice = followSpacing(inserted)
        text.put(inserted)
        before = (before ?? "") + inserted
        return notice
    }

    private func moved(by key: KeyEvent) {
        if key.key == .backspace, key.modifiers.isDisjoint(with: [.command, .option, .control]) {
            mixed.backspace()
            text.deletedBack()
            before = before.map { String($0.dropLast()) }
            return
        }
        mixed.moved()
        text.lost()
        before = nil
        if key.key == .enter || key.key == .keypadEnter { text.lineStarted() }
    }

    private func forget() {
        _ = engine?.mixed.takeCommit()
        mixed.moved()
        text.lost()
        before = nil
    }

    private func follow() {
        guard let engine else { return }
        engine.mixed.wants = { [weak self] in self?.wantsSpace($0) ?? false }
        if !composer.draft.isEmpty || composer.isLevelTwo {
            engine.englishBefore = false
            engine.spaceBefore = !composer.isInsideWord && AutoLanguage.spaceBefore(after: composer.textBeforeTyping)
        }
        guard !composer.isComposing else { return }
        engine.englishBefore = AutoLanguage.endsInEnglishWord(before)
        engine.spaceBefore = AutoLanguage.spaceBefore(after: before)
    }

    private var spacesHere: Bool {
        place?.spaces == true && !composer.coding && composer.input == .language(.chinese) && composer.pinyinScheme.isPinyin
    }

    private func wantsSpace(_ picked: String) -> Bool {
        guard spacesHere, place?.learned.spacesMixedText == true, !mixed.refusedHere else { return false }
        guard !composer.draft.isEmpty || composer.isLevelTwo else {
            guard let before = text.before else { return false }
            return MixedSpacing.isEdge(before: before, afterEnglishPick: mixed.afterEnglishPick, picked: picked)
        }
        let before = composer.textBeforeTyping
        let afterEnglishPick = engine?.mixed.lastPick.map { MixedSpacing.isEnglishCandidate($0) && before?.hasSuffix($0) == true }
        return MixedSpacing.isEdge(before: before, afterEnglishPick: afterEnglishPick ?? false, picked: picked)
    }

    private func followSpacing(_ inserted: String) -> String? {
        let commit = engine?.mixed.takeCommit()
        guard spacesHere, let place else {
            mixed.moved()
            return nil
        }
        let before = text.before
        let seen = mixed.put(inserted, picked: commit?.picked ?? false, spaceAdded: commit?.spaced ?? false, before: before)
        guard learns, before != nil, let seen, let change = place.learned.mixedSpacing(seen) else { return nil }
        return MixedSpacingMessages(language: composer.messages.language).told(change)
    }
}
