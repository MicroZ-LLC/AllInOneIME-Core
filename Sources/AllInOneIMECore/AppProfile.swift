import Foundation

public struct AppProfile: Codable, Equatable, Sendable {
    public var startingInput: Input?
    public var inputLanguage: Language? {
        get { startingInput?.language }
        set { startingInput = newValue.map(Input.language) }
    }
    public var rewriteStyles: [String]?
    public var typeOut: Bool?
    public var noAI: Bool?
    public var translateAlways: Bool?
    public var autocomplete: Bool?
    public var suggestions: Bool?
    public var suggestionsInsert: SuggestionsInsert?

    public init(
        inputLanguage: Language? = nil, rewriteStyles: [String]? = nil, typeOut: Bool? = nil, noAI: Bool? = nil,
        translateAlways: Bool? = nil, autocomplete: Bool? = nil, suggestions: Bool? = nil,
        suggestionsInsert: SuggestionsInsert? = nil
    ) {
        self.startingInput = inputLanguage.map(Input.language)
        self.rewriteStyles = rewriteStyles
        self.typeOut = typeOut
        self.noAI = noAI
        self.translateAlways = translateAlways
        self.autocomplete = autocomplete
        self.suggestions = suggestions
        self.suggestionsInsert = suggestionsInsert
    }

    public var isEmpty: Bool {
        startingInput == nil && rewriteStyles == nil && typeOut == nil && noAI != true && translateAlways != true && autocomplete == nil
            && suggestions == nil && suggestionsInsert == nil
    }

    private enum CodingKeys: String, CodingKey {
        case inputLanguage, rewriteStyles, typeOut, noAI, translateAlways, autocomplete, suggestions, suggestionsInsert
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startingInput = (try? c.decodeIfPresent(String.self, forKey: .inputLanguage)).flatMap { $0 }.flatMap(Input.init(rawValue:))
        rewriteStyles = (try? c.decodeIfPresent([String].self, forKey: .rewriteStyles)).flatMap { $0 }
        typeOut = (try? c.decodeIfPresent(Bool.self, forKey: .typeOut)).flatMap { $0 }
        noAI = (try? c.decodeIfPresent(Bool.self, forKey: .noAI)).flatMap { $0 }
        translateAlways = (try? c.decodeIfPresent(Bool.self, forKey: .translateAlways)).flatMap { $0 }
        autocomplete = (try? c.decodeIfPresent(Bool.self, forKey: .autocomplete)).flatMap { $0 }
        suggestions = (try? c.decodeIfPresent(Bool.self, forKey: .suggestions)).flatMap { $0 }
        suggestionsInsert = (try? c.decodeIfPresent(String.self, forKey: .suggestionsInsert)).flatMap { $0 }.flatMap(
            SuggestionsInsert.init(rawValue:))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(startingInput?.rawValue, forKey: .inputLanguage)
        try c.encodeIfPresent(rewriteStyles, forKey: .rewriteStyles)
        try c.encodeIfPresent(typeOut, forKey: .typeOut)
        try c.encodeIfPresent(noAI, forKey: .noAI)
        try c.encodeIfPresent(translateAlways, forKey: .translateAlways)
        try c.encodeIfPresent(autocomplete, forKey: .autocomplete)
        try c.encodeIfPresent(suggestions, forKey: .suggestions)
        try c.encodeIfPresent(suggestionsInsert?.rawValue, forKey: .suggestionsInsert)
    }

    static func decodeAll<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, forKey key: Key) -> [String: AppProfile] {
        guard let entries = (try? c.decodeIfPresent([String: Lenient].self, forKey: key)).flatMap({ $0 }) else { return [:] }
        var profiles: [String: AppProfile] = [:]
        for (app, entry) in entries {
            guard let profile = entry.profile, isBundleID(app) else { continue }
            profiles[app] = profile
        }
        let spellings = Dictionary(grouping: profiles.keys, by: { $0.lowercased() })
        let kept = Set(spellings.values.compactMap { winner(of: $0, in: profiles) })
        return profiles.filter { kept.contains($0.key) }
    }

    static func preferredKey(for app: String, in profiles: [String: AppProfile]) -> String? {
        winner(of: profiles.keys.filter { $0.caseInsensitiveCompare(app) == .orderedSame }, in: profiles)
    }

    private static func winner(of keys: [String], in profiles: [String: AppProfile]) -> String? {
        let sorted = keys.sorted()
        return sorted.first { profiles[$0]?.isEmpty == false } ?? sorted.first
    }

    public static func isBundleID(_ id: String) -> Bool {
        !id.isEmpty && !id.contains(where: { $0.isWhitespace || $0.isNewline })
    }

    private struct Lenient: Decodable {
        let profile: AppProfile?
        init(from decoder: Decoder) throws { profile = try? AppProfile(from: decoder) }
    }

    public enum Refusal: Error, LocalizedError, Equatable {
        case noAI

        public var errorDescription: String? { "AI is off in this app (per-app settings)" }
    }
}

