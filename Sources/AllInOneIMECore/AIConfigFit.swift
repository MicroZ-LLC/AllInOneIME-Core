import Foundation

public struct AIConfigFit: Sendable {
    public var scope: AIConfigPrompt.Scope
    public var turns: [Refinement.Turn]
    public var tools: [GuidedTool]
    public var body: ConverseRequest
    public var schema: GuidedSchema
    public var tokens: Int
    public var counted = false

    public static let answerRoom = 600
    public static let toolRoom = 250
    public static let retryScale = 1.3

    public static func reserve(tools: Bool) -> Int { answerRoom + (tools ? toolRoom : 0) }

    public static func estimatedTokens(_ request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) -> Int {
        let texts = [request.instructions, request.prompt] + request.examples.map(\.prompt)
        return texts.map(AppleModel.estimatedTokens).reduce(0, +) + request.examples.map { estimatedJSONTokens($0.response) }.reduce(0, +)
            + 8 * (2 * request.examples.count + 2) + overhead
            + estimatedJSONTokens(schema.jsonSchema) + tools.map { estimatedJSONTokens($0.jsonSchema) }.reduce(0, +)
    }

    static let overhead = 32

    static func estimatedJSONTokens(_ json: String) -> Int { json.utf8.count * 2 / 5 + 4 }

    public static func relevance(
        _ texts: [String], answers: [String] = [], context: AIConfigPrompt.Context,
        ignoring: Set<String> = []
    ) -> (parts: [AIConfigPrompt.Part], apps: [String]) {
        let (namesMagicKey, rest) = magicKeyNamed(texts.joined(separator: "\n"))
        let text = Words(rest)
        var parts: Set<AIConfigPrompt.Part> = namesMagicKey ? [.magicKey] : []
        for (part, words) in Self.words where words.contains(where: { !ignoring.contains($0) && text.contains($0) }) { parts.insert(part) }
        if Self.languageNames.contains(where: text.contains) { parts.formUnion([.outputLanguages, .inputLanguages]) }
        if text.hasRegion { parts.insert(.aws) }
        var named = Set<String>()
        for app in context.apps.apps where app.names.contains(where: { $0.count >= 2 && text.contains($0) }) || text.contains(app.bundleID)
        {
            named.insert(app.bundleID.lowercased())
            parts.insert(.apps)
        }
        var apps: [String] = []
        for key in context.config.appProfiles.keys.sorted() where named.contains(key.lowercased()) || text.contains(key) {
            apps.append(key)
        }
        if !apps.isEmpty { parts.insert(.apps) }
        for answer in answers {
            guard let proposal = try? AIConfig.parse(AIConfigPrompt.canonical(answer)) else { continue }
            for change in proposal.changes {
                switch change.key {
                case let .setting(setting): parts.insert(.of(setting))
                case .iCloudSync: parts.insert(.iCloudSync)
                case .autocomplete: parts.insert(.typing)
                case let .app(app, _):
                    parts.insert(.apps)
                    let lower = app.lowercased()
                    let ids = Set(
                        context.apps.apps.filter { $0.bundleID.lowercased() == lower || $0.names.contains { $0.lowercased() == lower } }
                            .map { $0.bundleID.lowercased() })
                    for key in context.config.appProfiles.keys.sorted()
                    where !apps.contains(key) && (key.lowercased() == lower || ids.contains(key.lowercased())) {
                        apps.append(key)
                    }
                case .forbidden: break
                }
            }
        }
        if parts.contains(.aws) { parts.insert(.provider) }
        return (AIConfigPrompt.Part.allCases.filter(parts.contains), apps)
    }

    static let priority: [AIConfigPrompt.Part] = [
        .outputLanguages, .inputLanguages, .candidateLayout, .apps, .typing,
        .provider, .privacy, .selection, .questions, .updates, .magicKey, .iCloudSync, .aws,
    ]

