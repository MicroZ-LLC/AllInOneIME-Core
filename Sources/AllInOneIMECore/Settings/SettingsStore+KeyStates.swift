import Foundation

extension SettingsStore {
    public static func keyStates(
        _ providers: [Provider] = Provider.allCases.filter { $0 != .bedrock },
        lookup: (Provider) -> APIKeys.Source = { APIKeys.source($0) }
    )
        -> (sources: [Provider: APIKeys.Source], endings: [Provider: String], hosts: [Provider: String])
    {
        let sources = Dictionary(uniqueKeysWithValues: providers.map { ($0, lookup($0)) })
        let endings = Dictionary(
            uniqueKeysWithValues: providers.compactMap { provider in
                APIKeys.keyEnding(account: provider.rawValue).map { (provider, $0) }
            })
        let hosts = Dictionary(
            uniqueKeysWithValues: providers.compactMap { provider in
                APIKeys.savedHost(provider).map { (provider, $0) }
            })
        return (sources, endings, hosts)
    }
}
