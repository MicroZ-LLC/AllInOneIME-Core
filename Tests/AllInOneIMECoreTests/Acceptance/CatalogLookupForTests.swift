import Foundation
@testable import AllInOneIMECore

enum CatalogLookupForTests {
    static let core = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static let tables: [String: [String: String]] = {
        guard let data = try? Data(contentsOf: core.appendingPathComponent("Resources/Localizable.xcstrings")) else { return [:] }
        return (try? StringCatalog.tables(from: data)) ?? [:]
    }()

    typealias Rule = @Sendable (_ key: String, _ language: String) -> Bool

    private static let rules = Locked<[Rule]>(initialState: [])

    private static let installed: Bool = {
        let previous = InterfaceText.lookup
        let tables = Self.tables
        InterfaceText.lookup = { key, language in
            let served = rules.withLock { rules in rules.contains { $0(key, language) } }
            if served, let translation = tables[language]?[key] { return translation }
            return previous(key, language)
        }
        return true
    }()

    static func serve(_ keys: Set<String>, in languages: Set<String>) {
        rules.withLock { $0.append { key, language in keys.contains(key) && languages.contains(language) } }
        _ = installed
    }
}
