import Foundation

extension AIConfig {

    public struct Environment: Sendable {
        public var packInstalled: @Sendable (Language) -> Bool
        public var apps: AppCatalog
        public var awsProfiles: @Sendable () -> [String]
        public var knownModels: @Sendable (Provider) -> [String]
        public var offeredProviders: [Provider]
        public var hasKey: @Sendable (Provider) -> Bool
        public var language: String
        public var chinese: Bool {
            get { InterfaceLanguage.isChinese(language) }
            set { language = InterfaceLanguage.code(chinese: newValue) }
        }
        public var typedText: String
        public var knownHosts: Set<String>
        public var iCloudDriveAvailable: @Sendable () -> Bool

        public init(
            packInstalled: @escaping @Sendable (Language) -> Bool = { _ in true }, apps: AppCatalog = AppCatalog(),
            awsProfiles: @escaping @Sendable () -> [String] = { [] },
            knownModels: @escaping @Sendable (Provider) -> [String] = { _ in [] },
            offeredProviders: [Provider] = [.bedrock, .anthropic, .gemini, .openai],
            hasKey: @escaping @Sendable (Provider) -> Bool = { _ in false }, chinese: Bool = false,
            language: String? = nil, typedText: String = "", knownHosts: Set<String> = AIConfig.compatibleHosts,
            iCloudDriveAvailable: @escaping @Sendable () -> Bool = { true }
        ) {
            self.packInstalled = packInstalled
            self.apps = apps
            self.awsProfiles = awsProfiles
            self.knownModels = knownModels
            self.offeredProviders = offeredProviders
            self.hasKey = hasKey
            self.language = language ?? InterfaceLanguage.code(chinese: chinese)
            self.typedText = typedText
            self.knownHosts = knownHosts
            self.iCloudDriveAvailable = iCloudDriveAvailable
        }
    }

    public static let compatibleHosts: Set<String> = [
        "api.openai.com", "api.deepseek.com", "dashscope.aliyuncs.com", "dashscope-intl.aliyuncs.com", "api.moonshot.cn",
        "open.bigmodel.cn", "api.siliconflow.cn", "openrouter.ai",
    ]

