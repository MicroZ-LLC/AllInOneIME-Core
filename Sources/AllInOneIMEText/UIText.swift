import Foundation

public enum UIText {
    private struct State {
        var choice: String?
        var app: Bundle
        var shipped: [String]
        var language: String
        var chinese: Bool
        var system: String

        mutating func repick() {
            language = picked(choice: choice, shipped: shipped, system: system)
            chinese = InterfaceLanguage.isChinese(language)
        }
    }

    private static let state: Locked<State> = {
        let app = Bundle.main
        let shipped = InterfaceLanguage.shipped(in: app)
        if !InterfaceText.lookupInstalled { InterfaceText.lookup = InterfaceText.bundleLookup(app: app) }
        var initial = State(choice: nil, app: app, shipped: shipped, language: "", chinese: false, system: systemLanguage)
        initial.repick()
        return Locked(initialState: initial)
    }()

    public static var choice: String? {
        get {
            if let scoped = scopedInterface { return scoped.choice }
            return state.withLock { $0.choice }
        }
        set {
            if let scoped = scopedInterface {
                scoped.choice = newValue
                return
            }
            let changed = state.withLock { state -> Bool in
                guard state.choice != newValue else { return false }
                state.choice = newValue
                state.repick()
                return true
            }
            if changed { languageChanged() }
        }
    }

    static func languageChanged() {
        if MainQueue.isCurrent {
            NotificationCenter.default.post(name: .allInOneIMEInterfaceLanguageChanged, object: nil)
        } else {
            DispatchQueue.main.async { NotificationCenter.default.post(name: .allInOneIMEInterfaceLanguageChanged, object: nil) }
        }
    }

    public static var app: Bundle {
        get { state.withLock { $0.app } }
        set {
            state.withLock { state in
                state.app = newValue
                state.shipped = InterfaceLanguage.shipped(in: newValue)
                state.repick()
            }
            InterfaceText.lookup = InterfaceText.bundleLookup(app: newValue)
        }
    }

    public static var shipped: [String] { state.withLock { $0.shipped } }

    public static let systemLanguage = InterfaceLanguage.pick(
        preferred: Locale.preferredLanguages,
        shipped: InterfaceLanguage.shipped(in: .main))

    public static var language: String { scopedLanguage ?? scopedInterface?.language ?? state.withLock { $0.language } }

    public static var chinese: Bool {
        (scopedLanguage ?? scopedInterface?.language).map(InterfaceLanguage.isChinese) ?? state.withLock { $0.chinese }
    }

    @TaskLocal public static var scopedLanguage: String?

    @TaskLocal public static var scopedInterface: ScopedInterface?

    public final class ScopedInterface: Sendable {
        private struct State {
            var choice: String?
            var commandTrigger: String?
            var magicChord: AnyHashable?
            var agentName: String?
            var noteDestinationName: String?
        }

        private let state: Locked<State>

        public init(choice: String?, commandTrigger: String? = nil) {
            state = Locked(initialState: State(choice: choice, commandTrigger: commandTrigger))
        }

        public var choice: String? {
            get { state.withLock { $0.choice } }
            set { state.withLock { $0.choice = newValue } }
        }

        public var commandTrigger: String? {
            get { state.withLock { $0.commandTrigger } }
            set { state.withLock { $0.commandTrigger = newValue } }
        }

        public var magicChord: AnyHashable? {
            get { state.withLock { $0.magicChord } }
            set { state.withLock { $0.magicChord = newValue } }
        }

        public var agentName: String? {
            get { state.withLock { $0.agentName } }
            set { state.withLock { $0.agentName = newValue } }
        }

        public var noteDestinationName: String? {
            get { state.withLock { $0.noteDestinationName } }
            set { state.withLock { $0.noteDestinationName = newValue } }
        }

        var language: String { UIText.language(for: choice) }
    }

    static func language(for choice: String?) -> String {
        state.withLock { picked(choice: choice, shipped: $0.shipped, system: $0.system) }
    }

    public static var words: InterfaceWords { InterfaceWords(language: language) }

    private static func picked(choice: String?, shipped: [String], system: String) -> String {
        InterfaceLanguage.code(forSetting: choice, shipped: shipped) ?? system
    }

    public static func useCatalog(_ tables: [String: [String: String]], preferred: [String]) {
        InterfaceText.lookup = InterfaceText.tableLookup(tables)
        let shipped = InterfaceLanguage.builtIn + InterfaceLanguage.others(tables.keys).sorted()
        let changed = state.withLock { state -> Bool in
            let system = InterfaceLanguage.pick(preferred: preferred, shipped: shipped)
            let before = state.language
            state.shipped = shipped
            state.system = system
            state.repick()
            return state.language != before
        }
        if changed { languageChanged() }
    }

    public static func chineseOnly(_ text: String) -> String { words.chineseOnly(text) }
}

extension Notification.Name {
    public static let allInOneIMEInterfaceLanguageChanged = Notification.Name("AllInOneIMEInterfaceLanguageChanged")
}

enum MainQueue {
    private struct Mark: @unchecked Sendable {
        let key = DispatchSpecificKey<Bool>()
    }

    private static let mark: Mark = {
        let mark = Mark()
        DispatchQueue.main.setSpecific(key: mark.key, value: true)
        return mark
    }()

    static var isCurrent: Bool { Thread.isMainThread || DispatchQueue.getSpecific(key: mark.key) == true }
}

public func tr(_ chinese: UIString, _ english: UIString, key: String? = nil) -> String {
    InterfaceText.text(chinese, english, key: key, language: UIText.language)
}
