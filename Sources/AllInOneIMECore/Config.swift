import Foundation

public struct Config: Codable, Equatable, Sendable {
    public var provider: Provider
    public var awsProfile: String
    public var region: String?
    public var modelId: String
    public var anthropic: ProviderSettings
    public var gemini: ProviderSettings
    public var openai: ProviderSettings
    public var maxTokens: Int
    public var temperature: Double?
    public var timeoutSeconds: Double
    public var rewriteStyles: [String]
    public var outputLanguage: OutputLanguage
    public var outputLanguages: [OutputLanguage]
    public var inputLanguages: [Language]
    public func keyboardLayout(for language: Language) -> String? {
        keyboardLayouts[language.rawValue] ?? language.defaultKeyboardLayout
    }

    public func language(of text: String) -> Language { Language.of(text, french: inputLanguages.contains(.french)) }

    public var hasLanguageToTranslateInto: Bool {
        let chinese = typedChinese
        return outputLanguages.contains { output in inputLanguages.contains { !$0.matches(output, chinese: chinese) } }
    }

    public var codingLanguage: String? {
        didSet { if let codingLanguage, !CodingLanguagePack.isLanguage(codingLanguage) { self.codingLanguage = nil } }
    }

    public var inputs: [Input] { inputLanguages.map(Input.language) + (codingLanguage == nil ? [] : [.code]) }

    public static let maxInputLanguages = 5
    public var defaultInput: Language
    public var improveTranslates: Bool
    public var voiceInput: Bool
    public var voiceLimitMinutes = Config.defaultVoiceLimitMinutes
    public var jargonFile: String?
    public var actionKey: ActionKey
    public var commandTrigger: String = "@" {
        didSet { commandTrigger = Self.validCommandTrigger(commandTrigger) ? commandTrigger : "@" }
    }

    public var uiLanguage: String?
    public var customCommands: [CustomCommand]
    public var presetCommands: [String: PresetOverride] = [:]
    public var unreadCustomCommands: [AIConfig.JSONValue] = []
    public var refusedCustomCommands: [CustomCommand.Refused] = []
    public var unconfirmedCommands: [CustomCommand.Unconfirmed] = []

    public var unreadCustomCommandNames: [String] {
        unreadCustomCommands.compactMap(CustomCommand.Entry.name) + refusedCustomCommands.compactMap(\.name)
    }
    public var extensionFolders: [String]
    public var findRaycastScripts: Bool
    public var hiddenExtensionFolders: [String]
    public var disabledExtensions: [String]
    public var hiddenFromCommandList: [String] = []
    public var extensionPreferences: [String: [String: String]]
    public var extensionSources: [ExtensionSource]
    public var agent: AgentKind
    public var agentCommand: [String]
    public var agentPageContext: Bool
    public var yourName: String = ""
    public var claudeInBackground: Bool
    public var rememberQuestions: Bool
    public var questionContinueIn: [ChatHandoff.Destination]?
    public var questionBackend: QuestionBackend?
    public var sessionMCP: [String: [String: [String]]] = [:]
    public var menuBarIcon: Bool
    public var fuzzyPinyin: [String]
    public var chineseCharacters: ChineseCharacters?
    public var pinyinScheme: String?
    public var shapeCode: String?
    public var englishWords: [String]
    public var addedEnglishWords: [String]
    public var learnsEnglishWords: Bool
    public var removedCandidates: [String]
    public var keyboardLayouts: [String: String]
    public var typeOut: Bool
    public var typeOutRate: Double
    public var typeOutVaries: Bool
    public var typeOutMistakes: Bool
    public var candidateLayout: CandidateArrangement
    public var keyHints: Bool = true
    public var textReplacements: Bool = true
    public var switchKey: SwitchKey
    public var checkForUpdates: Bool
    public var notifiesUpdates: Bool
    public var sendsInstallID: Bool
    public var useSelection: Bool
    public var appProfiles: [String: AppProfile]
    public var redaction: RedactionSettings
    public var autocomplete: Bool = false
    public var iCloudSync: ICloudSyncSettings
    public var notes: NoteSettings
    public var suggestions: Bool?
    public var completionSources: [CompletionSourceApproval] = []
    public var completionSourcesOff: [CompletionSourceKey] = []
    public var pluginsSeen: [String] = []
    public var pluginPreferences: [String: [String: String]] = [:]
    public var suggestionsInsert: SuggestionsInsert?
    public var clipboardHistory: Bool?
    public var clipboardHistoryLimit: Int?