    public static func typedHosts(_ text: String) -> Set<String> {
        var hosts = Set<String>()
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        let urls = try! NSRegularExpression(pattern: #"[A-Za-z][A-Za-z0-9+.-]*://[^\s"'<>()\[\]]+"#)
        for match in urls.matches(in: text, range: all) {
            if let host = URLComponents(string: ns.substring(with: match.range))?.host, !host.isEmpty {
                hosts.insert(normalizedHost(host))
            }
        }
        let label = #"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"#
        let notCJK = #"[\p{L}\p{M}\p{N}.\-&&[^\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]]"#
        let names = try! NSRegularExpression(pattern: #"(?<!\#(notCJK))(?:\#(label)\.)+[A-Za-z]{2,63}\.?(?!\#(notCJK))"#)
        for match in names.matches(in: text, range: all) { hosts.insert(normalizedHost(ns.substring(with: match.range))) }
        let ipv4 = try! NSRegularExpression(pattern: #"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])"#)
        for match in ipv4.matches(in: text, range: all) {
            let address = ns.substring(with: match.range)
            if address.split(separator: ".").allSatisfy({ Int($0).map { $0 <= 255 } ?? false }) { hosts.insert(address) }
        }
        let ipv6 = try! NSRegularExpression(pattern: #"\[[0-9A-Fa-f:.]*:[0-9A-Fa-f:.]*\]"#)
        for match in ipv6.matches(in: text, range: all) { hosts.insert(normalizedHost(ns.substring(with: match.range))) }
        return hosts
    }

    public static func namedProvider(_ text: String) -> Provider? {
        let words = AIConfigFit.Words(text)
        guard words.lowered.range(of: #"\p{L}\.\p{L}"#, options: .regularExpression) == nil, !movesAway(words.lowered) else { return nil }
        let named = providerNames.filter { $0.value.contains(where: words.contains) }.map(\.key)
        return named.count == 1 ? named[0] : nil
    }

    static func namedService(_ text: String) -> Provider? {
        guard let named = namedProvider(text) else { return nil }
        let words = AIConfigFit.Words(text)
        return (serviceNames[named] ?? []).contains(where: words.contains) ? named : nil
    }

    static let serviceNames: [Provider: [String]] = [
        .bedrock: ["bedrock", "aws", "amazon", "亚马逊", "亞馬遜", "アマゾン", "아마존"],
        .anthropic: ["anthropic"],
        .gemini: ["gemini", "google", "谷歌", "グーグル", "ジェミニ", "구글", "제미나이"],
        .openai: ["openai", "openrouter", "ollama", "siliconflow", "硅基", "오픈ai"],
        .hosted: ["allinoneime cloud"],
        .apple: ["apple intelligence", "on-device", "本机", "本機"],
    ]

    static func movesAway(_ lowered: String) -> Bool {
        lowered.range(of: awayPattern, options: .regularExpression) != nil || awayCJK.contains(where: lowered.contains)
    }

    static let awayWords = [
        "not", "no", "never", "dont", "doesnt", "isnt", "cant", "wont", "stop", "stopped", "quit", "drop", "ditch", "avoid", "without",
        "instead", "rather", "other", "another", "else", "different", "except", "besides", "away", "from", "off", "replace", "remove",
        "leave", "abandon", "too", "slow", "slower", "expensive", "hate", "broken",
        "nicht", "kein", "keine", "keinen", "keinem", "keiner", "nie", "niemals", "ohne", "statt", "anstatt", "anstelle", "stattdessen",
        "andere", "anderen", "anderer", "anderes", "außer", "weg", "von", "aufhören", "hör auf", "höre auf", "langsam", "teuer", "ersetze",
        "ersetzen", "entferne",
        "pas", "ne", "plus", "jamais", "sans", "au lieu", "plutôt", "autre", "autres", "arrête", "arrêter", "arrêtez", "quitte", "quitter",
        "abandonne", "lent", "lente", "cher", "chère", "remplace", "remplacer", "sauf",
        "nunca", "sin", "deja", "dejar", "deje", "en lugar", "en vez", "otro", "otra", "otros", "otras", "lento", "lenta", "caro", "cara",
        "quita", "quitar", "reemplaza", "reemplazar", "excepto", "salvo", "distinto", "distinta", "diferente",
        "não", "nao", "sem", "pare", "parar", "para de", "deixe", "deixar", "deixa", "em vez", "ao invés", "tire", "tirar", "tira",
        "substitua", "substituir", "exceto",
    ]

    static let awayPattern: String = {
        let notCJK = #"[\p{L}\p{M}\p{N}&&[^\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]]"#
        let words = awayWords.map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: #"\s+"#) }
        return #"(?<!\#(notCJK))(?:\#(words.joined(separator: "|")))(?!\#(notCJK))|\p{L}n['’]t(?!\p{L})|(?<!\p{L})n['’](?=\p{L})"#
            + #"|(?<!\p{Hangul})안"#
    }()

    static let awayCJK = [
        "不", "别", "別", "没", "沒", "停", "换掉", "換掉", "换一个", "換一個", "换个", "換個", "其他", "其它", "另", "除了", "以外", "之外",
        "太", "慢", "贵", "貴", "从", "從", "离开", "離開", "放弃", "放棄", "弃", "棄", "掉", "取消", "讨厌", "討厭", "代替", "替换", "替換",
        "ない", "なく", "わず", "やめ", "止め", "他の", "ほかの", "遅", "高い", "から", "代わり", "外し", "外す", "嫌", "だめ", "ダメ",
        "말고", "않", "그만", "대신", "다른", "느려", "느리", "비싸", "에서", "빼", "제외", "싫", "지 마", "지마", "못",
    ]

    public static func switchAsked(_ text: String) -> Bool? {
        let words = AIConfigFit.Words(text)
        guard words.lowered.range(of: negationPattern, options: .regularExpression) == nil,
            !negationCJK.contains(where: words.lowered.contains)
        else { return nil }
        let off = switchOff.contains(where: words.contains)
        var rest = words.lowered
        for word in switchOff where word.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) {
            rest = rest.replacingOccurrences(of: word, with: " ")
        }
        let on = switchOn.contains(where: AIConfigFit.Words(rest).contains)
        return on == off ? nil : on
    }

    static let switchOn = [
        "on", "enable", "打开", "开启", "启用", "启动", "开通", "开了", "开着", "打開", "開啟", "啟用", "啟動", "開了", "開著",
        "オンに", "をオン", "有効", "켜", "활성화", "einschalt", "anschalt", "aktivier", "activ", "allum", "enciend",
        "encend", "habilit", "ativ", "liga", "ligue",
    ]
    static let switchOff = [
        "off", "disable", "deactivate", "stop", "关闭", "关掉", "关了", "关上", "停用", "禁用", "取消", "關閉", "關掉", "關了", "關上",
        "オフに", "をオフ", "無効", "消し", "止め", "やめ", "停止", "꺼", "끄", "비활성화", "해제", "aus", "ausschalt", "abschalt",
        "deaktivier", "désactiv", "desactiv", "éteins", "éteind", "coupe", "arrête", "apag", "deshabilit", "desativ", "deslig",
        "desabilit",
    ]

    static let negationPattern: String = {
        let words = [
            "not", "no", "never", "dont", "doesnt", "didnt", "cant", "wont", "nicht", "kein", "keine", "keinen", "nie",
            "niemals", "ne", "pas", "jamais", "nunca", "não", "nao",
        ]
        return #"(?<![\p{L}\p{N}])(?:\#(words.joined(separator: "|")))(?![\p{L}\p{N}])|\p{L}n['’]t(?!\p{L})|(?<!\p{L})n['’](?=\p{L})"#
            + #"|(?<!\p{Hangul})안(?!\p{Hangul})"#
    }()

    static let negationCJK = ["不", "别", "別", "没", "沒", "勿", "ない", "ません", "않", "말", "못", "지 마", "지마"]

    static let providerNames: [Provider: [String]] = [
        .bedrock: ["bedrock", "aws", "amazon", "亚马逊", "亞馬遜", "アマゾン", "아마존"] + AIConfigFit.novaModels,
        .anthropic: ["anthropic", "claude", "クロード", "클로드"],
        .gemini: ["gemini", "google", "谷歌", "グーグル", "ジェミニ", "구글", "제미나이"],
        .openai: [
            "openai", "chatgpt", "gpt", "deepseek", "qwen", "kimi", "moonshot", "glm", "zhipu", "siliconflow", "openrouter", "ollama",
            "深度求索", "通义", "千问", "智谱", "月之暗面", "硅基", "오픈ai",
        ],
        .hosted: ["allinoneime cloud"],
        .apple: ["apple intelligence", "on-device", "本机", "本機"],
    ]

    static func normalizedHost(_ host: String) -> String {
        var host = host.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        return host
    }

    public static let maxWordsAdded = 20
    public static let maxWordLength = 64

    public struct Row: Equatable, Sendable {
        public enum Status: Equatable, Sendable {
            case change
            case refused(String)
            case needsKey(Provider)
            case action
        }

        public var key: String
        public var label: String
        public var old: String?
        public var new: String?
        public var status: Status
        public var edit: Edit?
        public var action: Action?

        public init(
            key: String, label: String, old: String? = nil, new: String? = nil, status: Status, edit: Edit? = nil,
            action: Action? = nil
        ) {
            self.key = key
            self.label = label
            self.old = old
            self.new = new
            self.status = status
            self.edit = edit
            self.action = action
        }

        public func text(language: String) -> String {
            let colon = InterfaceWords(language: language).tr("：", ": ")
            switch status {
            case .change: return label + colon + (old ?? "") + " → " + (new ?? "")
            case let .refused(reason): return "✕ " + label + colon + reason
            case .needsKey: return label + colon + (new ?? "")
            case .action: return "→ " + label
            }
        }

        public func text(chinese: Bool) -> String { text(language: InterfaceLanguage.code(chinese: chinese)) }

        public var isRefused: Bool { if case .refused = status { return true } else { return false } }
    }

    public struct Preview: Equatable, Sendable {
        public var rows: [Row]
        public var note: String?
        public var droppedKey = false

        public init(rows: [Row], note: String? = nil, droppedKey: Bool = false) {
            self.rows = rows
            self.note = note
            self.droppedKey = droppedKey
        }

        public var edits: [Edit] { rows.compactMap(\.edit) }
        public var needsKey: Provider? {
            rows.lazy.compactMap { if case let .needsKey(provider) = $0.status { return provider } else { return nil } }.first
        }
        public var actions: [Action] { rows.compactMap(\.action) }
        public var canApply: Bool { !edits.isEmpty || needsKey != nil || !actions.isEmpty }
        public var changesProvider: Bool {
            edits.contains {
                switch $0 {
                case .provider, .awsProfile, .region, .model, .baseURL: return true
                default: return false
                }
            }
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case notUnderstood
        case notAllowed
        case alreadySet
        case unclearSwitch(Key)
        case unclearSetting
    }

    public static func preview(
        _ proposal: Proposal, config: Config, environment env: Environment,
        droppedKey: (dropped: Bool, provider: Provider?) = (false, nil)
    ) -> Result<Preview, Failure> {
        let proposal = followingSentence(proposal, config: config, env: env)
        let (rows, unchanged, unclear) = check(proposal, config: config, environment: env, droppedKey: droppedKey)
        let preview = Preview(rows: rows, note: proposal.note.map { maskingKeys($0) }, droppedKey: droppedKey.dropped)
        guard preview.canApply else {
            if rows.contains(where: \.isRefused) { return .failure(.notAllowed) }
            if let other = unclear.first(where: { if case .unclearSwitch = $0 { return true } else { return false } }) {
                return .failure(other)
            }
            return .failure(unchanged > 0 ? .alreadySet : unclear.first ?? .notUnderstood)
        }
        return .success(preview)
    }

    public static func failureLine(_ failure: Failure, proposal: Proposal?, config: Config, environment env: Environment) -> String {
        let text = Text(language: env.language)
        if failure == .notAllowed, let proposal {
            let refused = check(proposal, config: config, environment: env).rows.filter(\.isRefused)
            if refused.count == 1 { return refused[0].text(language: env.language) }
        }
        if failure == .notUnderstood, let proposal, proposal.changes.isEmpty, let note = proposal.note, note.contains(where: \.isLetter) {
            return maskingKeys(note)
        }
        return text.failure(failure)
    }

    public static func check(
        _ proposal: Proposal, config: Config, environment env: Environment,
        droppedKey: (dropped: Bool, provider: Provider?) = (false, nil)
    )
        -> (rows: [Row], unchanged: Int, unclear: [Failure])
    {
        let proposal = followingSentence(proposal, config: config, env: env)
        let text = Text(language: env.language)
        var working = config
        var rows: [Row] = []
        let order = Setting.allCases
        let sorted = proposal.changes.enumerated().sorted { a, b in
            func rank(_ key: Key) -> Int {
                switch key {
                case let .setting(setting): return order.firstIndex(of: setting) ?? 0
                case .app, .iCloudSync, .autocomplete: return order.count
                case .forbidden: return order.count + 1
                }
            }
            return (rank(a.element.key), a.offset) < (rank(b.element.key), b.offset)
        }.map(\.element)
        var unchanged = 0, unclear: [Failure] = []
        let asked = Asked(env.typedText, config: config, apps: env.apps)
        for change in sorted {
            guard let row = shown(change, check(change, in: working, env: env, text: text), text: text) else {
                if let doubt = asked.unclear(change) { unclear.append(doubt) } else { unchanged += 1 }
                continue
            }
            if let edit = row.edit { apply([edit], to: &working) }
            rows.append(row)
            if case .setting(.redactionWordsAdd) = change.key, !row.isRefused, let words = newWords(change.value, in: config),
                words.refused > 0
            {
                rows.append(
                    Row(key: change.key.path, label: text.label(.redactionWordsAdd), status: .refused(text.wordsRefused(words.refused))))
            }
        }
        let keyed: [Provider] = [.anthropic, .gemini, .openai, .hosted]
        let switched = working.provider != config.provider ? working.provider : nil
        if let target = switched, keyed.contains(target), !env.hasKey(target) {
            rows = rows.filter { $0.edit != .provider(target) }
            rows.append(
                Row(
                    key: Setting.provider.path, label: text.needsKey(target), new: text.addKey(target, choose: true),
                    status: .needsKey(target)))
            return (rows, unchanged, unclear)
        }
        let wanted = droppedKey.provider ?? switched ?? (droppedKey.dropped ? config.provider : nil)
        if let provider = wanted, keyed.contains(provider), !env.hasKey(provider) || droppedKey.dropped {
            rows.append(
                Row(
                    key: "\(provider.rawValue).apiKey", label: text.keyLabel(provider), new: text.enterKey(provider),
                    status: .needsKey(provider)))
        }
        return (rows, unchanged, unclear)
    }

    struct Asked {
        let on: Bool?
        let namesAutocomplete: Bool
        let parts: Set<AIConfigPrompt.Part>

        init(_ typed: String, config: Config, apps: AppCatalog) {
            let context = AIConfigPrompt.Context(config: config, apps: apps)
            on = autocompleteAsked(typed, context: context) == nil ? switchAsked(typed) : nil
            namesAutocomplete = (autocompleteNames + autocompleteHints).contains(where: AIConfigFit.Words(typed).contains)
            var parts = Set(AIConfigFit.relevance([typed], context: context).parts)
            if !parts.isDisjoint(with: [.provider, .aws]) { parts.formUnion([.provider, .aws]) }
            self.parts = parts
        }

        func unclear(_ change: Change) -> Failure? {
            let part: AIConfigPrompt.Part, isSwitch: Bool
            switch change.key {
            case let .setting(setting): (part, isSwitch) = (.of(setting), setting.isFlag)
            case .iCloudSync: (part, isSwitch) = (.iCloudSync, true)
            case .autocomplete:
                if namesAutocomplete { return nil }
                if !parts.isEmpty { return .unclearSetting }
                (part, isSwitch) = (.typing, true)
            case .app: (part, isSwitch) = (.apps, false)
            case .forbidden: return nil
            }
            if isSwitch, case let .bool(value) = change.value, let on, value != on { return .unclearSwitch(change.key) }
            return !parts.isEmpty && !parts.contains(part) ? .unclearSetting : nil
        }
    }

    static func shown(_ change: Change, _ row: Row?, text: Text) -> Row? {
        let secretKey: Bool
        let label: String
        switch change.key {
        case let .setting(setting):
            (secretKey, label) = (false, text.label(setting))
        case .iCloudSync:
            (secretKey, label) = (false, text.iCloudSyncLabel)
        case .autocomplete:
            (secretKey, label) = (false, text.autocompleteLabel)
        case let .app(name, field):
            (secretKey, label) = (looksLikeKey(name), text.appLabel(looksLikeKey(name) ? text.someApp : name, field))
        case let .forbidden(path, secret):
            (secretKey, label) = (looksLikeKey(path), secret ? text.keyLabel(nil) : looksLikeKey(path) ? text.someSetting : path)
        }
        let quotes =
            row.map { row in
                [row.label, row.old, row.new, { if case let .refused(reason) = row.status { return reason } else { return nil } }()]
                    .contains { $0.map(looksLikeKey) ?? false }
            } ?? false
        guard secretKey || holdsKey(change.value) || quotes else { return row }
        return Row(key: maskingKeys(change.key.path), label: label, status: .refused(text.secretValue))
    }

    static func check(_ change: Change, in config: Config, env: Environment, text: Text) -> Row? {
        switch change.key {
        case let .forbidden(path, secret):
            if !secret, let removed = RemovedAppField.of(path) {
                return Row(
                    key: path, label: text.appLabel(removed.app, removed.field),
                    status: .refused(text.notPerApp(removed.field, switchKey: config.switchKey)))
            }
            return Row(
                key: path, label: secret ? text.keyLabel(nil) : path,
                status: .refused(secret ? text.secretRefused : path.hasPrefix("iCloudSync.") ? text.syncOnlyInSettings : text.notHere))
        case .iCloudSync:
            return checkICloudSync(change.value, in: config, env: env, text: text)
        case .autocomplete:
            return checkAutocomplete(change.value, in: config, text: text)
        case .setting(.commandTrigger):
            return checkCommandTrigger(change.value, in: config, text: text)
        case let .setting(setting):
            return checkSetting(setting, change.value, in: config, env: env, text: text)
        case let .app(name, field):
            return checkApp(name, field, change.value, in: config, env: env, text: text)
        }
    }

    private static func checkSetting(_ setting: Setting, _ value: JSONValue, in config: Config, env: Environment, text: Text) -> Row? {
        let label = text.label(setting)
        func refused(_ reason: String) -> Row { Row(key: setting.path, label: label, status: .refused(reason)) }
        func row(_ old: String, _ new: String, _ edit: Edit) -> Row? {
            Row(key: setting.path, label: label, old: old, new: new, status: .change, edit: edit)
        }
        if setting.isFlag {
            guard case let .bool(on) = value else { return refused(text.notValid) }
            let before = flag(setting, in: config)
            guard on != before else { return nil }
            let kept = setting == .rememberQuestions && !on ? text.questionsKept : ""
            return row(text.onOff(before), text.onOff(on) + kept, .flag(setting, on))
        }
        switch setting {
        case .outputLanguages:
            guard let codes = value.strings else { return refused(text.notValid) }
            var languages: [OutputLanguage] = []
            for code in codes {
                guard let language = outputLanguage(code) else { return refused(text.unknownLanguage(code)) }
                if !languages.contains(language) { languages.append(language) }
            }
            guard !languages.isEmpty else { return refused(text.atLeastOne) }
            guard languages.count <= maxOutputLanguages else { return refused(text.tooMany(maxOutputLanguages)) }
            guard languages != config.outputLanguages else { return nil }
            return row(text.outputs(config.outputLanguages), text.outputs(languages), .outputLanguages(languages))
        case .inputLanguages:
            guard let codes = value.strings else { return refused(text.notValid) }
            var languages: [Language] = []
            for code in codes {
                guard let language = inputLanguage(code) else { return refused(text.unknownLanguage(code)) }
                if !languages.contains(language) { languages.append(language) }
            }
            guard !languages.isEmpty else { return refused(text.atLeastOne) }
            guard languages.count <= Config.maxInputLanguages else { return refused(text.tooMany(Config.maxInputLanguages)) }
            if let missing = languages.first(where: {
                !config.inputLanguages.contains($0) && LanguagePack.for($0) != nil && !env.packInstalled($0)
            }) {
                return refused(text.needsPack(missing))
            }
            guard languages != config.inputLanguages else { return nil }
            return row(text.inputs(config.inputLanguages), text.inputs(languages), .inputLanguages(languages))
        case .defaultInput:
            guard case let .string(code) = value else { return refused(text.notValid) }
            guard let language = inputLanguage(code) else { return refused(text.unknownLanguage(code)) }
            guard config.inputLanguages.contains(language) else { return refused(text.notAnInputLanguage(language)) }
            guard language != config.defaultInput else { return nil }
            return row(text.input(config.defaultInput), text.input(language), .defaultInput(language))
        case .candidateLayout:
            guard case let .string(name) = value, let layout = CandidateArrangement(rawValue: name.lowercased()) else {
                return refused(text.notValid)
            }
            return layout == config.candidateLayout
                ? nil : row(text.layout(config.candidateLayout), text.layout(layout), .candidateLayout(layout))
        case .typeOutRate:
            guard case let .number(rate) = value else { return refused(text.notValid) }
            guard rate >= TypeOut.slowestRate * 0.999, rate <= TypeOut.fastestRate else { return refused(text.outOfRange) }
            let rounded = roundedRate(rate)
            return rounded == config.typeOutRate ? nil : row(text.rate(config.typeOutRate), text.rate(rounded), .typeOutRate(rounded))
        case .redactionWordsAdd:
            guard let words = newWords(value, in: config) else { return refused(text.notValid) }
            guard !words.added.isEmpty else { return words.refused > 0 ? refused(text.wordsRefused(words.refused)) : nil }
            return row(text.wordCount(config.redaction.customWords.count), text.added(words.added), .addWords(words.added))
        case .provider:
            guard case let .string(name) = value, let provider = Provider(rawValue: name.lowercased()) else {
                return refused(text.notValid)
            }
            guard env.offeredProviders.contains(provider) else { return refused(text.notOffered) }
            guard provider != config.provider else {
                guard let named = namedService(env.typedText), named != provider else { return nil }
                return refused(text.notTheOneNamed(named, chosen: provider))
            }
            if let named = namedProvider(env.typedText), named != provider { return refused(text.notTheOneNamed(named, chosen: provider)) }
            return row(text.provider(config.provider), text.provider(provider), .provider(provider))
        case .awsProfile:
            guard case let .string(name) = value, !name.isEmpty else { return refused(text.notValid) }
            guard env.awsProfiles().contains(name) else { return refused(text.unknownProfile) }
            return name == config.awsProfile ? nil : row(config.awsProfile, name, .awsProfile(name))
        case .region:
            var region: String?
            switch value {
            case .null: region = nil
            case let .string(name): region = name.isEmpty ? nil : name.lowercased()
            default: return refused(text.notValid)
            }
            if let region, !regions.contains(region) { return refused(text.unknownRegion) }
            return region == config.region ? nil : row(config.region ?? text.profileRegion, region ?? text.profileRegion, .region(region))
        case .modelId, .anthropicModel, .geminiModel, .openaiModel:
            let provider = setting.modelProvider!
            guard case let .string(id) = value, !id.isEmpty else { return refused(text.notValid) }
            guard env.knownModels(provider).contains(id) else { return refused(text.unknownModel) }
            let current = config.settings(for: provider).model
            return id == current ? nil : row(current ?? text.byDefault, id, .model(provider, id))
        case .openaiBaseURL:
            var url: String?
            switch value {
            case .null: url = nil
            case let .string(text): url = text.isEmpty ? nil : text
            default: return refused(text.notValid)
            }
            if let url {
                guard let parsed = URL(string: url), parsed.scheme?.lowercased() == "https", let host = parsed.host?.lowercased(),
                    !host.isEmpty, parsed.user == nil, parsed.password == nil
                else { return refused(text.httpsOnly) }
                guard env.knownHosts.contains(host) || typedHosts(env.typedText).contains(normalizedHost(host)) else {
                    return refused(text.typeAddress)
                }
            }
            let current = config.openai.baseURL
            return url == current
                ? nil
                : row(current.map(AIConfigPrompt.shownURL) ?? text.byDefault, url ?? text.byDefault, .baseURL(url))
        default:
            return refused(text.notValid)
        }
    }

    private static func checkApp(
        _ name: String, _ field: AppField, _ value: JSONValue, in config: Config, env: Environment,
        text: Text
    ) -> Row? {
        let path = "appProfiles.\(name).\(field.rawValue)"
        let bundleID: String, appName: String
        let profiled = AppCatalog(apps: config.appProfiles.keys.map { AppCatalog.App(bundleID: $0, names: [$0]) })
        switch env.apps.resolve(name) {
        case let .found(id, shown): (bundleID, appName) = (id, shown)
        case let .ambiguous(names):
            return Row(key: path, label: text.appLabel(name, field), status: .refused(text.ambiguousApp(names)))
        case .none:
            guard case let .found(id, _) = profiled.resolve(name) else {
                return Row(key: path, label: text.appLabel(name, field), status: .refused(text.unknownApp))
            }
            (bundleID, appName) = (id, name)
        }
        let key = config.profileKey(for: bundleID) ?? bundleID
        let label = text.appLabel(appName, field)
        let resolved = "appProfiles.\(key).\(field.rawValue)"
        func refused(_ reason: String) -> Row { Row(key: resolved, label: label, status: .refused(reason)) }
        let profile = config.profile(for: bundleID) ?? AppProfile()
        func row(_ old: String, _ new: String, _ edit: AppValue) -> Row {
            Row(key: resolved, label: label, old: old, new: new, status: .change, edit: .app(key, edit))
        }
        switch field {
        case .noAI:
            var on: Bool?
            switch value {
            case .null: on = nil
            case let .bool(flag): on = flag
            default: return refused(text.notValid)
            }
            if on == false { on = nil }
            guard on != profile.noAI else { return nil }
            return row(text.onOff(profile.noAI == true), text.onOff(on == true), .noAI(on))
        case .suggestionsInsert:
            var insert: SuggestionsInsert?
            switch value {
            case .null: insert = nil
            case let .string(name):
                guard let found = SuggestionsInsert.offered.first(where: { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame })
                else { return refused(text.notValid) }
                insert = found
            default: return refused(text.notValid)
            }
            guard insert != profile.suggestionsInsert else { return nil }
            return row(text.appInsert(profile.suggestionsInsert), text.appInsert(insert), .suggestionsInsert(insert))
        }
    }

    static func newWords(_ value: JSONValue, in config: Config) -> (added: [String], refused: Int)? {
        guard let words = value.strings else { return nil }
        let have = Set(config.redaction.customWords.map { $0.lowercased() })
        var seen = Set<String>(), added: [String] = [], refused = 0
        for raw in words {
            let word = raw.trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty, !have.contains(word.lowercased()), seen.insert(word.lowercased()).inserted else { continue }
            if word.contains(where: \.isNewline) || word.count > maxWordLength || added.count >= maxWordsAdded {
                refused += 1
            } else {
                added.append(word)
            }
        }
        return (added, refused)
    }

    static func outputLanguage(_ code: String) -> OutputLanguage? {
        OutputLanguage.catalog.first { $0.code.caseInsensitiveCompare(code.trimmingCharacters(in: .whitespaces)) == .orderedSame }
    }

    static func inputLanguage(_ code: String) -> Language? { Language(rawValue: code.lowercased().trimmingCharacters(in: .whitespaces)) }

    static func roundedRate(_ rate: Double) -> Double {
        if rate >= 1 { return rate.rounded() }
        let seconds = 1 / rate
        return 1 / (seconds < 2 ? (seconds * 10).rounded() / 10 : seconds.rounded())
    }
}
