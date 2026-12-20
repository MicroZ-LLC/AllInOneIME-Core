import Foundation
import AllInOneIMECore

public enum HostScenarioSettings {
    public static func config(startingIn language: Language, set settings: [(key: String, value: String)] = []) throws -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = language
        config.autocomplete = true
        config.provider = .apple
        for (key, value) in settings { config = try applying(key, value, to: config) }
        return config
    }

    public static func applying(_ key: String, _ written: String, to config: Config) throws -> Config {
        guard Config.allKeys.contains(key) else {
            throw HostSettingError("no config key \(key)")
        }
        let value = (try? JSONSerialization.jsonObject(with: Data(written.utf8), options: .fragmentsAllowed)) ?? written
        guard var file = try JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any] else {
            throw HostSettingError("the config doesn't encode as an object")
        }
        file[key] = value
        let changed = try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: file))
        guard took(key, value, written, in: changed) else { throw HostSettingError("\(key) doesn't take \(written)") }
        return changed
    }

    private static func took(_ key: String, _ value: Any, _ written: String, in config: Config) -> Bool {
        guard let file = (try? JSONEncoder().encode(config)).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any]
        else { return false }
        if let stored = file[key] { return sameJSON(stored, value) }
        guard let held = Mirror(reflecting: config).children.first(where: { $0.label == key })?.value else { return false }
        let name = (held as? any RawRepresentable).map { "\($0.rawValue)" } ?? "\(held)"
        return name == written
    }

    private static func sameJSON(_ a: Any, _ b: Any) -> Bool {
        func data(_ value: Any) -> Data? {
            try? JSONSerialization.data(withJSONObject: [value], options: [.sortedKeys, .fragmentsAllowed])
        }
        guard let left = data(a), let right = data(b) else { return false }
        return left == right
    }

    public struct SilentModel: AppleModelBackend {
        public init() {}

        public var availability: AppleModelAvailability { .available }
        public var contextSize: Int { 4096 }
        public var supportedLanguages: Set<String> { ["en", "zh"] }

        public func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            AsyncThrowingStream { $0.finish() }
        }
    }
}

public struct HostSettingError: Error, CustomStringConvertible, Equatable {
    public var description: String

    public init(_ description: String) { self.description = description }
}
