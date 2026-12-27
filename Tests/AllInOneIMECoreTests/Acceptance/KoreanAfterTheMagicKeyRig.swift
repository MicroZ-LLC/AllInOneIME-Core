import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class KoreanAfterTheMagicKeyRig {
    static let backspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
    static let commandSpace = KeyShortcut(keyCode: VirtualKey.space, modifiers: .command, name: "⌘Space")
    static let answer = "```drafts\nlabel: Natural\n첫 번째 글입니다.\n---\nlabel: Formal\n두 번째 글입니다.\n```"
    static let shout = CustomCommand(name: "shout", type: .run, summary: "Upper case", argv: ["/usr/bin/tr", "a-z", "A-Z"])

    let host: FakeHost
    let model = StubAppleModel(answer: [KoreanAfterTheMagicKeyRig.answer])
    let programs = Locked<[String]>(initialState: [])
    private var time: TimeInterval = 100

    init(_ inputs: [Language] = [.korean, .english], typing input: Language = .korean, selected: String? = nil, chord: Bool = false) {
        let config = Self.config(inputs, typing: input, chord: chord), engine = FakeEngine(), programs = programs
        engine.dictionary["nichifanlema"] = ["你吃饭了吗"]
        let converter = Converter(loadConfig: { config }, loadJargon: { _ in [] }, appleModel: model)
        var services = SessionServices(converter: converter, loadSettings: { config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.usableLanguages = { $0 }
        services.hangulTables = { PackData.hangul }
        services.hindiTables = { PackData.hindi }
        services.runProgram = { _, text in
            programs.withLock { $0.append(text) }
            return AsyncThrowingStream { $0.finish() }
        }
        host = FakeHost(services: services)
        host.appTypesKeys = true
        if let selected {
            host.document = selected
            host.selection = 0..<(selected as NSString).length
        }
        host.focus()
    }

    private static func config(_ inputs: [Language], typing input: Language, chord: Bool) -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder(inputs)
        config.setOrder([OutputLanguage.english, OutputLanguage("ko")])
        config.defaultInput = input
        config.magicChord = chord ? commandSpace : nil
        config.provider = .apple
        config.claudeInBackground = false
        config.rememberQuestions = false
        config.customCommands = [shout]
        return config
    }

    var composer: Composer { host.composer }
    var line: String { composer.refineLine ?? "" }
    var rows: [String] { composer.oneAtRows.map(\.id) }

    static func key(_ character: Character) -> KeyEvent {
        guard character.isUppercase else { return SuggestionKeys.key(character) }
        let lower = Character(character.lowercased())
        return KeyEvent(keyCode: SuggestionKeys.key(lower).keyCode, characters: String(character), charactersIgnoringModifiers: String(lower),
                        modifiers: .shift)
    }

    func type(_ text: String) {
        for character in text { host.press(character == "@" ? FakeHost.at : Self.key(character)) }
    }

    func tapShift() {
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: time))
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: time + 0.1))
        time += 1
    }

    func returnSends(_ count: Int = 1) -> String? {
        host.press(FakeHost.enter)
        guard composer.isLevelTwo else { return nil }
        host.settle { model.requests.count >= count }
        return model.requests.count == count ? model.requests.last?.prompt : nil
    }

    func answered(_ typed: String) throws {
        type(typed)
        try #require(returnSends() != nil, "the premise: \(typed) asks the AI; the draft is \(composer.draft)")
        try #require(host.settle { composer.canRefine }, "the premise: the answer is in")
    }
}
