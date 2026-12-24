import Foundation

public enum TranslateMode {
    public static func tone(app: String?, config _: Config) -> AppTone {
        AppClass(app: app).tone
    }

    public static func target(last: OutputLanguage?, outputs: [OutputLanguage], inputs: [Language] = [],
                              chinese: ChineseCharacters = .simplified) -> OutputLanguage? {
        last.flatMap { last in outputs.first { $0 == last } } ?? first(of: outputs, from: inputs, chinese: chinese) ?? outputs.first
    }

    static func first(of outputs: [OutputLanguage], from inputs: [Language], chinese: ChineseCharacters = .simplified) -> OutputLanguage? {
        outputs.first { output in inputs.contains { !$0.matches(output, chinese: chinese) } }
    }

    public static func short(_ language: OutputLanguage, chinese: ChineseCharacters = .simplified) -> String {
        if language == .chinese, chinese.isTraditional { return "简" }
        if let short = shortNames[language.code] { return short }
        var name = language.name(chinese: true)
        if name.count > 2, name.hasSuffix("语") || name.hasSuffix("文") { name.removeLast() }
        return name
    }

    static let shortNames = ["en": "英", "zh": "中", "zh-Hant": "繁", "zh-Hant-TW": "繁", "zh-Hant-HK": "繁", "ja": "日", "ko": "韩",
                             "fr": "法", "de": "德", "es": "西", "pt": "葡", "it": "意", "ru": "俄", "vi": "越", "th": "泰", "id": "印尼",
                             "ar": "阿", "hi": "印"]

    public static func tag(_ language: OutputLanguage, chinese: ChineseCharacters = .simplified) -> String {
        if language == .chinese, chinese.isTraditional { return "ZH-HANS" }
        return language.isTraditionalChinese ? "ZH-HANT" : language.code.uppercased()
    }

    public struct Session: Equatable, Sendable {
        public var target: OutputLanguage

        public init(target: OutputLanguage) {
            self.target = target
        }
    }

    public struct State: Equatable, Sendable {
        public private(set) var session: Session?
        public private(set) var app: String?
        private var sawApp = false
        private var characters: ChineseCharacters?

        public init() {}

        public var isOn: Bool { session != nil }

        @discardableResult
        public mutating func enter(last: OutputLanguage?, config: Config) -> Session? {
            guard config.hasLanguageToTranslateInto,
                  let target = TranslateMode.target(last: last, outputs: config.outputLanguages, inputs: config.inputLanguages,
                                                    chinese: config.typedChinese)
            else { return nil }
            let session = Session(target: target)
            self.session = session
            characters = config.typedChinese
            return session
        }

        public mutating func leave() { session = nil }

        @discardableResult
        public mutating func retarget(_ target: OutputLanguage) -> Session? {
            guard session != nil else { return nil }
            let session = Session(target: target)
            self.session = session
            return session
        }

        @discardableResult
        public mutating func follow(outputs: [OutputLanguage], inputs: [Language] = [],
                                    chinese: ChineseCharacters = .simplified) -> Bool {
            let before = characters ?? chinese
            characters = chinese
            guard let session else { return false }
            let typedNow = inputs.contains(.chinese) && Language.chinese.matches(session.target, chinese: chinese)
                && !Language.chinese.matches(session.target, chinese: before)
            guard typedNow || !outputs.contains(session.target) else { return false }
            let others = typedNow ? outputs.filter { $0 != session.target } : outputs
            self.session = TranslateMode.first(of: others, from: inputs, chinese: chinese).map(Session.init(target:))
            return true
        }

        public enum Transition: Equatable, Sendable {
            case unchanged
            case entered(Session)
            case left(Session)
        }

        public mutating func activated(app: String?, last: OutputLanguage?, config: Config) -> Transition {
            let same = sawApp && app?.lowercased() == self.app?.lowercased()
            (self.app, sawApp) = (app, true)
            guard !same else { return .unchanged }
            if config.profile(for: app)?.translateAlways == true {
                guard session == nil, let session = enter(last: last, config: config) else { return .unchanged }
                return .entered(session)
            }
            guard let session else { return .unchanged }
            leave()
            return .left(session)
        }

