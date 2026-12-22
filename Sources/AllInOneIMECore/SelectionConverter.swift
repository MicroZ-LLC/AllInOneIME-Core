import Foundation

public final class SelectionConverter {
    public init(makeEngine: @escaping () -> PinyinEngine?, isValid: @escaping (PinyinEngine) -> Bool = { _ in true },
                dictionary: @escaping () -> EnglishDictionary? = { nil }) {}

    public func chinese(for selected: String, config: Config) -> String? { nil }
}
