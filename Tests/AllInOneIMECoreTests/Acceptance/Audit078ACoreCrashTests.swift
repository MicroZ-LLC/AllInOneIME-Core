import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct Audit078ACoreCrashTests {

    @Test(arguments: zip(["한국", "crème brûlée"], ["한국어", "crème brûlée!"]))
    func aDecomposedSelectionLongerThanTheComposedResultIsReplaced(_ selection: String, _ result: String) async throws {
        let (nfd, nfc) = (selection.decomposedStringWithCanonicalMapping, result.precomposedStringWithCanonicalMapping)
        try #require(nfc.hasPrefix(nfd) && nfd.utf16.count > nfc.utf16.count)
        await #expect(processExitsWith: .success, "inserting \(result) (NFC) after the selection \(selection) (NFD)") {
            [selection, result] in
            let selected = selection.decomposedStringWithCanonicalMapping
            let answer = result.precomposedStringWithCanonicalMapping
            let length = selected.utf16.count
            let rest = SessionText.afterSelection(answer, Composer.Selection(text: selected, range: 10..<10 + length))
            exit(rest == nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func aSelectionInAnotherNormalizationFormIsReplacedNotCut() {
        let (cafeNFC, cafeNFD) = ("caf\u{E9}", "cafe\u{301}")
        #expect(SessionText.afterSelection(cafeNFD + " au lait", Composer.Selection(text: cafeNFC, range: 3..<7)) == nil,
                "NFC selection, NFD result")
        #expect(SessionText.afterSelection(cafeNFC + " au lait", Composer.Selection(text: cafeNFD, range: 3..<8)) == nil,
                "NFD selection, NFC result")
        let hangul = "한국어".decomposedStringWithCanonicalMapping
        #expect(SessionText.afterSelection(hangul, Composer.Selection(text: "한국", range: 0..<2)) == nil,
                "NFC Hangul selection, NFD result")
    }

    @Test func theSameCodeUnitsStillGoInAfterTheSelection() {
        let cafeNFD = "cafe\u{301}"
        #expect(SessionText.afterSelection(cafeNFD + " au lait", Composer.Selection(text: cafeNFD, range: 3..<8))
            .map { [$0.text, String($0.at)] } == [" au lait", "8"])
        let hangul = "한국".decomposedStringWithCanonicalMapping
        #expect(SessionText.afterSelection(hangul + " 사람", Composer.Selection(text: hangul, range: 0..<6))
            .map { [$0.text, String($0.at)] } == [" 사람", "6"])
        #expect(SessionText.afterSelection("你好👋 再见", Composer.Selection(text: "你好👋", range: 0..<4))
            .map { [$0.text, String($0.at)] } == [" 再见", "4"])
        #expect(SessionText.afterSelection("e\u{301}tude", Composer.Selection(text: "e", range: 0..<1)) == nil)
        #expect(SessionText.afterSelection("👍🏽 ok", Composer.Selection(text: "👍", range: 0..<2)) == nil)
    }

    static func listHost(_ folder: ScriptFolder) -> FakeHost {
        var services = SessionServices(loadSettings: { .default })
        services.levelOne = { .engine(FakeEngine()) }
        let index = folder.load()
        services.loadExtensions = { _, _ in index }
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    @Test(arguments: ["1e300", "1e20"])
    func aListsRerunNoUInt64HoldsShowsItsRows(_ rerun: String) async {
        await #expect(processExitsWith: .success, "a list that says \"rerun\": \(rerun)") { [rerun] in
            let folder = ScriptFolder()
            folder.add("farlist.sh", script(["output list", "input optional"],
                                            #"echo '{"items": [{"title": "Row one"}, {"title": "Row two"}], "rerun": \#(rerun)}'"#))
            let host = Self.listHost(folder)
            host.type("@farlist")
            host.press(FakeHost.tab)
            guard host.settle(timeout: 15, until: { host.composer.currentList?.items.map(\.title) == ["Row one", "Row two"] }) else {
                exit(EXIT_FAILURE)
            }
            host.settle(timeout: 0.5) { false }
            exit(host.panel?.rows.isEmpty == false ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    static let slowList = script(["output list", "input optional", "queryDelay 1e30"],
                                 #"echo '{"items": [{"title": "Row one"}, {"title": "Row two"}]}'"#)

    @Test func aHugeQueryDelayDoesNotCrashOnTheNextKey() async {
        await #expect(processExitsWith: .success, "typing into a list whose queryDelay is 1e30 ms") {
            let folder = ScriptFolder()
            folder.add("slowlist.sh", Self.slowList)
            let host = Self.listHost(folder)
            host.type("@slowlist")
            host.press(FakeHost.tab)
            guard host.settle(timeout: 15, until: { host.composer.currentList?.items.isEmpty == false }) else { exit(EXIT_FAILURE) }
            host.type("x")
            host.settle(timeout: 0.5) { false }
            exit(host.panel?.rows.isEmpty == false ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func aHugeQueryDelayStillLoads() {
        let folder = ScriptFolder()
        folder.add("slowlist.sh", Self.slowList)
        let index = folder.load()
        #expect(index.commands.map(\.name) == ["slowlist"], "skipped: \(index.skipped)")
    }

    static func drainUntilTheStubAnswersNothing<Stream: AsyncSequence>(_ stream: Stream) async {
        do {
            for try await _ in stream {}
        } catch {
            return
        }
    }

    static func configFile(_ json: String) throws -> URL {
        let folder = TestScratch.temporary("audit078a-config-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(json.utf8).write(to: url)
        return url
    }

    static func settings(_ url: URL) -> SettingsService {
        SettingsService(store: SettingsStore(configURL: url), platform: .mac,
                        library: PluginLibrary(directory: url.deletingLastPathComponent().appendingPathComponent("plugins", isDirectory: true)))
    }

    @Test(arguments: ["1e300", "-1e300"])
    func settingsShowATimeoutNoIntHolds(_ timeout: String) async {
        await #expect(processExitsWith: .success, "Settings with \"timeoutSeconds\": \(timeout)") { [timeout] in
            let url = try Self.configFile(#"{"uiLanguage": "en", "timeoutSeconds": \#(timeout)}"#)
            let request = Self.settings(url).document().sections.first { $0.id == "request" }
            exit(request?.fields.contains { $0.id == "timeoutSeconds" } == true ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test(arguments: ["1e300", "-1e300"])
    func theOnDeviceModelTakesATimeoutNoDurationHolds(_ timeout: String) async {
        await #expect(processExitsWith: .success, "the on-device model with \"timeoutSeconds\": \(timeout)") { [timeout] in
            var config = try Config.load(from: Self.configFile(#"{"provider": "apple", "timeoutSeconds": \#(timeout)}"#))
            config.setOrder([OutputLanguage.english])
            let fixed = config
            let model = StubAppleModel(answer: ["EN: Hi."], hangs: true)
            let converter = Converter(loadConfig: { fixed }, loadCredentials: { _ in throw AWSConfigError.profileNotFound("none") },
                                      loadKey: { _, _ in nil }, loadJargon: { _ in [] }, appleModel: model, hasAWSProfile: { _ in false })
            let reading = Task { for try await _ in converter.convert("你好") {} }
            let deadline = Date().addingTimeInterval(10)
            while model.requests.isEmpty, Date() < deadline { try await Task.sleep(nanoseconds: 10_000_000) }
            try await Task.sleep(nanoseconds: 300_000_000)
            reading.cancel()
            exit(model.requests.isEmpty ? EXIT_FAILURE : EXIT_SUCCESS)
        }
    }

    @Test(arguments: ["anthropic", "gemini"], ["9223372036854775807", "9223372036854775000"])
    func aMaxTokensNearIntMaxStillBuildsTheRequest(_ provider: String, _ maxTokens: String) async {
        await #expect(processExitsWith: .success, "a \(provider) request with \"maxTokens\": \(maxTokens)") { [provider, maxTokens] in
            let host = "\(provider).audit078a.test"
            let config = try Config.load(from: Self.configFile(
                #"{"provider": "\#(provider)", "\#(provider)": {"baseURL": "https://\#(host)"}, "maxTokens": \#(maxTokens)}"#))
            let converter = Converter(client: BedrockClient(session: StubURLProtocol.session()), loadConfig: { config },
                                      loadCredentials: { _ in throw AWSConfigError.profileNotFound("none") },
                                      loadKey: { _, _ in "sk-test-EXAMPLE" }, loadJargon: { _ in [] }, hasAWSProfile: { _ in false })
            await Self.drainUntilTheStubAnswersNothing(converter.convert("你好"))
            guard let body = StubURLProtocol.lastRequest(host: host)?.httpBody,
                  let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { exit(EXIT_FAILURE) }
            let limit = provider == "anthropic" ? json["max_tokens"] : (json["generationConfig"] as? [String: Any])?["maxOutputTokens"]
            exit(((limit as? NSNumber)?.doubleValue ?? 0) > 0 ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func ordinaryNumbersInTheFileComeThroughUnchanged() throws {
        let url = try Self.configFile(#"{"uiLanguage": "en", "provider": "anthropic", "timeoutSeconds": 30, "maxTokens": 4000}"#)
        let config = try Config.load(from: url)
        #expect(config.timeoutSeconds == 30 && config.maxTokens == 4000)
        let request = try #require(Self.settings(url).document().sections.first { $0.id == "request" })
        #expect(request.fields.first { $0.id == "timeoutSeconds" }?.value == .number(30))
        #expect(request.fields.first { $0.id == "maxTokens" }?.value == .number(4000))
        let body = ConverseRequest(system: [.init("You are the writing assistant.")], messages: [.init(role: "user", text: "你好")],
                                   inferenceConfig: .init(maxTokens: nil, temperature: nil))
        let http = try HTTPProviders.makeRequest(body, provider: .anthropic, settings: config.settings(for: .anthropic), key: "sk-test-EXAMPLE",
                                                 maxTokens: body.inferenceConfig.maxTokens ?? config.maxTokens, timeout: config.timeoutSeconds)
        let httpBody = try #require(http.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: httpBody) as? [String: Any])
        #expect(json["max_tokens"] as? Int == 4000 + HTTPProviders.thinkingHeadroom)
    }
}

extension Audit078ACoreCrashTests {
    @Suite(.serialized, SuggestionsOneAtATime())
    struct SuggestionsListAge {
        static let allRows = ["#7001", "#7002", "#7090", "#7100", "#789"]

        @Test func aListMadeAbsurdlyLongAgoShowsItsRows() async {
            await #expect(processExitsWith: .success, "a list whose fetchedAt is -1e30") {
                let world = SuggestionsWorld()
                try world.github(fetchedAt: Date(timeIntervalSince1970: -1e30))
                let field = world.field()
                field.type("#7")
                exit(field.waitForIssues(Self.allRows) ? EXIT_SUCCESS : EXIT_FAILURE)
            }
        }

        @Test func aCachedListMadeAbsurdlyLongAgoShowsItsRows() async {
            await #expect(processExitsWith: .success, "a cached list whose fetchedAt is -1e30") {
                let world = SuggestionsWorld()
                let cache = world.folder.appendingPathComponent("cache", isDirectory: true)
                world.cacheFolder = cache
                try world.github()
                world.runtime.holdLoads = true
                let cached = SuggestionsStore.CachedList(items: SuggestionsItems.issues, fetchedAt: -1e30,
                                                         loadedAt: world.clock.now.timeIntervalSince1970 - 60, lastUsed: nil)
                try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
                let file = cache.appendingPathComponent(CompletionSourceKey(plugin: "github", source: "issues").fileName)
                try JSONEncoder().encode(cached).write(to: file)
                let field = world.field()
                field.type("#7")
                exit(field.waitForIssues(Self.allRows) ? EXIT_SUCCESS : EXIT_FAILURE)
            }
        }

        @Test func anOrdinaryAgeIsStillSaid() async throws {
            try await withInterfaceLanguage("en") {
                let world = SuggestionsWorld()
                try world.github(fetchedAt: world.clock.now.addingTimeInterval(-(12 * 60 + 5)))
                let field = world.field()
                field.type("#7")
                #expect(field.waitForIssues(Self.allRows), "\(field.issuesShown)")
                #expect(field.footer.contains("12 min ago"), "\(field.footer)")
            }
        }
    }
}
