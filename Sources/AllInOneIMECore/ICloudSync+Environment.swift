import Foundation

extension ICloudSync {
    public struct Environment: Sendable {
        public var keySource: @Sendable (Provider) -> APIKeys.Source
        public var savedHost: @Sendable (Provider) -> String?
        public var awsProfiles: (@Sendable () -> [String])?
        public var offeredProviders: [Provider]
        public var interfaceLanguages: [String]

        public init(
            hasKey: @escaping @Sendable (Provider) -> Bool = { _ in true },
            keySource: (@Sendable (Provider) -> APIKeys.Source)? = nil,
            savedHost: @escaping @Sendable (Provider) -> String? = { _ in nil },
            awsProfiles: (@Sendable () -> [String])? = nil,
            offeredProviders: [Provider] = Provider.allCases, interfaceLanguages: [String] = InterfaceLanguage.builtIn
        ) {
            self.keySource = keySource ?? { hasKey($0) ? .keychain : .none }
            self.savedHost = savedHost
            self.awsProfiles = awsProfiles
            self.offeredProviders = offeredProviders
            self.interfaceLanguages = interfaceLanguages
        }

        func keySent(by provider: Provider, in config: Config) -> APIKeys.Source {
            keySource(provider).sent(
                by: provider, to: HTTPProviders.host(of: config.settings(for: provider)), savedFor: savedHost(provider))
        }
    }
}
