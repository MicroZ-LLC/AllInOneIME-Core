import Foundation

extension Config {
    public var cloudAutocompleteAllowed: Bool {
        cloudAutocompleteMac != nil && cloudAutocompleteMac == Platform.current.machineID
    }

    var autocompleteAgreed: Bool { autocomplete && (provider != .hosted || cloudAutocompleteAllowed) }

    public mutating func turnAutocomplete(_ on: Bool) {
        autocomplete = on
        cloudAutocompleteMac = on && provider == .hosted ? Platform.current.machineID : nil
    }

    func keepingCloudAutocomplete(from old: Config) -> Config {
        guard provider != old.provider else { return self }
        var config = self
        config.cloudAutocompleteMac = nil
        return config
    }

    public func autocompleteConfig(ready: (Provider) -> Bool, apple: @autoclosure () -> AppleModelAvailability) -> Config? {
        provider == .hosted ? self : fastConfig(ready: ready, apple: apple())
    }

    public func autocompleteConfig(_ facts: AIFacts) -> Config? {
        autocompleteConfig(ready: { facts.isReady($0, config: self) }, apple: facts.apple)
    }

    static func decodeAutocomplete(_ c: KeyedDecodingContainer<CodingKeys>, default d: Config) -> (Bool, String?) {
        ((try? c.decodeIfPresent(Bool.self, forKey: .autocomplete)).flatMap { $0 } ?? d.autocomplete,
         (try? c.decodeIfPresent(String.self, forKey: .cloudAutocompleteMac)).flatMap { $0 })
    }

    func encodeAutocomplete(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        if autocomplete { try c.encode(autocomplete, forKey: .autocomplete) }
        try c.encodeIfPresent(cloudAutocompleteMac, forKey: .cloudAutocompleteMac)
    }
}
