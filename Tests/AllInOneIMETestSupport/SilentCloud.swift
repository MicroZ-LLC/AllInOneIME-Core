import AllInOneIMECore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum TestMac {
    public static let id: String = {
        Platform.$override.withValue(nil) { Platform.current.machineID = "this-test-mac" }
        return "this-test-mac"
    }()
}

public enum SilentCloud {
    private final class Silence: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let url = request.url, url.host == HostedService.host,
                  let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])
            else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("data: {\"stop\":\"end_turn\"}\n\n".utf8))
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    public static func agreed(_ config: Config) -> Config {
        guard config.autocomplete else { return config }
        var config = config
        config.cloudAutocompleteMac = TestMac.id
        return config
    }

    public static func converter(_ config: @escaping @Sendable () -> Config) -> Converter {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Silence.self]
        return Converter(client: BedrockClient(session: URLSession(configuration: configuration)), loadConfig: config,
                         loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
                         loadKey: { provider, _ in provider == .hosted ? "test-session-not-a-real-one" : nil },
                         appleModel: HostScenarioSettings.SilentModel(), hasAWSProfile: { _ in false })
    }
}
