import Foundation

public struct IssueReport: Equatable, Sendable {
    public static let newIssueAddress = "https://github.com/MicroZ-LLC/AllInOneIME/issues/new"
    public static let maxURLLength = 6000
    public static let maxTitleLength = 200

    private static let whatHappened = "<!-- What did you type or do, and what went wrong? A screenshot helps. -->"
    private static let howToSeeItAgain = "<!-- What to do to see it again. -->"
    private static let whatWasExpected = "<!-- What should have happened instead? -->"
    static let placeholders = [whatHappened, howToSeeItAgain, whatWasExpected]

    public struct Diagnostics: Equatable, Sendable {
        public var appVersion: String
        public var macOS: String
        public var architecture: String
        public var interfaceLanguage: String
        public var inputLanguages: [String]
        public var languagePacks: [String]
        public var provider: String
        public var model: String?
        public var actionKey: String
        public var customCommands: Int
        public var plugins: Int
        public var extensions: Int
        public var appProfiles = 0
        public var redaction: Bool
        public var inputScheme: String?

        public init(
            appVersion: String, macOS: String, architecture: String, interfaceLanguage: String,
            inputLanguages: [String], languagePacks: [String], provider: String, model: String?, actionKey: String,
            customCommands: Int, plugins: Int, extensions: Int, redaction: Bool = false
        ) {
            self.appVersion = appVersion
            self.macOS = macOS
            self.architecture = architecture
            self.interfaceLanguage = interfaceLanguage
            self.inputLanguages = inputLanguages
            self.languagePacks = languagePacks
            self.provider = provider
            self.model = model
            self.actionKey = actionKey
            self.customCommands = customCommands
            self.plugins = plugins
            self.extensions = extensions
            self.redaction = redaction
        }

        public init(
            config: Config, appVersion: String = AppVersion.string, macOS: String, architecture: String,
            interfaceLanguage: String, languagePacks: [String], plugins: Int, extensions: Int
        ) {
            let actionKey: String
            switch config.actionKey {
            case let .shortcut(key): actionKey = key.name.count <= 16 ? key.name : "shortcut"
            default: actionKey = config.actionKey.rawName ?? "-"
            }
            self.init(
                appVersion: appVersion, macOS: macOS, architecture: architecture, interfaceLanguage: interfaceLanguage,
                inputLanguages: config.inputLanguages.map(\.rawValue), languagePacks: languagePacks,
                provider: config.provider.rawValue,
                model: config.provider == .hosted || config.provider == .apple
                    ? nil : config.settings(for: config.provider).model.map { IssueReport.publicModel($0) ?? "custom" },
                actionKey: actionKey, customCommands: config.customCommands.count, plugins: plugins, extensions: extensions,
                redaction: config.redaction.enabled)
            appProfiles = config.appProfiles.values.filter { !$0.isEmpty }.count
            inputScheme = Self.inputScheme(config)
        }

        public static func inputScheme(_ config: Config) -> String {
            let scheme = config.typedPinyin
            let name: String
            switch scheme {
            case .full: name = "pinyin"
            case .zhuyin: name = "zhuyin"
            case .wubi: name = "wubi 86"
            case .quick: name = "quick (sucheng)"
            default: name = "shuangpin (\(scheme.shuangpinName(in: "en")))"
            }
            let characters: String
            switch config.typedChinese {
            case .simplified: characters = "simplified"
            case .taiwan: characters = "traditional (Taiwan)"
            case .hongkong: characters = "traditional (Hong Kong)"
            }
            return name + ", " + characters + (config.typedShapeCode.map { ", shape codes \($0.rawValue)" } ?? "")
        }
    }

    public var title: String
    public var diagnostics: Diagnostics
    public var sentence: String
    public var written: String?
    public var facts: [String] = []
    public var trace: [String] = []

    public init(title: String, diagnostics: Diagnostics) {
        self.init(title: title, sentence: title, diagnostics: diagnostics)
    }

    public init(
        title: String, sentence: String, diagnostics: Diagnostics, written: String? = nil, facts: [String] = [],
        trace: [String] = []
    ) {
        self.title = Self.oneLine(title)
        self.sentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        self.diagnostics = diagnostics
        self.written = written
        self.facts = facts
        self.trace = trace
    }

    public func filledIn(_ t: InterfaceWords) -> [String] {
        let traced =
            trace.isEmpty ? [] : [t.tr("事件记录：\(trace.count) 条（只有种类，没有文字）", "Event trace: \(trace.count) lines (kinds only, no text)")]
        return lines + facts + traced
    }

