import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, MemorySecrets())
struct SettingsServiceTests {
    func service(_ text: String = "{}", platform: SettingsPlatform = .windows) throws -> (SettingsService, URL) {
        let folder = TestScratch.temporary("settings-service-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: SettingsStore(configURL: url), platform: platform, library: library), url)
    }

    func writeElsewhere(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
    }

    func ids(_ document: SettingsDocument) -> Set<String> { Set(document.sections.flatMap { $0.fields.map(\.id) }) }

    @Test func macOnlyFieldsStayOnTheMac() throws {
        let engine = try service(#"{"provider": "anthropic"}"#).0
        let windows = engine.document()
        let mac = try service(#"{"provider": "anthropic"}"#, platform: .mac).0.document()
        let macOnly: Set = ["iCloudSync", "menuBarIcon", "notifiesUpdates"], updates: Set = ["checkForUpdates", "installsUpdates"]
        #expect(ids(windows).isDisjoint(with: macOnly.union(updates)))
        #expect(macOnly.union(updates).isSubset(of: ids(mac)))
        #expect(ids(windows).contains("agentPageContext") && ids(mac).contains("agentPageContext"))
        engine.updates = UpdateSettings(version: "0.7.9", state: { .unknown }, perform: { _ in nil })
        #expect(updates.isSubset(of: ids(engine.document())) && ids(engine.document()).isDisjoint(with: macOnly))
        try Features.$voiceInputInTests.withValue(true) {
            let windows = try service(#"{"provider": "anthropic"}"#).0.document()
            let mac = try service(#"{"provider": "anthropic"}"#, platform: .mac).0.document()
            #expect(!ids(windows).contains("voiceInput") && ids(mac).contains("voiceInput"))
        }
        #expect(windows.platform == .windows && mac.platform == .mac)
        let destination = try #require(windows.field("notes.destination"))
        #expect(destination.choices?.first { $0.value == .string("notes") }?.disabled == true)
        #expect(mac.field("notes.destination")?.choices?.first { $0.value == .string("notes") }?.disabled == nil)
        #expect(windows.field("actionKey")?.choices?.map(\.value) == [.string("enter"), .string("space")])
        #expect(mac.field("actionKey")?.choices?.count == 4)
    }

    @Test func theUpdateNotificationSwitchFollowsChecking() throws {
        let (mac, url) = try service(#"{"provider": "anthropic"}"#, platform: .mac)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let general = try #require(mac.document().sections.first { $0.id == "general" }).fields.map(\.id)
        let checking = try #require(general.firstIndex(of: "checkForUpdates"))
        #expect(general.firstIndex(of: "notifiesUpdates") == checking + 2)
        #expect(mac.document().field("notifiesUpdates")?.value == .bool(true))
        #expect((try? mac.set("notifiesUpdates", to: .bool(false)).get()) != nil)
        #expect(try !Config.load(from: url).notifiesUpdates && mac.document().field("notifiesUpdates")?.value == .bool(false))
        #expect((try? mac.set("checkForUpdates", to: .bool(false)).get()) != nil)
        #expect(mac.document().field("notifiesUpdates") == nil)
        let (windows, folder) = try service(#"{"provider": "anthropic"}"#)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        #expect(!ids(windows.document()).contains("notifiesUpdates"))
    }

    @Test func theProviderInUse() async throws {
        do {
            let (service, _) = try service(#"{"provider": "openai", "openai": {"model": "deepseek-chat"}}"#)
            var document = service.document()
            #expect(document.field("openai.model")?.value == .string("deepseek-chat"))
            #expect(document.field("anthropic.model") == nil && document.field("bedrock.modelId") == nil)
            let key = try #require(document.field("openai.key"))
            #expect(key.kind == .secret && key.value == nil && key.isSet == false && key.actions == ["setKey"])
            let saved = await service.perform(SettingsAction(field: "openai.key", name: "setKey", key: "sk-test-wire-0123456789-a1b2"))
            #expect((try? saved.get()) != nil)
            document = service.document()
            let after = try #require(document.field("openai.key"))
            #expect(after.isSet == true && after.status?.contains("a1b2") == true && after.actions == ["setKey", "removeKey"])
            let text = String(decoding: try JSONEncoder().encode(document), as: UTF8.self)
            #expect(!text.contains("sk-test-wire"))
            let removed = await service.perform(SettingsAction(field: "openai.key", name: "removeKey"))
            #expect((try? removed.get()) != nil && !APIKeys.hasKeychainKey(account: "openai"))
            if case let .failure(problem) = await service.perform(SettingsAction(field: "openai.key", name: "setKey", key: "  ")) {
                #expect(problem.code == .badValue)
            } else {
                Issue.record("an empty key was taken")
            }
        }
    }

    @Test(MemorySecrets(environment: ["GEMINI_API_KEY": "gemini-env-key-0000-wxyz"]))
    func theEnginesConfiguration() async throws {
        let (service, _) = try service(#"{"provider": "gemini"}"#)
        var key = try #require(service.document().field("gemini.key"))
        #expect(key.isSet == true && key.status == inItsLanguage(service) { KeyState.shell("GEMINI_API_KEY").text(missing: "") }
                && key.actions == ["setKey"])
        let saved = await service.perform(SettingsAction(field: "gemini.key", name: "setKey", key: "gemini-saved-key-0000-a1b2"))
        #expect((try? saved.get()) != nil && APIKeys.keyEnding(account: "gemini") == "a1b2")
        key = try #require(service.document().field("gemini.key"))
        #expect(key.status?.hasSuffix("a1b2") == true && key.actions == ["setKey", "removeKey"])
        let text = String(decoding: try JSONEncoder().encode(service.document()), as: UTF8.self)
        #expect(!text.contains("gemini-env-key") && !text.contains("gemini-saved-key"))
    }

    @Test(MemorySecrets(environment: ["OPENAI_API_KEY": "sk-proj-shell-0000-a1b2"]))
    func aShellKeyShowsAsSetOnlyWhereItIsSent() throws {
        func key(_ openai: String) throws -> SettingsDocument.Field {
            try #require(try service(#"{"provider": "openai", "openai": \#(openai)}"#).0.document().field("openai.key"))
        }
        let said = try inItsLanguage(service().0) {
            (shell: KeyState.shell("OPENAI_API_KEY").text(missing: ""), missing: KeyState.missing.text(missing: tr("还没有 API key", "No API key yet")))
        }
        let shell = said.shell
        for sent in [#"{}"#, #"{"baseURL": "http://localhost:11434/v1", "model": "llama3"}"#] {
            let field = try key(sent)
            #expect(field.isSet == true && field.status == shell, "\(sent)")
        }
        let other = try key(#"{"baseURL": "https://api.deepseek.com/v1", "model": "deepseek-chat"}"#)
        #expect(other.isSet == false && other.status == said.missing)
        #expect(other.actions == ["setKey"])
    }

    @Test func noKeyInTheLogs() async throws {
        let heard = Locked<[String]>(initialState: [])
        let stop = CoreLog.listen { message in heard.withLock { $0.append(message) } }
        defer { stop() }
        let (service, _) = try service(#"{"provider": "openai", "notes": {"destination": "notion"}, "redaction": {"enabled": true}}"#)
        let sent = ["sk-test-log-openai-0000-q1w2", "ntn_test_log_token_0000_t5y6", "Log-Secret-Word", "Log secret prompt"]
        for (field, key) in [("openai.key", sent[0]), ("notes.notionToken", sent[1])] {
            #expect((try? await service.perform(SettingsAction(field: field, name: "setKey", key: key)).get()) != nil)
            #expect((try? await service.perform(SettingsAction(field: field, name: "removeKey")).get()) != nil)
        }
        #expect((try? service.set("redaction.customWords", to: .array([.string(sent[2])])).get()) != nil)
        let command: [String: AIConfig.JSONValue] = ["name": .string("secretive"), "type": .string("prompt"), "prompt": .string(sent[3])]
        #expect((try? await service.perform(SettingsAction(field: "commands.custom", name: "save", value: .object(command))).get()) != nil)
        let log = heard.withLock { $0 }
        #expect(log.contains { $0.contains("key saved: openai") })
        for text in sent { #expect(!log.contains { $0.contains(text) }, "\(text) logged") }
    }

    @Test func aChangeIsCheckedAndSaved() throws {
        let (service, url) = try service(#"{"maxTokens": 1000, "aLaterKey": 1}"#)
        let heard = Locked<[UInt64]>(initialState: [])
        service.changed = { revision in heard.withLock { $0.append(revision) } }
        let before = service.revision
        #expect((try? service.set("maxTokens", to: .number(1500)).get()) != nil)
        #expect(try Config.load(from: url).maxTokens == 1500)
        #expect(String(decoding: try Data(contentsOf: url), as: UTF8.self).contains("\"aLaterKey\": 1"))
        #expect(service.revision > before && heard.withLock { $0 } == [service.revision])
        func problem(_ id: String, _ value: AIConfig.JSONValue) -> SettingsProblem? {
            if case let .failure(problem) = service.set(id, to: value) { return problem }
            return nil
        }
        #expect(problem("maxTokens", .number(50))?.code == .badValue)
        #expect(problem("maxTokens", .number(1550))?.code == .badValue)
        #expect(problem("maxTokens", .string("2000"))?.code == .badValue)
        #expect(problem("typeOut", .number(1))?.code == .badValue)
        #expect(problem("noSuchSetting", .bool(true))?.code == .unknownField)
        #expect(problem("menuBarIcon", .bool(false))?.code == .unknownField)
        #expect(problem("configFile", .string("/tmp/x"))?.code == .notChangeable)
        #expect(problem("inputLanguages", .array([]))?.code == .badValue)
        #expect(problem("inputLanguages", .array([.string("klingon")]))?.code == .badValue)
        #expect(problem("inputLanguages", .array([.string("en"), .string("en")]))?.code == .badValue)
        #expect(try Config.load(from: url).maxTokens == 1500)
    }

    @Test func aSaveThatFails() throws {
        let (service, url) = try service(#"{"maxTokens": 1000}"#)
        let folder = url.deletingLastPathComponent()
        var result: Result<Void, SettingsProblem> = .success(())
        guard try whileReadOnly(folder, { result = service.set("maxTokens", to: .number(1500)) }) else { return }
        guard case let .failure(problem) = result else { Issue.record("a change not saved was taken"); return }
        var document = service.document()
        #expect(problem.code == .failed && problem.message == document.saveError)
        #expect(document.field("maxTokens")?.value == .number(2000))
        #expect((try? service.set("typeOut", to: .bool(true)).get()) != nil)
        let config = try Config.load(from: url)
        #expect(config.typeOut && config.maxTokens == 2000 && service.document().saveError == nil)
        _ = try whileReadOnly(folder) { _ = service.set("maxTokens", to: .number(3000)) }
        #expect(service.document().saveError != nil)
        #expect((try? service.set("maxTokens", to: .number(2000)).get()) != nil)
        #expect(service.document().saveError == nil)
        _ = try whileReadOnly(folder) { result = service.set("maxTokens", to: .number(3500)) }
        if case let .failure(problem) = result { #expect(problem.code == .failed) } else { Issue.record("a failed save was taken") }
        document = service.document()
        #expect(document.field("maxTokens")?.value == .number(2000) && document.saveError != nil)
    }

    @Test func theStoresRules() throws {
        let (service, url) = try service()
        #expect((try? service.set("inputLanguages", to: .array([.string("zh"), .string("en")])).get()) != nil)
        var config = try Config.load(from: url)
        #expect(config.inputLanguages == [.chinese, .english] && config.defaultInput == .chinese)
        #expect(service.document().field("fuzzyPinyin") != nil)
        #expect((try? service.set("fuzzyPinyin", to: .array([.string("z-zh")])).get()) != nil)
        #expect(try Config.load(from: url).fuzzyPinyin == ["z-zh"])
        #expect((try? service.set("provider", to: .string("bedrock")).get()) != nil)
        #expect(service.document().field("bedrock.modelId") != nil && service.document().field("temperature") != nil)
        #expect((try? service.set("temperature", to: .null).get()) != nil)
        config = try Config.load(from: url)
        #expect(config.provider == .bedrock && config.temperature == nil)
        #expect((try? service.set("bedrock.region", to: .string("  ")).get()) != nil)
        #expect(try Config.load(from: url).region == nil)
        #expect((try? service.set("bedrock.region", to: .string("us-west-2\n")).get()) != nil)
        #expect((try? service.set("bedrock.modelId", to: .string("us.anthropic.claude-haiku-4-5-20251001-v1:0\r\n")).get()) != nil)
        config = try Config.load(from: url)
        #expect(config.region == "us-west-2" && config.modelId == "us.anthropic.claude-haiku-4-5-20251001-v1:0")
        let providers = service.document().field("provider")?.choices?.compactMap(\.value.string) ?? []
        #expect(!providers.contains("apple") && !providers.contains("hosted") && providers.contains("anthropic"))
    }

    @Test func staleLists() throws {
        let (service, url) = try service(#"{"redaction": {"enabled": true, "customWords": ["Acme"]}, "outputLanguages": ["en", "zh"]}"#)
        func strings(_ values: String...) -> AIConfig.JSONValue { .array(values.map(AIConfig.JSONValue.string)) }
        func problem(_ id: String, _ value: AIConfig.JSONValue, revision: UInt64? = nil,
                     shown: AIConfig.JSONValue? = nil) -> SettingsProblem.Code? {
            if case let .failure(problem) = service.set(id, to: value, revision: revision, shown: shown) { return problem.code }
            return nil
        }
        func words() throws -> [String] { try Config.load(from: url).redaction.customWords }
        let revision = service.revision
        #expect(service.document().field("redaction.customWords")?.value == strings("Acme"))
        try writeElsewhere(#"{"redaction": {"enabled": true, "customWords": ["Acme", "AddedByCLI"]}, "outputLanguages": ["en", "zh", "fr"]}"#, to: url)
        #expect(problem("redaction.customWords", strings("Acme", "Mine"), revision: revision) == .stale)
        #expect(try words() == ["Acme", "AddedByCLI"] && service.revision > revision)
        #expect(problem("redaction.customWords", strings("Acme", "Mine"), shown: strings("Acme")) == nil)
        #expect(try words() == ["Acme", "AddedByCLI", "Mine"])
        #expect(problem("redaction.customWords", strings("Acme", "AddedByCLI", "Mine", "Zeta"), revision: service.revision) == nil)
        #expect(try words() == ["Acme", "AddedByCLI", "Mine", "Zeta"])
        try writeElsewhere(#"{"redaction": {"enabled": true, "customWords": ["Acme", "AddedByCLI", "Zeta"]}, "outputLanguages": ["en", "zh", "fr"]}"#, to: url)
        #expect(problem("redaction.customWords", strings("AddedByCLI", "Mine", "Zeta", "Omega"),
                        shown: strings("Acme", "AddedByCLI", "Mine", "Zeta")) == nil)
        #expect(try words() == ["AddedByCLI", "Zeta", "Omega"])
        #expect(problem("outputLanguages", strings("zh", "en"), shown: strings("en", "zh")) == nil)
        #expect(try Config.load(from: url).outputLanguages.map(\.code) == ["zh", "fr", "en"])
        #expect(problem("redaction.customWords", strings("Mine")) == nil)
        #expect(try words() == ["Mine"])
        #expect(problem("maxTokens", .number(1500), shown: strings("1000")) == .badValue)
    }

    @Test func theEnglishWords() throws {
        let (service, url) = try service(#"{"uiLanguage": "en", "inputLanguages": ["en"], "englishWords": ["frobnicate", "Bedrock"], "addedEnglishWords": ["Bedrock"]}"#)
        func strings(_ values: String...) -> AIConfig.JSONValue { .array(values.map(AIConfig.JSONValue.string)) }
        func problem(_ value: AIConfig.JSONValue, shown: AIConfig.JSONValue? = nil) -> SettingsProblem? {
            if case let .failure(problem) = service.set("englishWords", to: value, shown: shown) { return problem }
            return nil
        }
        #expect(service.document().field("englishWords") == nil && service.document().field("learnsEnglishWords") == nil)
        #expect((try? service.set("inputLanguages", to: strings("en", "zh")).get()) != nil)
        let words = try #require(service.document().field("englishWords"))
        #expect(words.kind == .words && words.value == strings("Bedrock", "frobnicate") && words.text == "Bedrock, frobnicate")
        #expect(words.help == "2, the newest first" && words.ordered == nil)
        #expect(service.document().field("learnsEnglishWords")?.value == .bool(true))
        #expect(problem(.string("Kubeflow, Bedrock"), shown: .string("Bedrock, frobnicate")) == nil)
        var config = try Config.load(from: url)
        #expect(config.englishWords == ["Bedrock", "Kubeflow"] && config.addedEnglishWords == ["Bedrock", "Kubeflow"])
        #expect(service.document().field("englishWords")?.text == "Kubeflow, Bedrock")
        #expect(try EnglishWords.learn("zorblax", at: url))
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
        #expect(problem(strings("Kubeflow"), shown: strings("Kubeflow", "Bedrock")) == nil)
        config = try Config.load(from: url)
        #expect(config.englishWords == ["Kubeflow", "zorblax"] && config.addedEnglishWords == ["Kubeflow"])
        let refused = try #require(problem(strings("zorblax", "Kubeflow", "sk-ant-api03-abcdefghijklmnopqrstuvwx", "Hugging Face")))
        #expect(refused.code == .badValue && refused.message.contains("looks like a key") && !refused.message.contains("iCloud"))
        #expect(problem(strings("zorblax", "Kubeflow", "北京", "Hugging Face"))?.code == .badValue)
        #expect(try Config.load(from: url) == config)
        #expect(problem(strings("ZORBLAX", "kubeflow")) == nil)
        #expect(try Config.load(from: url) == config)
        #expect((try? service.set("learnsEnglishWords", to: .bool(false)).get()) != nil)
        #expect(try !Config.load(from: url).learnsEnglishWords)
        let (mac, _) = try self.service(#"{"uiLanguage": "en", "inputLanguages": ["zh"]}"#, platform: .mac)
        if case let .failure(problem) = mac.set("englishWords", to: strings("sk-ant-api03-abcdefghijklmnopqrstuvwx")) {
            #expect(problem.message.contains("iCloud"))
        } else {
            Issue.record("a key added on the Mac")
        }
    }

    @Test func aCommandsArgumentsAreNotMerged() throws {
        let (service, url) = try service(#"{"agent": "custom", "agentCommand": ["muse", "--"]}"#)
        func strings(_ values: String...) -> AIConfig.JSONValue { .array(values.map(AIConfig.JSONValue.string)) }
        #expect(service.document().field("agentCommand")?.ordered == true)
        #expect((try? service.set("agentCommand", to: strings("muse", "-q", "--"), shown: strings("muse", "--")).get()) != nil)
        try writeElsewhere(#"{"agent": "custom", "agentCommand": ["muse", "--verbose", "--"]}"#, to: url)
        if case let .failure(problem) = service.set("agentCommand", to: strings("muse", "--"), shown: strings("muse", "-q", "--")) {
            #expect(problem.code == .stale)
        } else {
            Issue.record("a command changed elsewhere was merged")
        }
        #expect(try Config.load(from: url).agentCommand == ["muse", "--verbose", "--"])
    }

    @Test func windowsPathsInCommandLines() async throws {
        let (service, url) = try service(#"{"agent": "custom", "agentCommand": ["muse", "--"]}"#)
        let line = #"C:\Tools\agent.exe --log "C:\My Files\log.txt" --"#
        #expect((try? service.set("agentCommand", to: .string(line)).get()) != nil)
        let argv = [#"C:\Tools\agent.exe"#, "--log", #"C:\My Files\log.txt"#, "--"]
        #expect(try Config.load(from: url).agentCommand == argv)
        let field = try #require(service.document().field("agentCommand"))
        #expect(field.text == line)
        #expect(CustomCommand.arguments(fromCommandLine: field.text ?? "", rules: .windows) == argv)
        let edited = #"C:\Tools\agent.exe -q --"#
        #expect((try? service.set("agentCommand", to: .string(edited), shown: .string(line)).get()) != nil)
        #expect(try Config.load(from: url).agentCommand == [#"C:\Tools\agent.exe"#, "-q", "--"])
        let saved = await service.perform(SettingsAction(field: "commands.custom", name: "save", value: .object([
            "name": .string("up"), "type": .string("run"), "argv": .string(#"C:\Tools\run.exe {input} \\server\share"#)])))
        #expect((try? saved.get()) != nil)
        #expect(try Config.load(from: url).customCommands.first?.argv == [#"C:\Tools\run.exe"#, "{input}", #"\\server\share"#])
        let (mac, macURL) = try self.service(#"{"agent": "custom", "agentCommand": ["muse", "--"]}"#, platform: .mac)
        #expect((try? mac.set("agentCommand", to: .string(#"C:\Tools\agent.exe --"#)).get()) != nil)
        #expect(try Config.load(from: macURL).agentCommand == ["C:Toolsagent.exe", "--"])
    }

    @Test func valuesOutsideTheChoices() throws {
        let (service, url) = try service(#"""
            {"provider": "anthropic", "anthropic": {"effort": "max"},
             "outputLanguages": ["en", "nl", "zh"]}
            """#)
        func problem(_ id: String, _ value: AIConfig.JSONValue) -> SettingsProblem.Code? {
            if case let .failure(problem) = service.set(id, to: value) { return problem.code }
            return nil
        }
        func strings(_ values: String...) -> AIConfig.JSONValue { .array(values.map(AIConfig.JSONValue.string)) }
        let document = service.document()
        let nl = try #require(document.field("outputLanguages")?.choices?.first { $0.value == .string("nl") })
        #expect(nl.disabled == true && nl.label == inItsLanguage(service) { UIText.name(OutputLanguage("nl")) })
        #expect(problem("outputLanguages", strings("zh", "nl", "en")) == nil)
        #expect(try Config.load(from: url).outputLanguages.map(\.code) == ["zh", "nl", "en"])
        #expect(problem("outputLanguages", strings("en", "zh")) == nil)
        #expect(try Config.load(from: url).outputLanguages.map(\.code) == ["en", "nl", "zh"])
        #expect(problem("outputLanguages", strings("en", "nl", "zh", "xx")) == .badValue)
        #expect(document.field("rewriteStyles") == nil)
        let effort = try #require(document.field("anthropic.effort"))
        #expect(effort.value == .string("max") && effort.choices?.last == SettingsDocument.Choice(value: .string("max"), label: "max", disabled: true))
        #expect(problem("anthropic.effort", .string("max")) == nil)
        #expect(problem("anthropic.effort", .string("low")) == nil && problem("anthropic.effort", .string("max")) == .badValue)
        #expect(try Config.load(from: url).anthropic.effort == "low")
    }

    @Test func theInterfaceLanguageAtOnce() async throws {
        try await withInterfaceLanguage("en") { () throws in
            let (service, url) = try service(#"{"uiLanguage": "en"}"#)
            var document = service.document()
            #expect(document.language == "en" && document.sections.first?.title == "General")
            #expect((try? service.set("uiLanguage", to: .string("zh-Hans")).get()) != nil)
            document = service.document()
            #expect(document.language == "zh-Hans" && document.sections.first?.title == "通用")
            #expect(document.field("uiLanguage")?.value == .string("zh-Hans") && UIText.choice == "zh")
            #expect(try Config.load(from: url).uiLanguage == "zh")
            UIText.choice = "en"
            document = service.document()
            #expect(document.language == "zh-Hans" && document.field("typeOut")?.label == "逐字上屏" && UIText.language == "en")
            if case let .failure(problem) = service.set("maxTokens", to: .number(50)) {
                #expect(problem.message == "要在 200 到 4000 之间")
            } else {
                Issue.record("a value out of bounds was taken")
            }
        }
    }

    @Test func theTemperatureIsLeftOutForModelsThatRefuseIt() throws {
        let (english, _) = try service(#"{"provider": "bedrock", "uiLanguage": "en"}"#)
        #expect(english.document().field("temperature")?.label == "Send temperature (left out for models that refuse it)")
        let (chinese, _) = try service(#"{"provider": "bedrock", "uiLanguage": "zh"}"#)
        #expect(chinese.document().field("temperature")?.label == "发送 temperature（不接受的模型会自动不发）")
    }

    @Test func aBrokenFile() throws {
        let (service, url) = try service("{ nope")
        let before = service.revision
        let document = service.document()
        #expect(document.loadError != nil && document.field("typeOut")?.readOnly == true)
        if case let .failure(problem) = service.set("typeOut", to: .bool(true)) {
            #expect(problem.code == .configBroken)
        } else {
            Issue.record("a change was taken over a broken file")
        }
        #expect(String(decoding: try Data(contentsOf: url), as: UTF8.self) == "{ nope")
        try Data("{}".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
        service.checkForChanges()
        #expect(service.revision > before && service.document().loadError == nil)
    }

    @Test func changesMadeElsewhere() throws {
        let (service, url) = try service()
        let before = service.revision
        service.checkForChanges()
        #expect(service.revision == before)
        try Data(#"{"maxTokens": 3000}"#.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
        service.checkForChanges()
        #expect(service.revision > before && service.document().field("maxTokens")?.value == .number(3000))
    }

    @Test func customCommands() async throws {
        let (service, url) = try service()
        func save(_ definition: [String: AIConfig.JSONValue], as original: String? = nil) async -> SettingsProblem? {
            if case let .failure(problem) = await service.perform(SettingsAction(field: "commands.custom", name: "save", item: original,
                                                                                  value: .object(definition))) {
                return problem
            }
            return nil
        }
        let said = inItsLanguage(service) {
            (taken: UIText.describe(.nameTaken), empty: UIText.describe(.emptyPrompt), notLetters: UIText.describe(.nameNotLetters))
        }
        #expect(await save(["name": .string("polite"), "type": .string("prompt"), "prompt": .string("Make it polite")]) == nil)
        #expect(await save(["name": .string("improve"), "type": .string("prompt"), "prompt": .string("x")])?.message == said.taken)
        #expect(await save(["name": .string("terse"), "type": .string("prompt"), "prompt": .string(" ")])?.message == said.empty)
        #expect(await save(["name": .string("polite2"), "type": .string("prompt"), "prompt": .string("y")])?.message == said.notLetters)
        #expect(await save(["nonsense": .bool(true)])?.code == .badValue)
        #expect(await save(["name": .string("courteous"), "type": .string("prompt"), "prompt": .string("Make it polite")], as: "polite") == nil)
        #expect(service.document().field("commands.custom")?.items?.isEmpty == true)
        let item = try #require(service.document().field("ai.commands")?.items?.first { $0.id == "courteous" })
        #expect(item.actions == ["save", "delete"] && item.value != nil)
        let deleted = await service.perform(SettingsAction(field: "ai.commands", name: "delete", item: "courteous"))
        #expect((try? deleted.get()) != nil)
        #expect(try Config.load(from: url).customCommands.isEmpty)
        if case let .failure(problem) = await service.perform(SettingsAction(field: "maxTokens", name: "test")) {
            #expect(problem.code == .notChangeable)
        } else {
            Issue.record("an action the field doesn't have was run")
        }
    }

    @Test func whatAnEditorIsTold() async throws {
        let (service, url) = try service(#"{"notes": {"destination": "notion"}}"#)
        var document = service.document()
        let schema = try #require(document.field("commands.custom")?.schema)
        #expect(schema.map(\.id) == ["name", "type", "summary", "prompt", "text", "url", "prefix", "argv", "stdin", "timeoutSeconds",
                                     "ascii", "programs", "query", "queryMinChars", "refresh", "insert", "suggestionsProgram"])
        let byID = Dictionary(uniqueKeysWithValues: schema.map { ($0.id, $0) })
        #expect(byID["type"]?.choices?.map(\.value) == ["prompt", "run", "terminal", "link", "snippet", "suggestions"].map(AIConfig.JSONValue.string))
        #expect(byID["type"]?.value == .string("prompt") && byID["name"]?.when == nil)
        #expect(byID["argv"]?.kind == .words && byID["argv"]?.ordered == true
                && byID["argv"]?.when == ["type": [.string("run"), .string("terminal"), .string("suggestions")]])
        for id in ["prefix", "query", "queryMinChars", "refresh", "insert", "suggestionsProgram"] {
            #expect(byID[id]?.when == ["type": [.string("suggestions")]], "\(id)")
        }
        #expect(byID["insert"]?.choices?.map(\.value) == CustomCommand.InsertPreset.allCases.map { $0.insert ?? .object(["default": .string("{arg}")]) })
        #expect(byID["prompt"]?.multiline == true && byID["timeoutSeconds"]?.kind == .number && byID["timeoutSeconds"]?.max == 120)
        let definition: [String: AIConfig.JSONValue] = [
            "name": .string("shout"), "type": .string("run"), "summary": .string("Shout it"),
            "argv": .array([.string("tr"), .string("a-z"), .string("A-Z")]), "stdin": .string("{input}"),
            "timeoutSeconds": .number(5), "ascii": .bool(true),
        ]
        #expect(Set(definition.keys).isSubset(of: Set(schema.map(\.id))))
        let saved = await service.perform(SettingsAction(field: "commands.custom", name: "save", value: .object(definition)))
        #expect((try? saved.get()) != nil)
        #expect(try Config.load(from: url).customCommands == [CustomCommand(name: "shout", type: .run, summary: "Shout it",
                                                                            argv: ["tr", "a-z", "A-Z"], stdin: "{input}",
                                                                            ascii: true, timeoutSeconds: 5)])
        document = service.document()
        #expect(document.field("commands.custom")?.items?.first?.value == .object(definition))
        #expect(document.field("notes.folder")?.picker == .folder && document.field("jargonFile")?.picker == .file)
        let notion = try #require(document.field("notes.notion"))
        #expect(notion.textActions == ["test"] && notion.placeholder != nil)
    }

    @Test func theDocumentAsJSON() throws {
        let (service, _) = try service(#"{"typeOut": true}"#)
        let document = service.document()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(document)
        #expect(try JSONDecoder().decode(SettingsDocument.self, from: data) == document)
        let rate = try #require(document.field("typeOutRate"))
        #expect(rate.kind == .number && rate.status != nil && rate.min == TypeOut.slowestRate)
        let text = String(decoding: try encoder.encode(document.field("typeOut")), as: UTF8.self)
        #expect(text.hasPrefix(#"{"help":"#) && text.contains(#""id":"typeOut","kind":"toggle","#) && !text.contains("null"))
    }
}

struct MemorySecrets: SuiteTrait, TestTrait, TestScoping {
    var environment: [String: String] = [:]

    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> MemorySecrets? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        var platform = Platform.current
        platform.secrets = .inMemory()
        platform.processes = LoginEnvironment(variables: environment)
        try await Platform.$override.withValue(platform) { try await function() }
    }
}

struct LoginEnvironment: ProcessLauncher {
    var variables: [String: String]
    var canLaunch: Bool { true }
    var environment: [String: String] { variables }
    var loginEnvironment: [String: String] { variables }
    func isRunnable(_ program: URL) -> Bool { FoundationProcessLauncher().isRunnable(program) }
    func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess { try FoundationProcessLauncher().launch(spec) }
}

func inItsLanguage<T>(_ service: SettingsService, _ text: () throws -> T) rethrows -> T {
    try UIText.$scopedLanguage.withValue(service.document().language, operation: text)
}
