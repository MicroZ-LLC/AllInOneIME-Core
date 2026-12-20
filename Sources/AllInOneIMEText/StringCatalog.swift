import Foundation

public enum StringCatalog {
    public static func table(_ language: String, from data: Data) throws -> [String: String] {
        try tables(from: data)[language] ?? [:]
    }

    public static func tables(from data: Data) throws -> [String: [String: String]] {
        let catalog = try JSONDecoder().decode(Catalog.self, from: data)
        var tables: [String: [String: String]] = [:]
        for (key, entry) in catalog.strings {
            for (language, localization) in entry.localizations ?? [:] {
                guard let value = localization.stringUnit?.value, !value.isEmpty else { continue }
                tables[language, default: [:]][key] = value
            }
        }
        return tables
    }

    public static func languages(in data: Data) throws -> [String] {
        try tables(from: data).keys.sorted()
    }

    private struct Catalog: Decodable {
        var strings: [String: Entry]
    }

    private struct Entry: Decodable {
        var localizations: [String: Localization]?
    }

    private struct Localization: Decodable {
        var stringUnit: StringUnit?
    }

    private struct StringUnit: Decodable {
        var value: String?
    }
}