        public mutating func appActivated(_ app: String?, config: Config) -> Transition {
            guard !sawApp || app?.lowercased() != self.app?.lowercased() else { return .unchanged }
            (self.app, sawApp) = (nil, false)
            guard config.profile(for: app)?.translateAlways != true, let session else { return .unchanged }
            leave()
            return .left(session)
        }
    }

    public struct Chip: Equatable, Sendable {
        public var source: Language
        public var target: OutputLanguage
        public var choices: [OutputLanguage]?
        public var chinese: ChineseCharacters

        public init(source: Language, target: OutputLanguage, choices: [OutputLanguage]? = nil,
                    chinese: ChineseCharacters = .simplified) {
            (self.source, self.target, self.choices, self.chinese) = (source, target, choices, chinese)
        }

        public var sourceText: String { TranslateMode.short(OutputLanguage(source, chinese: chinese)) }
        public var targetText: String { TranslateMode.short(target, chinese: chinese) }
        public var text: String { sourceText + " → " + targetText }
        public var sourceTag: String { TranslateMode.tag(OutputLanguage(source, chinese: chinese)) }
        public var targetTag: String { TranslateMode.tag(target, chinese: chinese) }

        public func checks(_ language: OutputLanguage) -> Bool { language == target }

        public func choice(at index: Int) -> OutputLanguage? {
            guard let choices, choices.indices.contains(index) else { return nil }
            return choices[index]
        }
    }

    public struct ShiftHold {
        public static let hintAfter: TimeInterval = 0.5
        public static let toggleAfter: TimeInterval = 1.0
        public static let pointerSlack: CGFloat = 5

        public enum Due: Equatable, Sendable {
            case hint
            case toggle
        }

        let now: () -> TimeInterval
        let pointer: () -> CGPoint
        let stickyKeys: () -> Bool
        public private(set) var pressedAt: TimeInterval?
        private var pressedPointer = CGPoint.zero
        private var shiftDown = false
        private var lastChange: (key: Key, modifiers: Modifiers)?
        private var hinted = false
        private var toggled = false

        public init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                    pointer: @escaping () -> CGPoint = ShiftHold.noPointer, stickyKeys: @escaping () -> Bool = { false }) {
            (self.now, self.pointer, self.stickyKeys) = (now, pointer, stickyKeys)
        }

        @usableFromInline static func noPointer() -> CGPoint { .zero }

        public var held: TimeInterval? { pressedAt.map { max(now() - $0, 0) } }

        public mutating func flagsChanged(keyCode: UInt16, modifiers: KeyModifiers) -> Bool {
            flagsChanged(key: MacKeyCodes.key(keyCode), modifiers: modifiers)
        }

        public mutating func flagsChanged(key: Key, modifiers: Modifiers) -> Bool {
            if let last = lastChange, last.key == key, last.modifiers == modifiers { return false }
            lastChange = (key, modifiers)
            let isShift = key.modifierKind == .shift
            let wasDown = shiftDown
            shiftDown = modifiers.contains(.shift)
            if isShift, shiftDown, !wasDown, modifiers.subtracting([.shift, .capsLock]).subtracting(.sides).isEmpty, !stickyKeys() {
                (pressedAt, pressedPointer, hinted, toggled) = (now(), pointer(), false, false)
                return true
            }
            cancel()
            return false
        }

        public mutating func keyDown() { cancel() }

        public mutating func cancel() { pressedAt = nil }

        public mutating func resync(shiftDown: Bool) {
            cancel()
            self.shiftDown = shiftDown
            lastChange = nil
        }

