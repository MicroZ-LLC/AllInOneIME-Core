import Foundation

struct SwitchHint {
    var token = 0
    var fieldSession = 0
    var startsIn: Input?
    var shown: String?
}

struct SwitchHintMessages {
    let words: InterfaceWords

    init(language: String) { words = InterfaceWords(language: language) }

    func notNeeded(switchedTo input: String, startsIn start: String, key: SwitchKey) -> String {
        switch key {
        case .shift:
            words.tr(
                "已切到\(input)。这个 App 会自动用\(start)，不用先按 Shift。",
                "Switched to \(input). This app starts in \(start) by itself, no need to press Shift first.")
        case .capsLock:
            words.tr(
                "已切到\(input)。这个 App 会自动用\(start)，不用先按大写锁定键。",
                "Switched to \(input). This app starts in \(start) by itself, no need to press Caps Lock first.")
        }
    }
}

extension InputSession {
    static let switchHintDelay: TimeInterval = 0.5
    static let switchHintLasts: TimeInterval = 3.8

    func followSwitchForHint(from before: Input, firstInField: Bool) {
        switchHint.token += 1
        (switchHint.startsIn, switchHint.shown) = (nil, nil)
        startingCorrection.hinted = false
        guard firstInField, composer.translateMode == nil, let app = field.app, appStartsByItself(in: before),
            services.learned.mayHintSwitch(in: app)
        else { return }
        (switchHint.startsIn, switchHint.fieldSession) = (before, fieldSession)
        emit(.startTimer(.switchHint(switchHint.token), after: Self.switchHintDelay))
    }

    func switchHintDue(_ token: Int) {
        guard token == switchHint.token, let start = switchHint.startsIn else { return }
        switchHint.startsIn = nil
        guard switchHint.fieldSession == fieldSession, startingCorrection.switchedTo == composer.input, let app = field.app,
            !nothingLeavesDevice(), !composer.isComposing, shownPanel() == nil,
            services.learned.takeSwitchHint(in: app)
        else { return }
        let settings = services.loadSettings()
        let coding = settings.codingLanguage.map { CodingLanguagePack.title(of: $0) }
        func name(_ input: Input) -> String {
            SessionText.inputName(input, language: UIText.language, coding: coding, chinese: settings.typedChinese)
        }
        let text = SwitchHintMessages(language: UIText.language)
            .notNeeded(switchedTo: name(composer.input), startsIn: name(start), key: settings.switchKey)
        log.notice("a switch away from the input the app starts in by itself: told")
        say(text, lasting: max(Self.switchHintLasts, SessionText.noticeDuration(text, long: false)))
        switchHint.shown = text
        startingCorrection.hinted = true
    }

    func endSwitchHint() {
        guard let shown = switchHint.shown else { return }
        switchHint.shown = nil
        _ = endNotice(shown)
    }

    private func appStartsByItself(in input: Input) -> Bool {
        let settings = services.loadSettings(), languages = composer.inputLanguages, code = composer.hasCode
        let learned = services.learned.startingInput(in: field.app)
        return settings.startingInput(in: field.app, among: languages, code: code, learned: learned) == input
            && settings.startingInput(in: nil, among: languages, code: code) != input
    }
}