    public func settings(for provider: Provider) -> ProviderSettings {
        switch provider {
        case .bedrock: return ProviderSettings(model: modelId, temperature: temperature)
        case .anthropic: return anthropic.resolved(for: .anthropic)
        case .gemini: return gemini.resolved(for: .gemini)
        case .openai: return openai.resolved(for: .openai)
        case .hosted: return ProviderSettings().resolved(for: .hosted)
        case .apple: return ProviderSettings().resolved(for: .apple)
        }
    }

    public var activeModel: String {
        provider == .bedrock ? modelId : "\(provider.rawValue):\(settings(for: provider).model ?? "")"
    }

    public static let englishWordsKey = CodingKeys.englishWords.rawValue
    public static let addedEnglishWordsKey = CodingKeys.addedEnglishWords.rawValue
    public static let removedCandidatesKey = CodingKeys.removedCandidates.rawValue

    public var jargonURL: URL {
        guard let typed = jargonFile?.trimmingCharacters(in: .whitespaces), !typed.isEmpty else {
            return JargonLibrary.defaultURL
        }
        #if os(Windows)
        let path = CorePaths.windowsExpanded(typed, environment: ProcessInfo.processInfo.environment)
        #else
        let path = typed
        #endif
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: false)
    }

    public init(
        awsProfile: String, region: String?, modelId: String,
        maxTokens: Int, temperature: Double?, timeoutSeconds: Double,
        outputLanguage: OutputLanguage = .english, outputLanguages: [OutputLanguage]? = nil,
        inputLanguages: [Language] = [.english], defaultInput: Language = .english,
        voiceInput: Bool = false, jargonFile: String? = nil,
        actionKey: ActionKey = .enter, uiLanguage: String? = nil, customCommands: [CustomCommand] = [],
        provider: Provider = .bedrock, anthropic: ProviderSettings = ProviderSettings(),
        gemini: ProviderSettings = ProviderSettings(), openai: ProviderSettings = ProviderSettings()
    ) {
        self.provider = provider
        self.anthropic = anthropic
        self.gemini = gemini
        self.openai = openai
        self.awsProfile = awsProfile
        self.region = region
        self.modelId = modelId
        self.maxTokens = maxTokens
        self.temperature = temperature
        self.timeoutSeconds = timeoutSeconds
        self.rewriteStyles = RewriteStyle.defaultNames
        self.outputLanguage = outputLanguage
        self.outputLanguages = outputLanguages ?? [outputLanguage]
        self.inputLanguages = inputLanguages
        self.defaultInput = defaultInput
        self.improveTranslates = false
        self.voiceInput = voiceInput
        self.jargonFile = jargonFile
        self.actionKey = actionKey
        self.uiLanguage = uiLanguage
        self.customCommands = customCommands
        self.extensionFolders = [ExtensionStore.defaultFolder]
        self.findRaycastScripts = true
        self.hiddenExtensionFolders = []
        self.disabledExtensions = []
        self.extensionPreferences = [:]
        self.extensionSources = []
        self.agent = .claude
        self.agentCommand = []
        self.agentPageContext = true
        self.claudeInBackground = true
        self.rememberQuestions = true
        self.questionContinueIn = nil
        self.questionBackend = nil
        self.menuBarIcon = true
        self.fuzzyPinyin = []
        self.pinyinScheme = nil
        self.englishWords = []
        self.addedEnglishWords = []
        self.learnsEnglishWords = true
        self.removedCandidates = []
        self.keyboardLayouts = [:]
        self.typeOut = false
        self.typeOutRate = TypeOut.defaultRate
        self.typeOutVaries = false
        self.typeOutMistakes = false
        self.candidateLayout = .horizontal
        self.switchKey = .shift
        self.checkForUpdates = true
        self.notifiesUpdates = true
        self.sendsInstallID = true
        self.useSelection = true
        self.appProfiles = [:]
        self.redaction = RedactionSettings()
        self.iCloudSync = ICloudSyncSettings()
        self.notes = NoteSettings()
        normalizeLanguages()
    }

    public static let `default` = Config(
        awsProfile: "default",
        region: nil,
        modelId: "us.anthropic.claude-haiku-4-5-20251001-v1:0",
        maxTokens: 2000,
        temperature: 0.3,
        timeoutSeconds: 15
    )

    enum CodingKeys: String, CodingKey, CaseIterable {
        case awsProfile, region, modelId, maxTokens, temperature, timeoutSeconds, rewriteStyles
        case outputLanguage, outputLanguages, inputLanguages, defaultInput, codingLanguage, improveTranslates, voiceInput = "voiceInputOn", voiceLimitMinutes, jargonFile, actionKey, commandTrigger, uiLanguage, customCommands, presetCommands, claudeInBackground, agent, agentCommand, agentPageContext, yourName
        case extensionFolders, findRaycastScripts, hiddenExtensionFolders, disabledExtensions, hiddenFromCommandList, extensionPreferences
        case menuBarIcon, typeOut, typeOutRate, typeOutVaries, typeOutMistakes, typeOutSpeed, fuzzyPinyin, chineseCharacters, pinyinScheme, shapeCode, keyboardLayouts, candidateLayout, keyHints, textReplacements
        case switchKey
        case englishWords, addedEnglishWords, learnsEnglishWords, removedCandidates
        case checkForUpdates, notifiesUpdates, sendsInstallID, useSelection, appProfiles
        case rememberQuestions, questionRounds, questionContinueIn, questionBackend, sessionMCP
        case redaction
        case autocomplete
        case iCloudSync
        case notes
        case suggestions, completionSources, completionSourcesOff, pluginsSeen, pluginPreferences, unconfirmedCommands, suggestionsInsert
        case clipboardHistory, clipboardHistoryLimit
        case extensionSources
        case provider, anthropic, gemini, openai
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config.default
        awsProfile = try c.decodeIfPresent(String.self, forKey: .awsProfile) ?? d.awsProfile
        region = try c.decodeIfPresent(String.self, forKey: .region) ?? d.region
        modelId = try c.decodeIfPresent(String.self, forKey: .modelId) ?? d.modelId
        maxTokens = try c.decodeIfPresent(Int.self, forKey: .maxTokens)
            .flatMap { $0 == Self.oldDefaultMaxTokens ? nil : min(max($0, -Int(Int32.max)), Int(Int32.max)) } ?? d.maxTokens
        temperature = c.contains(.temperature)
            ? try c.decodeIfPresent(Double.self, forKey: .temperature)
            : d.temperature
        timeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .timeoutSeconds).map { min(max($0, -86_400), 86_400) } ?? d.timeoutSeconds
        rewriteStyles = try c.decodeIfPresent([String].self, forKey: .rewriteStyles) ?? d.rewriteStyles
        outputLanguages = try c.decodeIfPresent([OutputLanguage].self, forKey: .outputLanguages) ?? [.english, .chinese]
        inputLanguages = try c.decodeIfPresent([String].self, forKey: .inputLanguages).map { $0.compactMap(Language.init(rawValue:)) }
            ?? [.chinese, .english]
        outputLanguage = try c.decodeIfPresent(OutputLanguage.self, forKey: .outputLanguage)
            ?? (c.contains(.outputLanguages) ? outputLanguages.first : nil) ?? d.outputLanguage
        defaultInput = (try? c.decodeIfPresent(Language.self, forKey: .defaultInput)).flatMap { $0 }
            ?? (c.contains(.inputLanguages) ? inputLanguages.first : .chinese) ?? d.defaultInput
        codingLanguage = (try? c.decodeIfPresent(String.self, forKey: .codingLanguage)).flatMap { $0 }
            .flatMap { CodingLanguagePack.isLanguage($0) ? $0 : nil }
        improveTranslates = try c.decodeIfPresent(Bool.self, forKey: .improveTranslates) ?? d.improveTranslates
        (voiceInput, voiceLimitMinutes) = try Self.decodeVoice(c, default: d)
        jargonFile = try c.decodeIfPresent(String.self, forKey: .jargonFile)
        actionKey = (try? c.decodeIfPresent(ActionKey.self, forKey: .actionKey)).flatMap { $0 } ?? d.actionKey
        let trigger = (try? c.decodeIfPresent(String.self, forKey: .commandTrigger)).flatMap { $0 } ?? "@"
        commandTrigger = Self.validCommandTrigger(trigger) ? trigger : "@"
        uiLanguage = (try? c.decodeIfPresent(String.self, forKey: .uiLanguage)).flatMap { $0 }.flatMap { $0.isEmpty ? nil : $0 }
        let entries = try c.decodeIfPresent([CustomCommand.Entry].self, forKey: .customCommands)
        customCommands = entries?.compactMap(\.command) ?? d.customCommands
        presetCommands = Self.decodePresets(c)
        unreadCustomCommands = entries?.compactMap(\.unread) ?? []
        if !unreadCustomCommands.isEmpty {
            let names = unreadCustomCommands.compactMap(CustomCommand.Entry.name).map { "@" + $0 }.joined(separator: ", ")
            Self.log.notice("kept \(unreadCustomCommands.count) custom command(s) of a type this version doesn't know, to write back as they are: " + names)
        }
        refusedCustomCommands = entries?.compactMap(\.refused) ?? []
        if !refusedCustomCommands.isEmpty {
            Self.log.notice("refused \(refusedCustomCommands.count) custom command(s) it can't read, to write back as they are: "
                            + refusedCustomCommands.map { "@" + ($0.name ?? "?") + " (\($0.reason))" }.joined(separator: ", "))
        }
        extensionFolders = try c.decodeIfPresent([String].self, forKey: .extensionFolders) ?? d.extensionFolders
        findRaycastScripts = try c.decodeIfPresent(Bool.self, forKey: .findRaycastScripts) ?? d.findRaycastScripts
        hiddenExtensionFolders = try c.decodeIfPresent([String].self, forKey: .hiddenExtensionFolders) ?? d.hiddenExtensionFolders
        disabledExtensions = try c.decodeIfPresent([String].self, forKey: .disabledExtensions) ?? d.disabledExtensions
        hiddenFromCommandList = (try? c.decodeIfPresent([String].self, forKey: .hiddenFromCommandList)).flatMap { $0 } ?? []
        extensionPreferences = try c.decodeIfPresent([String: [String: String]].self, forKey: .extensionPreferences)
            ?? d.extensionPreferences
        agent = (try? c.decodeIfPresent(AgentKind.self, forKey: .agent)).flatMap { $0 } ?? d.agent
        agentCommand = try c.decodeIfPresent([String].self, forKey: .agentCommand) ?? d.agentCommand
        (agentPageContext, yourName) = try Self.decodeFront(c, default: d)
        claudeInBackground = try c.decodeIfPresent(Bool.self, forKey: .claudeInBackground) ?? d.claudeInBackground
        rememberQuestions = try c.decodeIfPresent(Bool.self, forKey: .rememberQuestions) ?? d.rememberQuestions
        questionContinueIn = Self.questionContinueIn(in: c)
        questionBackend = Self.questionBackend(in: c)
        sessionMCP = (try? c.decodeIfPresent([String: [String: [String]]].self, forKey: .sessionMCP)).flatMap { $0 } ?? [:]
        menuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .menuBarIcon) ?? d.menuBarIcon
        fuzzyPinyin = FuzzyPinyin.known(try c.decodeIfPresent([String].self, forKey: .fuzzyPinyin) ?? [])
        chineseCharacters = (try? c.decodeIfPresent(String.self, forKey: .chineseCharacters)).flatMap { $0 }
            .flatMap(ChineseCharacters.init(rawValue:))
        (pinyinScheme, shapeCode) = Self.decodeTyping(c)
        englishWords = (try? c.decodeIfPresent([String].self, forKey: .englishWords)).flatMap { $0 } ?? d.englishWords
        addedEnglishWords = (try? c.decodeIfPresent([String].self, forKey: .addedEnglishWords)).flatMap { $0 } ?? d.addedEnglishWords
        learnsEnglishWords = try c.decodeIfPresent(Bool.self, forKey: .learnsEnglishWords) ?? d.learnsEnglishWords
        removedCandidates = Array(((try? c.decodeIfPresent([String].self, forKey: .removedCandidates)).flatMap { $0 }
            ?? d.removedCandidates).suffix(RemovedCandidates.maxCount))
        keyboardLayouts = (try? c.decodeIfPresent([String: String].self, forKey: .keyboardLayouts)).flatMap { $0 } ?? [:]
        typeOut = try c.decodeIfPresent(Bool.self, forKey: .typeOut) ?? d.typeOut
        let older = try? c.decodeIfPresent(String.self, forKey: .typeOutSpeed)
        let olderRate: Double? = ["slow": 8, "normal": 16, "fast": 32, "random": 16][older ?? ""]
        typeOutRate = try c.decodeIfPresent(Double.self, forKey: .typeOutRate) ?? olderRate ?? d.typeOutRate
        typeOutVaries = try c.decodeIfPresent(Bool.self, forKey: .typeOutVaries) ?? (older == "random")
        typeOutMistakes = try c.decodeIfPresent(Bool.self, forKey: .typeOutMistakes) ?? d.typeOutMistakes
        (candidateLayout, keyHints, textReplacements) = try Self.decodePanel(c, default: d)
        switchKey = (try? c.decodeIfPresent(SwitchKey.self, forKey: .switchKey)).flatMap { $0 } ?? d.switchKey
        checkForUpdates = try c.decodeIfPresent(Bool.self, forKey: .checkForUpdates) ?? d.checkForUpdates
        notifiesUpdates = try c.decodeIfPresent(Bool.self, forKey: .notifiesUpdates) ?? d.notifiesUpdates
        sendsInstallID = try c.decodeIfPresent(Bool.self, forKey: .sendsInstallID) ?? d.sendsInstallID
        useSelection = try c.decodeIfPresent(Bool.self, forKey: .useSelection) ?? d.useSelection
        appProfiles = AppProfile.decodeAll(c, forKey: .appProfiles)
        redaction = try c.decodeIfPresent(RedactionSettings.self, forKey: .redaction) ?? d.redaction
        autocomplete = (try? c.decodeIfPresent(Bool.self, forKey: .autocomplete)).flatMap { $0 } ?? d.autocomplete
        extensionSources = ExtensionSource.decodeAll(c, forKey: .extensionSources)
        iCloudSync = (try? c.decodeIfPresent(ICloudSyncSettings.self, forKey: .iCloudSync)).flatMap { $0 } ?? d.iCloudSync
        notes = (try? c.decodeIfPresent(NoteSettings.self, forKey: .notes)).flatMap { $0 } ?? d.notes
        suggestions = (try? c.decodeIfPresent(Bool.self, forKey: .suggestions)).flatMap { $0 }
        completionSources = (try? c.decodeIfPresent([CompletionSourceApproval].self, forKey: .completionSources)).flatMap { $0 } ?? []
        completionSourcesOff = (try? c.decodeIfPresent([CompletionSourceKey].self, forKey: .completionSourcesOff)).flatMap { $0 } ?? []
        pluginsSeen = (try? c.decodeIfPresent([String].self, forKey: .pluginsSeen)).flatMap { $0 } ?? []
        pluginPreferences = (try? c.decodeIfPresent([String: [String: String]].self, forKey: .pluginPreferences)).flatMap { $0 } ?? [:]
        unconfirmedCommands = (try? c.decodeIfPresent([CustomCommand.Unconfirmed].self, forKey: .unconfirmedCommands)).flatMap { $0 } ?? []
        suggestionsInsert = (try? c.decodeIfPresent(String.self, forKey: .suggestionsInsert)).flatMap { $0 }.flatMap(SuggestionsInsert.init(rawValue:))
        clipboardHistory = (try? c.decodeIfPresent(Bool.self, forKey: .clipboardHistory)).flatMap { $0 }
        clipboardHistoryLimit = (try? c.decodeIfPresent(Int.self, forKey: .clipboardHistoryLimit)).flatMap { $0 }
        provider = try c.decodeIfPresent(Provider.self, forKey: .provider) ?? d.provider
        anthropic = try c.decodeIfPresent(ProviderSettings.self, forKey: .anthropic) ?? d.anthropic
        gemini = try c.decodeIfPresent(ProviderSettings.self, forKey: .gemini) ?? d.gemini
        openai = try c.decodeIfPresent(ProviderSettings.self, forKey: .openai) ?? d.openai
        normalizeLanguages()
    }

    public mutating func freeBuiltinNames(taken extensions: [String]) -> [(old: String, new: String)] {
        let builtins = Set(Command.builtins.map(\.name))
        var taken = builtins.union(extensions.map { $0.lowercased() }).union(customCommands.map { $0.name.lowercased() })
            .union(unreadCustomCommandNames.map { $0.lowercased() })
        var renamed: [(old: String, new: String)] = []
        for index in customCommands.indices {
            let name = customCommands[index].name
            guard builtins.contains(name.lowercased()),
                  let new = Self.renameCandidates(for: name).first(where: { !taken.contains($0) }) else { continue }
            taken.insert(new)
            if let mark = unconfirmedCommands.firstIndex(where: { $0.marks(customCommands[index]) }) { unconfirmedCommands[mark].name = new }
            customCommands[index].name = new
            renamed.append((name, new))
        }
        return renamed
    }

    @discardableResult
    public static func writeRenames(_ renamed: [(old: String, new: String)], at url: URL) throws -> [(old: String, new: String)] {
        var written: [(old: String, new: String)] = []
        try AIConfig.patchingFile(at: url) { file in
            guard case var .array(commands)? = file["customCommands"] else { return }
            var done = Set<Int>()
            for pair in renamed {
                let found = commands.indices.first { index in
                    guard !done.contains(index), case let .object(fields) = commands[index] else { return false }
                    return fields["name"] == .string(pair.old)
                }
                guard let index = found, case var .object(fields) = commands[index] else { continue }
                let argv = fields["argv"]
                fields["name"] = .string(pair.new)
                commands[index] = .object(fields)
                done.insert(index)
                written.append(pair)
                guard case var .array(marks)? = file["unconfirmedCommands"], let mark = marks.firstIndex(where: { mark in
                    guard case let .object(fields) = mark else { return false }
                    return fields["name"] == .string(pair.old) && fields["argv"] == argv
                }), case var .object(markFields) = marks[mark] else { continue }
                markFields["name"] = .string(pair.new)
                marks[mark] = .object(markFields)
                file["unconfirmedCommands"] = .array(marks)
            }
            file["customCommands"] = .array(commands)
        }
        return written
    }

    static func renameCandidates(for name: String) -> [String] {
        let name = name.lowercased()
        let letters = "bcdefghijklmnopqrstuvwxyz".map { "my" + name + String($0) }
        return (["my" + name, "myown" + name] + letters).filter { candidate in
            candidate.count <= 24 && candidate.allSatisfy { $0.isASCII && $0.isLetter }
        }
    }

    public mutating func normalizeLanguages() {
        var seenOutput = Set<OutputLanguage>()
        outputLanguages = [outputLanguage] + outputLanguages.filter { $0 != outputLanguage }
        outputLanguages = outputLanguages.filter { seenOutput.insert($0).inserted }
        var seenInput = Set<Language>()
        inputLanguages = inputLanguages.filter { seenInput.insert($0).inserted }
        if inputLanguages.isEmpty { inputLanguages = [.english] }
        inputLanguages = Array(inputLanguages.prefix(Self.maxInputLanguages))
        if inputLanguages.contains(defaultInput) {
            inputLanguages = [defaultInput] + inputLanguages.filter { $0 != defaultInput }
        } else {
            defaultInput = inputLanguages[0]
        }
    }

    public mutating func setOrder(_ languages: [OutputLanguage]) {
        guard let first = languages.first else { return }
        outputLanguages = languages
        outputLanguage = first
        normalizeLanguages()
    }

    public mutating func setOrder(_ languages: [Language]) {
        guard let first = languages.first else { return }
        inputLanguages = languages
        defaultInput = first
        normalizeLanguages()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(awsProfile, forKey: .awsProfile)
        try c.encode(region, forKey: .region)
        try c.encode(modelId, forKey: .modelId)
        try c.encode(maxTokens, forKey: .maxTokens)
        try c.encode(temperature, forKey: .temperature)
        try c.encode(timeoutSeconds, forKey: .timeoutSeconds)
        try c.encode(outputLanguage, forKey: .outputLanguage)
        try c.encode(outputLanguages, forKey: .outputLanguages)
        try c.encode(inputLanguages, forKey: .inputLanguages)
        try c.encode(improveTranslates, forKey: .improveTranslates)
        try c.encode(defaultInput, forKey: .defaultInput)
        try c.encodeIfPresent(codingLanguage, forKey: .codingLanguage)
        try encodeVoice(into: &c)
        try c.encode(jargonFile, forKey: .jargonFile)
        try c.encode(actionKey, forKey: .actionKey)
        if commandTrigger != "@" { try c.encode(commandTrigger, forKey: .commandTrigger) }
        try c.encode(uiLanguage, forKey: .uiLanguage)
        var commands = c.nestedUnkeyedContainer(forKey: .customCommands)
        for command in customCommands { try commands.encode(command) }
        for entry in refusedCustomCommands { try commands.encode(entry.json) }
        for entry in unreadCustomCommands { try commands.encode(entry) }
        try encodePresets(into: &c)
        try c.encode(extensionFolders, forKey: .extensionFolders)
        try c.encode(findRaycastScripts, forKey: .findRaycastScripts)
        try c.encode(hiddenExtensionFolders, forKey: .hiddenExtensionFolders)
        try c.encode(disabledExtensions, forKey: .disabledExtensions)
        if !hiddenFromCommandList.isEmpty { try c.encode(hiddenFromCommandList, forKey: .hiddenFromCommandList) }
        try c.encode(extensionPreferences, forKey: .extensionPreferences)
        try c.encode(agent, forKey: .agent)
        try c.encode(agentCommand, forKey: .agentCommand)
        try encodeFront(into: &c)
        try c.encode(claudeInBackground, forKey: .claudeInBackground)
        try encodeQuestions(into: &c)
        try c.encode(menuBarIcon, forKey: .menuBarIcon)
        try c.encode(fuzzyPinyin, forKey: .fuzzyPinyin)
        try c.encodeIfPresent(chineseCharacters, forKey: .chineseCharacters)
        try encodeTyping(into: &c)
        if !englishWords.isEmpty { try c.encode(englishWords, forKey: .englishWords) }
        if !addedEnglishWords.isEmpty { try c.encode(addedEnglishWords, forKey: .addedEnglishWords) }
        if !learnsEnglishWords { try c.encode(learnsEnglishWords, forKey: .learnsEnglishWords) }
        if !removedCandidates.isEmpty { try c.encode(removedCandidates, forKey: .removedCandidates) }
        try c.encode(keyboardLayouts, forKey: .keyboardLayouts)
        try c.encode(typeOut, forKey: .typeOut)
        try c.encode(typeOutRate, forKey: .typeOutRate)
        try c.encode(typeOutVaries, forKey: .typeOutVaries)
        try c.encode(typeOutMistakes, forKey: .typeOutMistakes)
        try encodePanel(into: &c)
        if switchKey != .shift { try c.encode(switchKey, forKey: .switchKey) }
        try c.encode(checkForUpdates, forKey: .checkForUpdates)
        if !notifiesUpdates { try c.encode(notifiesUpdates, forKey: .notifiesUpdates) }
        if !sendsInstallID { try c.encode(sendsInstallID, forKey: .sendsInstallID) }
        try c.encode(useSelection, forKey: .useSelection)
        let profiles = appProfiles.filter { !$0.value.isEmpty }
        if !profiles.isEmpty { try c.encode(profiles, forKey: .appProfiles) }
        try c.encode(redaction, forKey: .redaction)
        if autocomplete { try c.encode(autocomplete, forKey: .autocomplete) }
        if !extensionSources.isEmpty { try c.encode(extensionSources, forKey: .extensionSources) }
        if iCloudSync != ICloudSyncSettings() { try c.encode(iCloudSync, forKey: .iCloudSync) }
        if notes != NoteSettings() { try c.encode(notes, forKey: .notes) }
        try c.encodeIfPresent(suggestions, forKey: .suggestions)
        if !completionSources.isEmpty { try c.encode(completionSources, forKey: .completionSources) }
        if !completionSourcesOff.isEmpty { try c.encode(completionSourcesOff, forKey: .completionSourcesOff) }
        if !pluginsSeen.isEmpty { try c.encode(pluginsSeen, forKey: .pluginsSeen) }
        if !pluginPreferences.isEmpty { try c.encode(pluginPreferences, forKey: .pluginPreferences) }
        if !unconfirmedCommands.isEmpty { try c.encode(unconfirmedCommands, forKey: .unconfirmedCommands) }
        try c.encodeIfPresent(suggestionsInsert?.rawValue, forKey: .suggestionsInsert)
        try c.encodeIfPresent(clipboardHistory, forKey: .clipboardHistory)
        try c.encodeIfPresent(clipboardHistoryLimit, forKey: .clipboardHistoryLimit)
        try c.encode(provider, forKey: .provider)
        try c.encode(anthropic, forKey: .anthropic)
        try c.encode(gemini, forKey: .gemini)
        try c.encode(openai, forKey: .openai)
    }

    public static var fresh: Config {
        fresh(preferring: Platform.current.userLanguages.preferred)
    }

    public static func fresh(preferring languages: [String]) -> Config {
        var config = Config.default.hidingSensitiveInformation
        if HostedService.isConfigured { config.provider = .hosted }
        if let language = OutputLanguage.preferred(from: languages) { config.setOrder([language]) }
        return config
    }

    public static var defaultURL: URL { selfTestURL ?? userURL }

    public static var userURL: URL {
        CorePaths.configDir.appendingPathComponent("config.json")
    }

    nonisolated(unsafe) public static var selfTestURL: URL?

    public func write(readFrom source: SystemFileOps.LinkTarget? = nil, to url: URL = defaultURL) throws {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try SystemFileOps.createPrivateFolder(at: url.deletingLastPathComponent())
        try SystemFileOps.writeFollowingLinks(encoder.encode(self), to: url, readFrom: source)
        QuestionsSwitchOff.configSaved(url, remember: rememberQuestions)
    }

    @discardableResult
    public func writeIfMissing(to url: URL = defaultURL) throws -> Bool {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }
        guard !FileManager.default.fileExists(atPath: url.path) else { return false }
        try write(to: url)
        return true
    }

    @discardableResult
    public static func change(at url: URL = defaultURL, _ change: (inout Config) throws -> Void) throws -> Config {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }
        let (old, read) = try loadFollowingLinks(url)
        var new = old
        try change(&new)
        try AIConfig.writing(new, from: old, keys: AIConfig.changedKeys(old, new), at: url, readFrom: read)
        return new
    }
}