        public mutating func poll(pointerUsed: Bool = false) -> Due? {
            guard let held else { return nil }
            let at = pointer()
            if pointerUsed || hypot(at.x - pressedPointer.x, at.y - pressedPointer.y) > Self.pointerSlack {
                cancel()
                return nil
            }
            if held + 0.001 >= Self.toggleAfter, !toggled {
                (toggled, hinted) = (true, true)
                return .toggle
            }
            if held + 0.001 >= Self.hintAfter, !hinted {
                hinted = true
                return .hint
            }
            return nil
        }
    }

    public struct Messages: Equatable, Sendable {
        public var translating: String
        public var secureInput: String
        public var failedFormat: String

        public func failed(_ reason: String) -> String {
            let line = reason.split(whereSeparator: \.isNewline).first.map(String.init) ?? reason
            return failedFormat.replacingOccurrences(of: "{reason}", with: line.count > 100 ? String(line.prefix(100)) + "…" : line)
        }

        public static func make(language: String, terms: PlatformTerms = Platform.current.terms) -> Messages {
            let t = InterfaceWords(language: language)
            return Messages(
                translating: t.tr("翻译中…", "Translating…", key: "translateMode.translating"),
                secureInput: t.tr("系统安全输入已开启（密码框或锁屏），没有发给 AI", "secure input is on (a password field or the lock screen), nothing was sent"),
                failedFormat: t.tr("没翻译成：{reason}（\(terms.enter) 重试）", "Not translated: {reason} (\(terms.enter) to retry)"))
        }

        public static let chinese = make(language: "zh-Hans")
        public static let english = make(language: "en")
    }

    static func plan(for input: String, target: OutputLanguage, config: Config) -> WritingPlan {
        WritingPlan(versions: nil, translations: [target], styles: [], input: config.writtenLanguage(of: input))
    }
}

extension Prompt {
    public static let translateModeVersion = 1

    static func translateModeSystem(_ plan: WritingPlan, tone: AppTone) -> String {
        system(plan) + "\n- " + tone.rule
    }

    public static func translateModeRequest(for input: String, target: OutputLanguage, tone: AppTone,
                                            config: Config) -> ConverseRequest {
        let plan = TranslateMode.plan(for: input, target: target, config: config)
        return ConverseRequest(
            system: [.init(translateModeSystem(plan, tone: tone))],
            messages: [.init(role: "user", text: input)],
            inferenceConfig: .init(maxTokens: maxTokens(for: input, lines: plan.lineCount, config: config),
                                   temperature: config.temperature))
    }
}

extension Converter {
    public func translateMode(_ input: String, target: OutputLanguage,
                              app: String? = nil) -> AsyncThrowingStream<ConversionUpdate, Error> {
        taskStream { continuation in
            try await self.runTranslateMode(input, target: target, app: app, continuation: continuation)
        }
    }

    private func runTranslateMode(_ input: String, target: OutputLanguage, app: String?,
                                  continuation: AsyncThrowingStream<ConversionUpdate, Error>.Continuation) async throws {
        let started = ContinuousClock.now
        func elapsed() -> TimeInterval {
            let d = ContinuousClock.now - started
            return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
        }
        let route = try fastSettings(app: app)
        let config = route.config
        let tone = TranslateMode.tone(app: app, config: config)
        let (redaction, sent) = redacting(route) { $0?.hide(input) ?? input }
        let hidden = redaction?.count ?? 0
        let key = "mode|\(route.model)|\(Prompt.translateModeVersion)|\(target.code)|\(tone.rawValue)|\(input)"
        if let hit = cache.withLock({ $0.get(key) }) {
            continuation.yield(ConversionUpdate(result: hit, rawText: "", isFinal: true, elapsed: elapsed(),
                                                firstTokenLatency: nil, fromCache: true, hidden: hidden))
            return
        }
        let request = Prompt.translateModeRequest(for: input, target: target, tone: tone, config: config)
        let stream = self.stream(redaction?.protect(request, sent: sent) ?? request, route)
        let (text, firstToken, stopReason) = try await Self.readStream(stream, since: started)
        try Task.checkCancellation()
        let oneLine = !input.trimmingCharacters(in: .whitespacesAndNewlines).contains(where: \.isNewline)
        let parsed = Self.finalResult(text, stopReason: stopReason, output: nil, translations: [target], ofOneLine: oneLine)
        let final = redaction?.restore(parsed) ?? parsed
        if !final.isEmpty, stopReason != "max_tokens" { cache.withLock { $0.set(key, final) } }
        continuation.yield(ConversionUpdate(result: final, rawText: text, isFinal: true, elapsed: elapsed(),
                                            firstTokenLatency: firstToken, fromCache: false, hidden: hidden))
    }
}
