import Foundation

struct StartingCorrection {
    var started: Input?
    var switchedTo: Input?
    var hinted = false
}

struct LearnedMessages {
    let words: InterfaceWords

    init(language: String) { words = InterfaceWords(language: language) }

    func startsIn(_ app: String, _ input: String) -> String {
        words.tr("\(app) 以后用\(input)开始", "\(app) starts in \(input) from now on")
    }
}

extension InputSession {
    func learningFocused() {
        let learns = field.app?.isEmpty == false && !field.keepsNothing && !secureInputActive()
        startingCorrection = StartingCorrection(started: learns ? appliedDefaultInput ?? composer.input : nil)
    }

    func learningApplied() {
        guard startingCorrection.started != nil, startingCorrection.switchedTo == nil else { return }
        startingCorrection.started = appliedDefaultInput ?? composer.input
    }

    func learningSwitched(from before: Input) {
        autoLanguageSwitched(from: before)
        guard composer.input != before else { return }
        let firstInField = startingCorrection.started == before && startingCorrection.switchedTo == nil
        if startingCorrection.started != nil { startingCorrection.switchedTo = composer.input }
        followSwitchForHint(from: before, firstInField: firstInField)
    }

    func sayLearned(_ text: String) {
        say(text, long: true)
        switchHint.shown = text
    }

    func learningTyped(_ key: KeyEvent) -> String? {
        guard let started = startingCorrection.started, key.printableText != nil || key.isDeadKey else { return nil }
        let (switched, hinted) = (startingCorrection.switchedTo, startingCorrection.hinted)
        startingCorrection = StartingCorrection()
        guard let app = field.app, let input = switched, input == composer.input, input != started else { return nil }
        guard services.learned.corrected(app, to: input) else { return nil }
        appliedDefaultInput = input
        log.notice("an app learned its starting input (\(input == .code ? "Code" : "a language"))")
        guard !hinted else { return nil }
        let settings = services.loadSettings()
        let coding = settings.codingLanguage.map { CodingLanguagePack.title(of: $0) }
        let name = SessionText.inputName(input, language: UIText.language, coding: coding, chinese: settings.typedChinese)
        return LearnedMessages(language: UIText.language).startsIn(services.appName(app) ?? SettingsSchema.appName(app), name)
    }
}
