import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private final class CountingAppleModel: AppleGuidedBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var members: [String] = []
    var touched: [String] { lock.withLock { members } }

    private func touch(_ member: String) { lock.withLock { members.append(member) } }

    var availability: AppleModelAvailability {
        touch("availability")
        return .available
    }

    var contextSize: Int {
        touch("contextSize")
        return 4096
    }

    var supportedLanguages: Set<String> {
        touch("supportedLanguages")
        return StubAppleModel.languages
    }

    func prewarm() { touch("prewarm") }

    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
        touch("respond")
        return AsyncThrowingStream { $0.finish() }
    }

    func respond(to request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async throws -> String {
        touch("respondGuided")
        return "{}"
    }
}

@Suite("The on-device model is left alone when it isn't used")
struct OnDeviceModelUntouchedTests {
    static let choices: [AIChoice] = [.provider(.apple), .provider(.hosted), .provider(.bedrock), .cli(.claude)]

    private func config(_ ai: AIChoice, provider: Provider = .anthropic, autocomplete: Bool = false) -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.setOrder([OutputLanguage.english, .chinese])
        if case let .provider(chosen) = ai { config.provider = chosen } else { config.provider = provider }
        config.ai = ai
        if autocomplete { config.autocompleteOnHere() }
        return config
    }

    private func converter(_ config: Config, model: CountingAppleModel, key: String?, awsProfile: Bool) -> Converter {
        Converter(client: BedrockClient(session: StubHTTP().session()), loadConfig: { config }, loadKey: { _, _ in key },
                  appleModel: model, hasAWSProfile: { _ in awsProfile })
    }

    @Test(arguments: OnDeviceModelUntouchedTests.choices, [false, true])
    func anAppSetToNoAINeverTouchesTheOnDeviceModel(_ ai: AIChoice, autocomplete: Bool) async {
        await withInterfaceLanguage("en") {
            var settings = config(ai, autocomplete: autocomplete)
            settings.appProfiles["com.example.editor"] = AppProfile(noAI: true)
            let saved = settings
            let model = CountingAppleModel()
            var platform = Platform.current
            platform.onDeviceModel = model
            Platform.$override.withValue(platform) {
                var services = SessionServices(converter: converter(saved, model: model, key: nil, awsProfile: false),
                                               loadSettings: { saved })
                let engine = FakeEngine()
                services.levelOne = { .engine(engine) }
                services.warmsConnections = false
                services.autocomplete = AutocompleteStore()
                let host = FakeHost(services: services)
                host.focus()
                host.type("some plain words ")
                host.fireTimers()
                host.press(FakeHost.at)
                host.type("hello there")
                host.press(FakeHost.down)
                host.press(FakeHost.down)
                host.press(FakeHost.up)
                host.press(FakeHost.tab)
                host.type("more")
                host.press(FakeHost.escape)
                host.press(FakeHost.escape)
                host.press(FakeHost.at)
                host.type("i")
                host.press(FakeHost.tab)
                host.type("fix this")
                host.fireTimers()
                let deadline = Date().addingTimeInterval(0.2)
                host.settle(timeout: 0.2) { Date() >= deadline }
            }
            #expect(model.touched == [], "\(ai), autocomplete \(autocomplete)")
        }
    }

    @Test(arguments: [Provider.anthropic, .bedrock])
    func aReadyFasterProviderAnswersWithoutAskingTheOnDeviceModel(_ provider: Provider) {
        let cli = config(.cli(.claude), provider: provider)
        let model = CountingAppleModel()
        let fast = converter(cli, model: model, key: "sk-test-EXAMPLE", awsProfile: true).fastConfig(cli)
        #expect(fast?.provider == provider)
        #expect(model.touched == [])
    }

    @Test(arguments: [Provider.anthropic, .bedrock])
    func withNoFasterKeyReadyTheOnDeviceModelIsAskedAndAnswers(_ provider: Provider) {
        let cli = config(.cli(.claude), provider: provider)
        let model = CountingAppleModel()
        let fast = converter(cli, model: model, key: nil, awsProfile: false).fastConfig(cli)
        #expect(fast?.provider == .apple)
        #expect(model.touched.contains("availability"))
    }

    @Test func theProvidersOfferedAreListedWithoutTouchingTheOnDeviceModel() {
        let model = CountingAppleModel()
        var platform = Platform.current
        platform.onDeviceModel = model
        let offered = Platform.$override.withValue(platform) { Provider.offered }
        #expect(offered.contains(.apple))
        #expect(model.touched == [])
    }
}
