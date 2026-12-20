import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct PresetNamePluginTests {
    private static let renamed = ["translate": PresetOverride(name: "fix")]
    private static let fix = InstalledPlugin(manifest: PluginManifest(name: "fix", version: "1.0.0", type: .script, script: "main.js"),
                                             directory: URL(fileURLWithPath: "/nonexistent/fix"), isLocal: true)

    final class Settings: @unchecked Sendable {
        var config: Config = .default
    }

    private func host(_ presets: [String: PresetOverride], plugins: [InstalledPlugin], stub: StubAppleModel) -> FakeHost {
        let settings = Settings()
        settings.config.uiLanguage = "en"
        settings.config.provider = .apple
        settings.config.presetCommands = presets
        settings.config.outputLanguages = [.english, .chinese]
        let converter = Converter(loadConfig: { settings.config }, loadCredentials: { _ in throw AWSConfigError.profileNotFound("none") },
                                  loadKey: { _, _ in nil }, loadJargon: { _ in [] }, appleModel: stub)
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(FakeEngine()) }
        services.converter = converter
        services.plugins = { _ in plugins }
        let host = FakeHost(services: services, composer: Composer())
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    private func typeBoth(_ host: FakeHost) {
        host.press(FakeHost.at)
        host.type("improve")
        host.press(FakeHost.tab)
        host.type("@translate hello")
    }

    @Test func theListOffersTheRenamedPresetUnderItsDefaultName() {
        let commands = Command.catalog([], plugins: [Self.fix], presets: Self.renamed)
        #expect(Command.preset(.translate, in: commands)?.name == "translate")
        #expect(commands.contains { $0.name == "fix" && $0.plugin != nil })
    }

    @Test func theHintReadsTheOtherPresetByTheNameTheListGivesIt() async {
        await withInterfaceLanguage("en") {
            let plain = host([:], plugins: [], stub: StubAppleModel(answer: ["x"]))
            let clash = host(Self.renamed, plugins: [Self.fix], stub: StubAppleModel(answer: ["x"]))
            for host in [plain, clash] { typeBoth(host) }
            #expect(clash.composer.draft == plain.composer.draft, "\(clash.composer.draft)")
            let expected = SessionText.draftHint(plain.composer, config: plain.session.services.loadSettings(), language: "en")
            let hint = SessionText.draftHint(clash.composer, config: clash.session.services.loadSettings(), language: "en")
            #expect(!hint.isEmpty && hint == expected, "\(hint) vs \(expected)")
        }
    }

    @Test func theRequestReadsTheOtherPresetByTheNameTheListGivesIt() async throws {
        try await withInterfaceLanguage("en") {
            let plainModel = StubAppleModel(answer: ["x"]), clashModel = StubAppleModel(answer: ["x"])
            let plain = host([:], plugins: [], stub: plainModel)
            let clash = host(Self.renamed, plugins: [Self.fix], stub: clashModel)
            for host in [plain, clash] {
                typeBoth(host)
                host.press(FakeHost.enter)
                #expect(host.settle { host.composer.phase == .choosing }, "\(host.composer.phase)")
            }
            let sent = try #require(clashModel.requests.first), expected = try #require(plainModel.requests.first)
            #expect(!sent.prompt.contains("@translate"), "\(sent.prompt)")
            #expect(sent == expected)
            let title = clash.panel?.chat?.title ?? ""
            #expect(!title.isEmpty && title == plain.panel?.chat?.title, "\(title) vs \(plain.panel?.chat?.title ?? "")")
            for host in [plain, clash] {
                host.type("shorter")
                host.press(FakeHost.enter)
                #expect(host.settle { host.composer.chatRound == 2 && host.composer.phase == .choosing }, "\(host.composer.phase)")
            }
            #expect(clashModel.requests.count == 2 && clashModel.requests.last == plainModel.requests.last,
                    "\(clashModel.requests.last?.prompt ?? "") vs \(plainModel.requests.last?.prompt ?? "")")
        }
    }

    @Test func aRenamedPresetRunAloneIsAskedByTheNameTheListGivesIt() async throws {
        try await withInterfaceLanguage("en") {
            for preset in PresetCommand.allCases {
                let plainModel = StubAppleModel(answer: ["x"]), clashModel = StubAppleModel(answer: ["x"])
                let plain = host([:], plugins: [], stub: plainModel)
                let clash = host([preset.rawValue: PresetOverride(name: "fix")], plugins: [Self.fix], stub: clashModel)
                for host in [plain, clash] {
                    host.press(FakeHost.at)
                    host.type(preset.defaultName)
                    host.press(FakeHost.tab)
                    host.type("hello")
                    host.press(FakeHost.enter)
                    #expect(host.settle { host.composer.phase == .choosing }, "\(preset): \(host.composer.phase)")
                }
                let sent = try #require(clashModel.requests.first), expected = try #require(plainModel.requests.first)
                #expect(!sent.instructions.contains("@fix"), "\(preset): \(sent.instructions)")
                #expect(sent == expected, "\(preset)")
            }
        }
    }
}
