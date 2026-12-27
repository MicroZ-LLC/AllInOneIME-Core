import Foundation

public enum PresetCommand: String, CaseIterable, Codable, Sendable {
    case improve, translate

    public var defaultName: String { rawValue }

    public var other: PresetCommand { self == .improve ? .translate : .improve }

    public func defaultSummary(language: String, config: Config) -> String {
        let t = InterfaceWords(language: language)
        switch self {
        case .improve:
            return t.tr("润色：同一种语言的几种说法", "Polish: a few ways to say it in the same language")
        case .translate:
            let names = config.outputLanguages.map { $0.name(in: language) }
            guard !names.isEmpty else { return t.tr("翻译成你加的语言", "Translate into your languages") }
            return t.tr("翻译成：\(names.joined(separator: "、"))", "Translate into: \(names.joined(separator: ", "))")
        }
    }

    public func defaultPrompt(language: String) -> String {
        let t = InterfaceWords(language: language)
        switch self {
        case .improve:
            return Self.improvePrompt(
                versions: [
                    t.tr("自然、通顺", "Natural and fluent"), t.tr("更正式", "More formal"),
                    t.tr("更简短", "Shorter"),
                ], language: language)
        case .translate:
            return t.tr(
                "把文字翻译成目标语言，像说这种语言的人自然会说的那样；意思不变，名字、数字、链接和代码保持原样。",
                "Translate the text into the target languages, the way a native speaker would naturally say it; "
                    + "keep the meaning, and keep names, numbers, links and code as they are.")
        }
    }

    static func improvePrompt(versions: [String], language: String) -> String {
        let t = InterfaceWords(language: language)
        let first = t.tr(
            "把文字润色：保持原来的语言和意思，不翻译，不加原文没有的事实。",
            "Polish the text: keep its language and meaning, don't translate it, and add no facts it doesn't have.")
        guard !versions.isEmpty else { return first + "\n" + t.tr("给 3 种说法。", "Give 3 versions.") }
        let lines = versions.enumerated().map { "\($0.offset + 1). \($0.element)" }
        return ([first, t.tr("给 \(versions.count) 种说法：", "Give \(versions.count) versions:")] + lines).joined(separator: "\n")
    }
}

public struct PresetOverride: Codable, Equatable, Sendable {
    public var name: String?
    public var summary: String?
    public var prompt: String?
    public var deleted: Bool?
    public var other: [String: AIConfig.JSONValue] = [:]

    public init(name: String? = nil, summary: String? = nil, prompt: String? = nil, deleted: Bool? = nil) {
        self.name = name
        self.summary = summary
        self.prompt = prompt
        self.deleted = deleted
    }

    static let fields: Set<String> = ["name", "summary", "prompt", "deleted"]

    private struct Field: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        name = (try? c.decodeIfPresent(String.self, forKey: Field(stringValue: "name"))) ?? nil
        summary = (try? c.decodeIfPresent(String.self, forKey: Field(stringValue: "summary"))) ?? nil
        prompt = (try? c.decodeIfPresent(String.self, forKey: Field(stringValue: "prompt"))) ?? nil
        deleted = (try? c.decodeIfPresent(Bool.self, forKey: Field(stringValue: "deleted"))) ?? nil
        for key in c.allKeys where !Self.fields.contains(key.stringValue) {
            if let value = try? c.decode(AIConfig.JSONValue.self, forKey: key) { other[key.stringValue] = value }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Field.self)
        for (key, value) in other where !Self.fields.contains(key) { try c.encode(value, forKey: Field(stringValue: key)) }
        try c.encodeIfPresent(name, forKey: Field(stringValue: "name"))
        try c.encodeIfPresent(summary, forKey: Field(stringValue: "summary"))
        try c.encodeIfPresent(prompt, forKey: Field(stringValue: "prompt"))
        try c.encodeIfPresent(deleted, forKey: Field(stringValue: "deleted"))
    }

    public var isEmpty: Bool { self == PresetOverride() }

    public var isDefault: Bool { name == nil && summary == nil && prompt == nil && deleted == nil }
}

public struct ResolvedPreset: Equatable, Sendable {
    public var preset: PresetCommand
    public var name: String
    public var summary: String
    public var prompt: String
    public var deleted: Bool
    public var edited: Bool
}

extension Config {
    public func preset(_ preset: PresetCommand, language: String = UIText.language, plugins: [String] = []) -> ResolvedPreset {
        let entry = presetCommands[preset.rawValue] ?? PresetOverride()
        let summary = entry.summary.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let prompt = entry.prompt.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let migrated = preset == .improve ? migratedImprovePrompt(language: language) : nil
        return ResolvedPreset(
            preset: preset, name: presetName(preset, plugins: plugins),
            summary: summary ?? preset.defaultSummary(language: language, config: self),
            prompt: prompt ?? migrated ?? preset.defaultPrompt(language: language), deleted: entry.deleted == true,
            edited: !entry.isDefault || migrated != nil)
    }

    public func presetName(_ preset: PresetCommand, plugins: [String] = []) -> String {
        preset.name(in: presetCommands, custom: customCommands.map(\.name), plugins: plugins, absent: absentAddons)
    }

    public func offeredPresetName(_ preset: PresetCommand, plugins: [String] = []) -> String? {
        presetCommands[preset.rawValue]?.deleted == true ? nil : presetName(preset, plugins: plugins)
    }

    public func migratedImprovePrompt(language: String = UIText.language) -> String? {
        guard rewriteStyles != RewriteStyle.defaultNames else { return nil }
        let t = InterfaceWords(language: language)
        let lines = RewriteStyle.resolve(rewriteStyles).map { $0.name(in: language) + t.tr("：", ": ") + $0.summary(in: language) }
        return PresetCommand.improvePrompt(versions: lines, language: language)
    }

    public var improveAsksForJargon: Bool {
        let prompt = preset(.improve, language: AICommand.promptLanguage).prompt
        return RewriteStyle.jargonNames.contains { prompt.range(of: $0, options: .caseInsensitive) != nil }
    }
}