extension Config {
    public func profile(for app: String?) -> AppProfile? {
        profileKey(for: app).flatMap { appProfiles[$0] }
    }

    public func translatesAlways(in app: String?) -> Bool {
        translateAsYouType && profile(for: app)?.translateAlways == true
    }

    public func profileKey(for app: String?) -> String? {
        guard let app, !app.isEmpty else { return nil }
        return AppProfile.preferredKey(for: app, in: appProfiles)
    }

    public mutating func changeProfile(for app: String, dropsEmpty: Bool = false, _ change: (inout AppProfile) -> Void) {
        let key = profileKey(for: app) ?? app
        var profile = appProfiles[key] ?? AppProfile()
        change(&profile)
        removeProfile(for: app)
        if !(dropsEmpty && profile.isEmpty) { appProfiles[key] = profile }
    }

    public mutating func removeProfile(for app: String) {
        for key in appProfiles.keys where key.caseInsensitiveCompare(app) == .orderedSame { appProfiles[key] = nil }
    }

    public func applying(app: String?) -> Config {
        guard let profile = profile(for: app) else { return self }
        var config = self
        if let typeOut = profile.typeOut { config.typeOut = typeOut }
        return config
    }

    public func startingInput(in app: String?, among usable: [Language]) -> Language {
        if let own = profile(for: app)?.inputLanguage, usable.contains(own) { return own }
        if let app, Self.chineseApps.contains(app.lowercased()), usable.contains(.chinese) { return .chinese }
        return usable.contains(defaultInput) ? defaultInput : usable.first ?? defaultInput
    }

    static let chineseApps: Set<String> = ["com.tencent.xinwechat", "win:weixin.exe", "win:wechat.exe"]

    public func startingInput(in app: String?, among usable: [Language], code: Bool) -> Input {
        if code, profile(for: app)?.startingInput == .code { return .code }
        return .language(startingInput(in: app, among: usable))
    }

    public func allowsAI(in app: String?) -> Bool { profile(for: app)?.noAI != true }
}

extension Command {
    public var usesAI: Bool { kind == .convert || kind == .generate || self == .agent }
}

extension AppProfile {
    public enum PreviousField: String, CaseIterable, Sendable {
        case startingInput, translateAlways, autocomplete, typeOut
    }

    public var previousFields: [PreviousField] {
        PreviousField.allCases.filter { field in
            switch field {
            case .startingInput: return startingInput != nil
            case .translateAlways: return translateAlways == true
            case .autocomplete: return autocomplete != nil
            case .typeOut: return typeOut != nil
            }
        }
    }

    public var withoutPreviousFields: AppProfile {
        AppProfile(noAI: noAI, suggestions: suggestions, suggestionsInsert: suggestionsInsert)
    }
}

public struct PreviousAppSettings: Equatable, Sendable {
    public var app: String
    public var fields: [AppProfile.PreviousField]
    public var text: String

    public init(app: String, fields: [AppProfile.PreviousField], text: String) {
        self.app = app
        self.fields = fields
        self.text = text
    }
}

extension Config {
    public func previousAppSettings(appName: (String) -> String?) -> [PreviousAppSettings] {
        func name(_ app: String) -> String { appName(app) ?? SettingsSchema.appName(app) }
        return appProfiles.compactMap { app, profile -> PreviousAppSettings? in
            let fields = profile.previousFields
            guard !fields.isEmpty else { return nil }
            let said = fields.map { previousText($0, of: profile) }.joined(separator: tr("、", ", "))
            return PreviousAppSettings(app: app, fields: fields, text: name(app) + tr("：", ": ") + said)
        }
        .sorted { name($0.app).localizedCaseInsensitiveCompare(name($1.app)) == .orderedAscending }
    }

    public mutating func removePreviousAppSettings(for app: String) {
        guard profile(for: app)?.previousFields.isEmpty == false else { return }
        changeProfile(for: app, dropsEmpty: true) { $0 = $0.withoutPreviousFields }
    }

    private func previousText(_ field: AppProfile.PreviousField, of profile: AppProfile) -> String {
        switch field {
        case .startingInput:
            guard let input = profile.startingInput else { return "" }
            let name = SessionText.inputName(
                input, language: UIText.language, coding: codingLanguage.map { CodingLanguagePack.title(of: $0) },
                chinese: typedChinese)
            return tr("用\(name)开始", "starts in \(name)")
        case .translateAlways:
            return tr("总是边打边译", "Always Translate as You Type")
        case .autocomplete:
            return profile.autocomplete == true ? tr("总是续写", "Autocomplete always on") : tr("从不续写", "Autocomplete always off")
        case .typeOut:
            return profile.typeOut == true ? tr("逐字上屏", "results typed out") : tr("不逐字上屏", "results not typed out")
        }
    }
}
