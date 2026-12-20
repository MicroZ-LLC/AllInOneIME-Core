import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum AutoLanguageApps {
    static let chat = "com.example.chat"
    static let messenger = "com.example.messenger"
    static let mail = "com.example.mail"
    static let terminal = "com.example.terminal"
    static let weChat = "com.tencent.xinWeChat"
}

enum AutoLanguageMessages {
    static let chinese = "明天上午十点开会\n好的，我准备一下材料\n记得带上周的报告"
    static let english = "Can we move the review to Friday?\nSure, Friday works for me\nGreat, I'll update the invite"
}

final class AutoLanguageRig {
    final class World: @unchecked Sendable {
        var config: Config
        var secureInput = false
        var now: TimeInterval = 100
        init(_ config: Config) { self.config = config }
    }

    let world: World
    private let services: SessionServices
    private var current: FakeHost?

    static let salt = Data(repeating: 0x5A, count: 32)

    var learned: LearnedStore { services.learned }

    init(start: Language, languages: [Language] = [.chinese, .english], englishWords: [String]? = nil,
         salt: Data? = AutoLanguageRig.salt, learned: LearnedStore? = nil) {
        var config = Config.default
        config.uiLanguage = "en"
        config.inputLanguages = languages
        config.defaultInput = start
        let world = World(config)
        self.world = world
        var services = SessionServices(loadSettings: { world.config })
        services.secureInputActive = { world.secureInput }
        services.pointerUsedWithin = { _ in false }
        services.uptime = { world.now }
        let dictionary = englishWords.map { EnglishDictionary($0) }
        services.englishDictionary = { dictionary }
        services.weekStats = WeekStats(salt: salt)
        if salt == nil { services.weekStats.countsApps = false }
        if let learned { services.learned = learned }
        self.services = services
    }

    @discardableResult
    func field(app: String = AutoLanguageApps.chat, terminal: Bool = false, passwordField: Bool? = false,
               engine: FakeEngine = FakeEngine()) -> FakeHost {
        current?.send(.blur)
        var services = services
        services.levelOne = { .engine(engine) }
        let host = FakeHost(services: services)
        host.app = app
        host.terminal = terminal
        host.appTypesKeys = true
        host.passwordField = passwordField ?? false
        host.cannotTellPasswordField = passwordField == nil
        host.focus()
        let asked = host.outputs.compactMap { if case let .readPasswordField(focus) = $0 { focus } else { nil } }
        if let focus = asked.last { host.send(.passwordField(passwordField, focus: focus)) }
        current = host
        return host
    }

    @discardableResult
    func answer(_ field: FakeHost, title: String?, name: String? = nil, before: String? = "", messages: String? = nil,
                specific: Bool = false, toolbar: Bool = false) -> Bool {
        guard let asked = field.conversationReads.last else { return false }
        let parts = asked.parts
        let read = ConversationRead(title: parts.contains(.title) ? title : nil, name: parts.contains(.title) ? name : nil,
                                    before: parts.contains(.text) ? before : nil,
                                    messages: parts.contains(.messages) ? messages : nil,
                                    titleIsSpecific: specific, inToolbar: toolbar)
        field.send(.conversation(read, focus: asked.focus))
        return true
    }

    func shiftTap(_ field: FakeHost) {
        field.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: world.now))
        world.now += 0.1
        field.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: world.now))
        world.now += 0.5
    }

    @discardableResult
    func after(_ field: FakeHost, click: Bool = false, key: KeyEvent? = nil) -> Int {
        if click { field.send(.pointerDown) }
        if let key { field.press(key) }
        passTime(field)
        return field.conversationReads.count
    }

    func passTime(_ field: FakeHost) {
        world.now += (field.timers.compactMap { field.timerDelays[$0] }.max() ?? 0) + 0.1
        field.fireTimers()
    }
}