    static let words: [AIConfigPrompt.Part: [String]] = [
        .outputLanguages: [
            "translat", "output", "target language", "翻译", "翻譯", "译成", "譯成", "译为", "譯為", "输出", "輸出", "翻訳", "出力",
            "번역", "출력", "übersetz", "ausgabe", "tradu", "sortie", "salida", "saída",
        ],
        .inputLanguages: [
            "input", "type in", "typing language", "keyboard", "default language", "language pack", "pinyin", "hangul",
            "输入", "輸入", "打字的语言", "拼音", "语言包", "語言包", "键盘", "鍵盤", "入力", "キーボード", "입력", "한글", "키보드",
            "eingabe", "tastatur", "saisie", "clavier", "entrada", "teclado",
        ],
        .candidateLayout: [
            "candidate", "row", "rows", "column", "horizontal", "vertical", "side by side", "one under", "候选", "候選", "横排", "竖排",
            "橫排", "豎排", "候補", "縦", "후보", "가로", "세로", "kandidat", "zeile", "spalte", "candidat", "ligne", "colonne",
            "candidato", "fila", "columna", "linha", "coluna",
        ],
        .typing: [
            "type out", "typing", "typed in", "character by character", "speed", "fast", "slow", "typo", "mistake", "like a person",
            "human", "逐字", "打字", "上屏", "速度", "快", "慢", "错字", "錯字", "打错", "打錯", "真人", "タイピング", "タイプ", "速さ",
            "타이핑", "속도", "오타", "tipp", "geschwindigkeit", "schnell", "langsam", "frappe", "vitesse", "rapide", "lent",
            "escrit", "velocidad", "rápid", "lent", "digita", "velocidade",
        ] + AIConfig.autocompleteNames + AIConfig.autocompleteHints,
        .selection: [
            "selection", "selected", "select", "选中", "選中", "选择", "選擇", "選取", "選択", "선택", "auswahl", "markiert",
            "sélection", "selección", "seleção", "selecion",
        ],
        .questions: [
            "question", "history", "remember", "问题", "問題", "记住", "記住", "历史", "歷史", "質問", "履歴", "覚え", "질문", "기록",
            "기억", "frage", "verlauf", "merk", "historique", "mémor", "pregunta", "historial", "record", "pergunta", "histórico", "lembr",
        ],
        .privacy: [
            "hide", "hidden", "redact", "privacy", "private", "sensitive", "mask", "email", "e-mail", "phone", "card", "ip", "token",
            "key", "隐藏", "隱藏", "敏感", "隐私", "隱私", "脱敏", "去敏", "邮箱", "郵箱", "电话", "電話", "卡号", "卡號", "密钥", "密鑰",
            "隠", "非表示", "個人情報", "メール", "電話番号", "숨기", "숨김", "개인정보", "이메일", "전화", "verberg", "datenschutz",
            "telefon", "masquer", "confidentialit", "téléphone", "ocult", "privacidad", "teléfono", "esconder", "privacidade",
        ],
        .updates: ["update", "new version", "更新", "新版本", "アップデート", "업데이트", "aktualisier", "mise à jour", "actualiza", "atualiza"],
        .iCloudSync: ["icloud", "sync", "同步", "同期", "동기화", "synchron", "sincroniz"],
        .provider: [
            "provider", "model", "claude", "anthropic", "haiku", "sonnet", "opus", "gemini", "google", "openai", "gpt", "chatgpt",
            "deepseek", "qwen", "kimi", "moonshot", "glm", "zhipu", "siliconflow", "openrouter", "ollama", "bedrock", "amazon",
            "aws", "base url", "baseurl", "url", "endpoint", "apple intelligence", "on-device", "on this mac", "cloud",
            "ai service", "服务", "服務", "模型", "亚马逊", "亞馬遜", "谷歌", "深度求索", "通义", "千问", "智谱", "月之暗面", "硅基", "本机",
            "本機", "云", "雲", "智能", "プロバイダ", "モデル", "サービス", "アマゾン", "グーグル", "クロード", "ジェミニ", "제공", "모델",
            "서비스", "아마존", "구글", "클로드", "제미나이", "오픈ai", "anbieter", "modell", "dienst", "fournisseur", "modèle",
            "servic", "proveedor", "modelo", "provedor",
        ] + novaModels,
        .aws: [
            "aws", "bedrock", "amazon", "region", "profile", "亚马逊", "亞馬遜", "区域", "區域", "地区", "地區", "アマゾン",
            "リージョン", "プロファイル", "아마존", "리전", "프로필", "profil", "región", "região",
        ] + novaModels,
        .apps: [
            "app", "apps", "application", "program", "应用", "應用", "软件", "軟體", "軟件", "程序", "程式", "アプリ", "앱", "anwendung", "appli",
            "aplicación", "aplicativo", "programa",
        ],
    ]