    public var lines: [String] {
        let d = diagnostics
        var lines: [String] = [
            "AllInOneIME: \(d.appVersion)",
            "\(Platform.current.terms.systemName): \(d.macOS) (\(d.architecture))",
            "Interface language: \(d.interfaceLanguage)",
            "Input languages: " + (d.inputLanguages.isEmpty ? "-" : d.inputLanguages.joined(separator: ", ")),
            "Language packs: " + (d.languagePacks.isEmpty ? "none" : d.languagePacks.joined(separator: ", ")),
        ]
        if let scheme = d.inputScheme { lines.append("Input scheme: " + scheme) }
        lines += [
            "AI provider: \(d.provider)" + (d.model.map { " (\($0))" } ?? ""),
            "Hide sensitive info: " + (d.redaction ? "on" : "off"),
            "Action key: \(d.actionKey)",
            "Custom commands: \(d.customCommands), plugins: \(d.plugins), extensions: \(d.extensions)",
        ]
        return d.appProfiles > 0 ? lines + ["Apps with their own settings: \(d.appProfiles)"] : lines
    }

    public func body(lines: [String]) -> String {
        body(Cut(trace: trace, lines: lines, written: written ?? sentence, words: sentence))
    }

    struct Cut {
        var trace: [String]
        var traceCut = false
        var lines: [String]
        var linesCut = false
        var written: String
        var writtenCut = false
        var words: String
    }

    func body(_ cut: Cut) -> String {
        let trace = (cut.traceCut ? ["…"] : []) + cut.trace
        let text = cut.written + (cut.writtenCut ? "…" : "")
        var sections: [String]
        if written == nil {
            sections = [
                "### What happened\n\n" + (text.isEmpty ? Self.whatHappened : text),
                "### Steps to reproduce\n\n"
                    + (trace.isEmpty
                        ? Self.howToSeeItAgain
                        : trace.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")),
                "### What you expected\n\n" + Self.whatWasExpected,
            ]
        } else {
            sections = [text]
            if !cut.words.isEmpty, !IssueDraft.isEnglish(sentence) {
                sections.append(
                    "### Reporter's words\n\n"
                        + cut.words.split(separator: "\n", omittingEmptySubsequences: false)
                        .map { "> " + $0 }.joined(separator: "\n") + (cut.words.count < sentence.count ? "…" : ""))
            }
        }
        var diagnostics = (cut.lines + (cut.linesCut ? ["…"] : [])).map { "- " + $0 }
        if written != nil, !trace.isEmpty {
            diagnostics.append("- Event trace (oldest first, seconds before the report):")
            diagnostics += trace.map { "  - " + $0 }
        }
        sections.append(
            """
            ### Diagnostics

            <!-- Added by AllInOneIME: no other text you typed, no paths, keys or names of your commands. -->
            \(diagnostics.joined(separator: "\n"))
            """)
        return sections.joined(separator: "\n\n")
    }

    public var url: URL {
        var cut = Cut(trace: trace, lines: lines + facts, written: written ?? sentence, words: sentence), title = self.title
        func address() -> String {
            Self.newIssueAddress + "?title=" + LinkTemplate.encode(title) + "&body=" + LinkTemplate.encode(body(cut))
        }
        var made = address()
        while made.count > Self.maxURLLength, !cut.trace.isEmpty {
            cut.trace.removeFirst(max(1, cut.trace.count / 8))
            cut.traceCut = true
            made = address()
        }
        while made.count > Self.maxURLLength, !cut.lines.isEmpty {
            cut.lines.removeLast()
            cut.linesCut = true
            made = address()
        }
        while made.count > Self.maxURLLength, written != nil, !cut.words.isEmpty {
            cut.words = String(cut.words.dropLast(max(1, cut.words.count / 8)))
            made = address()
        }
        while made.count > Self.maxURLLength, !cut.written.isEmpty {
            cut.written = String(cut.written.dropLast(max(1, cut.written.count / 8)))
            cut.writtenCut = true
            made = address()
        }
        while made.count > Self.maxURLLength, !title.isEmpty {
            title = String(title.dropLast(max(1, title.count / 4)))
            made = address()
        }
        guard let address = URL(string: made) else { preconditionFailure("A percent-encoded address is always a valid URL") }
        return address
    }

    static func oneLine(_ text: String) -> String {
        let scalars = text.unicodeScalars.compactMap { scalar -> Unicode.Scalar? in
            if CharacterSet.newlines.contains(scalar) || scalar == "\t" { return " " }
            return scalar.properties.generalCategory == .control || scalar.properties.generalCategory == .format ? nil : scalar
        }
        let line = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
        return String(line.prefix(maxTitleLength))
    }

    public static func publicModel(_ value: String) -> String? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 80, value.allSatisfy({ $0.isASCII }) else { return nil }
        var rest = Substring(value.lowercased())
        if let colon = rest.firstIndex(of: ":") {
            let tag = String(rest[rest.index(after: colon)...])
            guard tag == "latest" || tag == "free" || tag.allSatisfy(\.isNumber) && !tag.isEmpty || isSize(tag) else { return nil }
            rest = rest[..<colon]
        }
        if let slash = rest.firstIndex(of: "/") {
            guard knownVendors.contains(String(rest[..<slash])) else { return nil }
            rest = rest[rest.index(after: slash)...]
        } else {
            let parts = rest.split(separator: ".", maxSplits: 2, omittingEmptySubsequences: false)
            if parts.count == 3, bedrockRegions.contains(String(parts[0])), knownVendors.contains(String(parts[1])) {
                rest = parts[2]
            } else if parts.count >= 2, knownVendors.contains(String(parts[0])) {
                rest = rest[rest.index(rest.startIndex, offsetBy: parts[0].count + 1)...]
            }
        }
        let tokens = rest.split(separator: "-", omittingEmptySubsequences: false).flatMap {
            $0.split(separator: "_", omittingEmptySubsequences: false)
        }
        guard let first = tokens.first, !tokens.contains(where: \.isEmpty),
            let family = knownFamilies.filter({ first.hasPrefix($0) }).max(by: { $0.count < $1.count })
        else { return nil }
        let version = first.dropFirst(family.count)
        guard version.isEmpty || isVersion(String(version)) else { return nil }
        guard
            tokens.dropFirst().allSatisfy({
                isVersion(String($0)) || $0.count == 1 && $0.first!.isLetter || modelWords.contains(String($0))
            })
        else { return nil }
        return value
    }