public enum SwitchKey: String, Codable, CaseIterable, Sendable {
    case shift
    case capsLock
}

public enum ConfigError: Error, LocalizedError, Equatable {
    case malformed(path: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case let .malformed(path, detail):
            return "配置文件格式错误（\(path)）：\(detail)"
        }
    }
}

extension Optional where Wrapped == String {
    public static var chinese: String? { "zh" }
    public static var english: String? { "en" }
}

extension Config {
    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "config")

    static let oldDefaultMaxTokens = 1000
}

extension CustomCommand {
    public struct Refused: Hashable, Sendable {
        public var json: AIConfig.JSONValue
        public var reason: Reason

        public enum Reason: Hashable, Sendable, CustomStringConvertible {
            case wrongKind(field: String, ValueKind)
            case missing(field: String)
            case unreadable

            public var description: String {
                switch self {
                case let .wrongKind(field, kind): return "\(field): not \(kind)"
                case let .missing(field): return "\(field): missing"
                case .unreadable: return "not a command"
                }
            }
        }

        public enum ValueKind: Hashable, Sendable {
            case text, number, wholeNumber, trueOrFalse
            case list

            func fits(_ value: AIConfig.JSONValue) -> Bool {
                switch (self, value) {
                case (.text, .string), (.number, .number), (.trueOrFalse, .bool), (.list, .array): return true
                case let (.wholeNumber, .number(number)): return Int(exactly: number) != nil
                default: return false
                }
            }
        }