    static let novaModels = ["nova lite", "nova pro", "nova micro", "nova premier", "nova 2"]

    static let interfaceLanguages = ["en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es", "pt-BR"]

    static let languageNames: [String] = {
        var names = Set<String>()
        for language in interfaceLanguages {
            for output in OutputLanguage.catalog { names.insert(output.name(in: language).lowercased()) }
            for input in Language.allCases { names.insert(input.name(in: language).lowercased()) }
        }
        names.formUnion(Language.allCases.flatMap { [$0.displayName, $0.englishName.lowercased()] })
        return names.filter { $0.count >= 2 }.sorted()
    }()

    struct Words {
        let lowered: String
        let words: [String]
        let joined: String

        init(_ text: String) {
            lowered = text.lowercased()
            var words: [String] = []
            var word = "", cjk = false
            for character in lowered {
                let letter = character.isLetter || character.isNumber
                let isCJK = letter && Self.isCJK(character)
                if !word.isEmpty, !letter || isCJK != cjk {
                    words.append(word)
                    word = ""
                }
                if letter { word.append(character) }
                cjk = isCJK
            }
            if !word.isEmpty { words.append(word) }
            self.words = words
            joined = " " + words.joined(separator: " ")
        }

        static func isCJK(_ character: Character) -> Bool {
            switch character.unicodeScalars.first?.value ?? 0 {
            case 0x1100...0x11FF, 0x2E80...0x9FFF, 0xA960...0xA97F, 0xAC00...0xD7FF, 0xF900...0xFAFF, 0xFF66...0xFFDC, 0x20000...0x3FFFF:
                return true
            default:
                return false
            }
        }

        func contains(_ word: String) -> Bool {
            let word = word.lowercased()
            guard !word.isEmpty else { return false }
            if word.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) { return lowered.contains(word) }
            let parts = word.split { !$0.isLetter && !$0.isNumber }
            if parts.count > 1 {
                let phrase = " " + parts.joined(separator: " ")
                return parts[parts.count - 1].count <= 3 ? (joined + " ").contains(phrase + " ") : joined.contains(phrase)
            }
            if word.count <= 3 { return words.contains(word) }
            return words.contains { $0.hasPrefix(word) }
        }

        var hasRegion: Bool {
            lowered.range(of: #"(?<![a-z0-9])[a-z]{2}(-gov)?-[a-z]+-\d(?![a-z0-9])"#, options: .regularExpression) != nil
        }
    }

    static func plan(
        _ sentence: String, turns: [Refinement.Turn], context: AIConfigPrompt.Context, tools: [GuidedTool],
        protect: (ConverseRequest) -> ConverseRequest, budget: Int, contextSize: Int,
        measure: (AppleModelRequest, GuidedSchema, [GuidedTool]) -> Int
    ) -> AIConfigFit? {
        func build(_ scope: AIConfigPrompt.Scope, turns kept: Int) -> AIConfigFit {
            Self.build(
                sentence, turns: Array(turns.suffix(kept)), context: context, scope: scope, tools: tools, protect: protect,
                contextSize: contextSize, measure: measure)
        }
        func fits(_ fit: AIConfigFit) -> Bool { fit.tokens <= budget - reserve(tools: !fit.tools.isEmpty) }
        let whole = build(.everything, turns: turns.count)
        if fits(whole) { return whole }

        let relevant = relevance(
            [sentence] + turns.map(\.instruction), answers: turns.suffix(1).compactMap { $0.answer.versions.first?.text },
            context: context)
        let named = Set(relevant.apps)
        var scope = AIConfigPrompt.Scope(parts: [], apps: named)
        var kept = min(turns.count, 1)
        var best: AIConfigFit?
        @discardableResult func add(_ part: AIConfigPrompt.Part) -> Bool {
            var next = scope
            next.parts.insert(part)
            let fit = build(next, turns: kept)
            guard fits(fit) else { return false }
            scope = next
            best = fit
            return true
        }
        for part in priority where relevant.parts.contains(part) {
            guard add(part) else { return nil }
        }
        for part in priority where best == nil { add(part) }
        guard best != nil else { return nil }
        while kept < turns.count {
            let fit = build(scope, turns: kept + 1)
            guard fits(fit) else { break }
            kept += 1
            best = fit
        }
        for part in priority where !scope.parts.contains(part) { add(part) }
        if scope.parts.contains(.apps) {
            var all = scope
            all.apps = nil
            let fit = build(all, turns: kept)
            if fits(fit) {
                best = fit
            } else {
                for app in context.config.appProfiles.filter({ !$0.value.isEmpty }).keys.sorted() where !named.contains(app) {
                    var next = scope
                    next.apps?.insert(app)
                    let fit = build(next, turns: kept)
                    guard fits(fit) else { break }
                    scope = next
                    best = fit
                }
            }
        }
        return best
    }

