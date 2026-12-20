import AllInOneIMECore
import Foundation
import Testing

public enum StringCatalogCheck {
    public static let languages = ["de", "es", "fr", "ja", "ko", "pt-BR", "zh-Hant"]

    static func entries(_ url: URL, sourceLocation: SourceLocation) throws -> [String: [String: Any]] {
        let data = try Data(contentsOf: url)
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any], sourceLocation: sourceLocation)
        return try #require(catalog["strings"] as? [String: [String: Any]], sourceLocation: sourceLocation)
    }

    static func unit(_ entry: [String: Any], _ language: String) -> (value: String, state: String?)? {
        let localization = (entry["localizations"] as? [String: Any])?[language] as? [String: Any]
        guard let unit = localization?["stringUnit"] as? [String: Any], let value = unit["value"] as? String else { return nil }
        return (value, unit["state"] as? String)
    }

    public static func everyKeyTranslated(_ url: URL, languages: [String] = languages,
                                          sourceLocation: SourceLocation = #_sourceLocation) throws {
        let strings = try entries(url, sourceLocation: sourceLocation)
        let inUse = strings.filter { $0.value["extractionState"] as? String != "stale" }
        #expect(!inUse.isEmpty, sourceLocation: sourceLocation)
        for language in languages {
            let missing = inUse.filter { entry in
                guard let unit = unit(entry.value, language) else { return true }
                return unit.value.isEmpty || unit.state != "translated"
            }.keys.sorted()
            #expect(missing.isEmpty, "\(language): \(missing.count) keys without a translation: \(missing.prefix(5))",
                    sourceLocation: sourceLocation)
        }
    }

    public static func frenchSpacing(_ url: URL, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let strings = try entries(url, sourceLocation: sourceLocation)
        let plain = strings.compactMap { key, entry -> String? in
            guard let value = unit(entry, "fr")?.value, value.range(of: " [:;?!]", options: .regularExpression) != nil else { return nil }
            return key
        }.sorted()
        #expect(plain.isEmpty, "fr: \(plain.count) with a plain space before : ; ? or !: \(plain.prefix(5))", sourceLocation: sourceLocation)
    }

    public static func arguments(_ format: String) -> [Int: Int]? {
        var arguments: [Int: Int] = [:]
        var sequential = 0
        var rest = Substring(format)
        while let percent = rest.firstIndex(of: "%") {
            rest = rest[rest.index(after: percent)...]
            if rest.hasPrefix("%") { rest = rest.dropFirst(); continue }
            if rest.hasPrefix("@") {
                arguments[sequential, default: 0] += 1
                sequential += 1
                rest = rest.dropFirst()
                continue
            }
            let digits = rest.prefix(while: \.isASCII).prefix(while: \.isNumber)
            guard !digits.isEmpty, let position = Int(digits), position > 0,
                  rest.dropFirst(digits.count).hasPrefix("$@") else { return nil }
            arguments[position - 1, default: 0] += 1
            rest = rest.dropFirst(digits.count + 2)
        }
        return arguments
    }

    public static func placeholdersMatch(_ url: URL, sourceLocation: SourceLocation = #_sourceLocation) throws {
        for (key, entry) in try entries(url, sourceLocation: sourceLocation) {
            let english = unit(entry, "en")?.value ?? key
            let expected = arguments(english)
            #expect(expected != nil, "\(key)", sourceLocation: sourceLocation)
            for language in ((entry["localizations"] as? [String: Any]) ?? [:]).keys where language != "en" {
                guard let translation = unit(entry, language)?.value else { continue }
                #expect(arguments(translation) == expected, "\(language): \(key) → \(translation)", sourceLocation: sourceLocation)
            }
        }
    }

    public static func translationsFit(_ url: URL, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let data = try Data(contentsOf: url)
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any], sourceLocation: sourceLocation)
        #expect(catalog["sourceLanguage"] as? String == "en", sourceLocation: sourceLocation)
        let strings = try #require(catalog["strings"] as? [String: [String: Any]], sourceLocation: sourceLocation)
        #expect(!strings.isEmpty, sourceLocation: sourceLocation)
        for (key, entry) in strings {
            let localizations = entry["localizations"] as? [String: [String: Any]] ?? [:]
            func value(_ language: String) -> String? {
                (localizations[language]?["stringUnit"] as? [String: Any])?["value"] as? String
            }
            let english = value("en") ?? key
            let count = english.components(separatedBy: "%@").count - 1
            #expect(InterfaceText.fill(english, Array(repeating: "x", count: count)) != nil, "\(key)", sourceLocation: sourceLocation)
            for language in localizations.keys where language != "en" {
                guard let translation = value(language) else { continue }
                #expect(InterfaceText.fill(translation, Array(repeating: "x", count: count)) != nil, "\(language): \(key)",
                        sourceLocation: sourceLocation)
            }
        }
    }
}
