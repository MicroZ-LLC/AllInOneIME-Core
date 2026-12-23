import Foundation

public struct PluginSample: Codable, Equatable, Hashable, Sendable {
    public var typed: String
    public var result: String?

    public init(typed: String, result: String? = nil) {
        self.typed = typed
        self.result = result
    }
}

public enum PluginCategory: String, CaseIterable, Codable, Sendable {
    case calculate, lookup, text, developer, post
}

struct PluginSampleSet: Equatable, Hashable, Sendable {
    static let mostSamples = 3
    static let longestPart = 100

    var en: [PluginSample]
    var zh: [PluginSample]

    init?(_ value: AIConfig.JSONValue?, isLink: Bool) {
        guard case let .object(languages)? = value else { return nil }
        en = Self.read(languages["en"], isLink: isLink)
        zh = Self.read(languages["zh"], isLink: isLink)
        if en.isEmpty && zh.isEmpty { return nil }
    }

    func samples(chinese: Bool) -> [PluginSample] { chinese && !zh.isEmpty ? zh : en }

    private static func read(_ value: AIConfig.JSONValue?, isLink: Bool) -> [PluginSample] {
        guard case let .array(pairs)? = value else { return [] }
        return Array(pairs.compactMap { sample($0, isLink: isLink) }.prefix(mostSamples))
    }

    private static func sample(_ value: AIConfig.JSONValue, isLink: Bool) -> PluginSample? {
        guard case let .array(values) = value, (1...2).contains(values.count) else { return nil }
        let parts = values.compactMap { value -> String? in
            guard case let .string(part) = value, !part.isEmpty, part.count <= longestPart else { return nil }
            return part
        }
        guard parts.count == values.count else { return nil }
        if isLink { return PluginSample(typed: parts[0]) }
        return parts.count == 2 ? PluginSample(typed: parts[0], result: parts[1]) : nil
    }

    var json: AIConfig.JSONValue {
        func list(_ samples: [PluginSample]) -> AIConfig.JSONValue {
            .array(samples.map { .array(([$0.typed] + ($0.result.map { [$0] } ?? [])).map { .string($0) }) })
        }
        var languages: [String: AIConfig.JSONValue] = [:]
        if !en.isEmpty { languages["en"] = list(en) }
        if !zh.isEmpty { languages["zh"] = list(zh) }
        return .object(languages)
    }
}

extension PluginManifest {
    public func samples(chinese: Bool) -> [PluginSample] { sampleSet?.samples(chinese: chinese) ?? [] }
}

extension PluginIndex.Entry {
    public func samples(chinese: Bool) -> [PluginSample] { sampleSet?.samples(chinese: chinese) ?? [] }

    var destinationHosts: [String] {
        type == PluginManifest.PluginType.link.rawValue ? LinkTemplate.host(url).map { [$0] } ?? [] : hosts
    }
}

extension KeyedDecodingContainer {
    func pluginCategory(forKey key: Key) -> PluginCategory? {
        (try? decode(String.self, forKey: key)).flatMap(PluginCategory.init(rawValue:))
    }

    func pluginSamples(forKey key: Key, isLink: Bool) -> PluginSampleSet? {
        PluginSampleSet(try? decode(AIConfig.JSONValue.self, forKey: key), isLink: isLink)
    }
}