    static func isVersion(_ token: String) -> Bool {
        token.range(of: #"^[a-z]?[0-9]+(\.[0-9]+)*[a-z]?$"#, options: .regularExpression) != nil
            || token.range(of: #"^[0-9]+x[0-9]+b$"#, options: .regularExpression) != nil
    }

    static func isSize(_ tag: String) -> Bool { tag.range(of: #"^[0-9]+(\.[0-9]+)?[bm]$"#, options: .regularExpression) != nil }

    static let modelWords: Set<String> = [
        "mini", "nano", "micro", "tiny", "small", "medium", "large", "pro", "plus", "max", "ultra", "lite", "light", "flash",
        "turbo", "instruct", "chat", "latest", "preview", "exp", "experimental", "haiku", "sonnet", "opus", "coder", "code",
        "codex", "reasoner", "reasoning", "vision", "thinking", "base", "it", "omni", "audio", "realtime", "search", "long",
        "air", "oss", "luna", "embed", "embedding", "nemo", "saba", "versatile", "instant", "fast", "high", "low", "distill",
        "online", "image", "tts", "transcribe", "hf", "moe", "vl", "math", "next", "premier", "edge", "maverick", "scout",
    ]

    static let knownVendors: Set<String> = [
        "anthropic", "openai", "google", "meta", "meta-llama", "mistral", "mistralai", "deepseek", "deepseek-ai", "qwen", "x-ai",
        "xai", "moonshotai", "z-ai", "zhipuai", "thudm", "cohere", "microsoft", "nvidia", "amazon", "ai21", "perplexity", "writer",
        "minimax", "baidu", "bytedance", "tencent", "01-ai", "nousresearch", "openrouter",
    ]
    static let bedrockRegions: Set<String> = ["us", "eu", "apac", "global", "jp", "au", "ca", "us-gov"]
    static let knownFamilies: [String] = [
        "claude", "gpt", "chatgpt", "o1", "o3", "o4", "gemini", "gemma", "llama", "codellama", "mistral", "mixtral", "codestral",
        "ministral", "magistral", "devstral", "pixtral", "deepseek", "qwen", "qwq", "kimi", "moonshot", "glm", "chatglm", "grok",
        "command", "phi", "nova", "titan", "jamba", "palmyra", "sonar", "yi", "ernie", "doubao", "hunyuan", "minimax", "abab",
        "baichuan", "step", "hermes", "auto",
    ]
}