        static let fields: [(name: String, kind: ValueKind)] = [
            ("name", .text), ("type", .text), ("summary", .text), ("prompt", .text), ("argv", .list), ("stdin", .text),
            ("ascii", .trueOrFalse), ("timeoutSeconds", .number), ("icon", .text), ("color", .text), ("url", .text),
            ("text", .text), ("prefix", .text), ("minChars", .wholeNumber), ("compare", .text), ("refresh", .text),
            ("query", .trueOrFalse), ("queryMinChars", .wholeNumber),
        ]

        init(_ json: AIConfig.JSONValue) {
            self.json = json
            reason = Self.reason(json)
        }

        public static let itemPrefix = "refused:"

        public var name: String? {
            guard case let .object(fields) = json, case let .string(name)? = fields["name"] else { return nil }
            return name
        }

        static func reason(_ json: AIConfig.JSONValue) -> Reason {
            guard case let .object(values) = json else { return .unreadable }
            for (field, kind) in fields {
                guard let value = values[field], value != .null else {
                    if field == "name" || field == "type" { return .missing(field: field) }
                    continue
                }
                guard kind.fits(value) else { return .wrongKind(field: field, kind) }
                if case let .array(items) = value, let index = items.firstIndex(where: { !ValueKind.text.fits($0) }) {
                    return .wrongKind(field: "\(field)[\(index)]", .text)
                }
            }
            return .unreadable
        }
    }
}
