import Foundation
@testable import AllInOneIMECore

/// The repository's String Catalog (Resources/Localizable.xcstrings) as translations for chosen texts only, installed in
/// the process's `InterfaceText.lookup` as a shell installs its own (`UIText.useCatalog`, `InterfaceText.tableLookup`).
///
/// The core's tests have no translations installed: every language but Simplified Chinese shows English, and many tests
/// rely on that. `InterfaceText.lookup` is one for the whole process, and the tests run in parallel, so a test that needs
/// a real translation names the catalog keys (and languages) it wants served (`serve`): those come from the catalog,
/// everything else from the lookup that was there before (none in the tests). Installed once; rules only ever add keys,
/// which no other test reads in those languages.
enum CatalogLookupForTests {
    static let core = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    /// Every language's table of the repository's catalog (catalog key → translated format).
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

    /// From now on, the catalog's translation of each key in `keys`, in `languages`, through `InterfaceText.lookup`.
    static func serve(_ keys: Set<String>, in languages: Set<String>) {
        rules.withLock { $0.append { key, language in keys.contains(key) && languages.contains(language) } }
        _ = installed
    }
}