    static func build(
        _ sentence: String, turns: [Refinement.Turn], context: AIConfigPrompt.Context, scope: AIConfigPrompt.Scope,
        tools: [GuidedTool], protect: (ConverseRequest) -> ConverseRequest, contextSize: Int,
        measure: (AppleModelRequest, GuidedSchema, [GuidedTool]) -> Int
    ) -> AIConfigFit {
        let body = protect(AIConfigPrompt.request(sentence, context: context, turns: turns, compact: true, scope: scope))
        let schema = AIConfigPrompt.schema(context, scope: scope)
        let needed = Self.tools(tools, for: scope)
        let apple = AppleModel.request(
            from: body, maxTokens: body.inferenceConfig.maxTokens ?? context.config.maxTokens, contextSize: contextSize)
        return AIConfigFit(scope: scope, turns: turns, tools: needed, body: body, schema: schema, tokens: measure(apple, schema, needed))
    }

    static func tools(_ tools: [GuidedTool], for scope: AIConfigPrompt.Scope) -> [GuidedTool] {
        tools.filter { tool in
            switch tool.name {
            case "findApps": return scope.parts.contains(.apps)
            case "awsProfiles": return scope.parts.contains(.aws)
            case "languagePacks": return scope.parts.contains(.inputLanguages)
            default: return true
            }
        }
    }
}

extension GuidedSchema {
    var jsonSchema: String {
        func quoted(_ text: String) -> String { AIConfig.JSONValue.string(text).json }
        switch self {
        case let .object(name, properties):
            let fields = properties.map { property -> String in
                let inner = property.schema.jsonSchema
                let described = property.description.map { "{\"description\":\(quoted($0)),\(inner.dropFirst())" } ?? inner
                return quoted(property.name) + ":" + described
            }
            let names = properties.map { quoted($0.name) }.joined(separator: ",")
            let required = properties.filter { !$0.optional }.map { quoted($0.name) }.joined(separator: ",")
            return
                "{\"title\":\(quoted(name)),\"type\":\"object\",\"additionalProperties\":false,\"properties\":{\(fields.joined(separator: ","))},"
                + "\"required\":[\(required)],\"x-order\":[\(names)]}"
        case let .choice(name, choices):
            return "{\"title\":\(quoted(name)),\"anyOf\":[\(choices.map(\.jsonSchema).joined(separator: ","))]}"
        case let .strings(_, values):
            return "{\"type\":\"string\",\"enum\":[\(values.map(quoted).joined(separator: ","))]}"
        case let .array(item, min, max):
            return "{\"type\":\"array\",\"items\":\(item.jsonSchema)" + (min.map { ",\"minItems\":\($0)" } ?? "")
                + (max.map { ",\"maxItems\":\($0)" } ?? "") + "}"
        case .string: return "{\"type\":\"string\"}"
        case .bool: return "{\"type\":\"boolean\"}"
        case let .number(min, max): return "{\"type\":\"number\",\"minimum\":\(min),\"maximum\":\(max)}"
        case let .optional(inner): return "{\"title\":\"Optional\",\"anyOf\":[\(inner.jsonSchema),{\"type\":\"null\"}]}"
        }
    }
}

extension GuidedTool {
    var jsonSchema: String {
        let arguments = GuidedSchema.object(
            name: name + "Arguments",
            properties: arguments.map {
                GuidedSchema.Property(name: $0.name, schema: .string, description: $0.description)
            })
        return "{\"type\":\"function\",\"function\":{\"name\":\(AIConfig.JSONValue.string(name).json),"
            + "\"description\":\(AIConfig.JSONValue.string(description).json),\"parameters\":\(arguments.jsonSchema)}}"
    }
}
