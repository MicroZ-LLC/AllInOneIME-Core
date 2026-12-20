import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AWSSharedConfigTests {
    let credentials = """
        # comment
        [default]
        aws_access_key_id = AKIADEFAULT
        aws_secret_access_key = secretdefault

        [work]
        aws_access_key_id=AKIAWORK
        aws_secret_access_key=  secret/with+chars=
        aws_session_token = tok
        ; another comment
        """

    let config = """
        [default]
        region = us-east-1

        [profile work]
        region = us-west-2
        s3 =
          max_concurrent_requests = 10
        output = json

        [profile sso]
        sso_session = corp
        region = eu-west-1

        [profile role]
        role_arn = arn:aws:iam::123456789012:role/x
        source_profile = default

        [profile inline]
        aws_access_key_id = AKIAINLINE
        aws_secret_access_key = inline
        """

    @Test func resolvesNamedProfileWithRegionFromConfig() throws {
        let r = try AWSSharedConfig.resolve(profile: "work", credentialsFile: credentials, configFile: config)
        #expect(r.credentials == AWSCredentials(
            accessKeyId: "AKIAWORK", secretAccessKey: "secret/with+chars=", sessionToken: "tok"))
        #expect(r.region == "us-west-2")
    }

    @Test func resolvesDefaultProfile() throws {
        let r = try AWSSharedConfig.resolve(profile: "default", credentialsFile: credentials, configFile: config)
        #expect(r.credentials.accessKeyId == "AKIADEFAULT")
        #expect(r.credentials.sessionToken == nil)
        #expect(r.region == "us-east-1")
    }

    @Test func keysMayLiveInConfigFile() throws {
        let r = try AWSSharedConfig.resolve(profile: "inline", credentialsFile: nil, configFile: config)
        #expect(r.credentials.accessKeyId == "AKIAINLINE")
    }

    @Test func reportsMissingAndUnsupportedProfiles() {
        #expect(throws: AWSConfigError.profileNotFound("nope")) {
            try AWSSharedConfig.resolve(profile: "nope", credentialsFile: credentials, configFile: config)
        }
        #expect(throws: AWSConfigError.unsupportedProfile(profile: "sso", kind: "SSO")) {
            try AWSSharedConfig.resolve(profile: "sso", credentialsFile: credentials, configFile: config)
        }
        #expect(throws: AWSConfigError.unsupportedProfile(profile: "role", kind: "assume-role")) {
            try AWSSharedConfig.resolve(profile: "role", credentialsFile: credentials, configFile: config)
        }
        #expect(throws: AWSConfigError.missingKeys(profile: "x")) {
            try AWSSharedConfig.resolve(profile: "x", credentialsFile: "[x]\nregion = us-east-1", configFile: nil)
        }
    }

    @Test func ignoresNestedSettings() {
        let parsed = AWSSharedConfig.parseINI(config, isConfigFile: true)
        #expect(parsed["work"]?["max_concurrent_requests"] == nil)
        #expect(parsed["work"]?["output"] == "json")
    }
}

struct ConfigTests {
    func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    @Test func missingKeysUseDefaults() throws {
        let c = try decode(#"{"awsProfile": "work"}"#)
        #expect(c.awsProfile == "work")
        #expect(c.modelId == Config.default.modelId)
        #expect(c.temperature == 0.3)
        #expect(c.region == nil)
    }

    @Test func explicitNullTemperatureDisablesIt() throws {
        #expect(try decode(#"{"temperature": null}"#).temperature == nil)
    }

    @Test func maxTokens() throws {
        #expect(Config.default.maxTokens == 2000 && Config.fresh.maxTokens == 2000)
        #expect(try decode("{}").maxTokens == 2000)
        #expect(try decode(#"{"maxTokens": 1000}"#).maxTokens == 2000)
        #expect(try decode(#"{"maxTokens": 1500}"#).maxTokens == 1500)
        #expect(try decode(#"{"maxTokens": 4000}"#).maxTokens == 4000)
        let text = String(decoding: try JSONEncoder().encode(Config.default), as: UTF8.self)
        #expect(text.contains(#""maxTokens":2000"#))
        #expect(try decode(text).maxTokens == 2000)
    }

    @Test func knownLegacyStyleNamesResolveForMigration() {
        #expect(RewriteStyle.resolve(["委婉", "nope", "CONCISE", "简洁"]).map(\.name) == ["委婉", "简洁"])
    }

    @Test func inputOutputAndVoiceSettings() throws {
        let missing = try decode("{}")
        #expect(missing.outputLanguage == .english && missing.defaultInput == .chinese)
        #expect(!missing.voiceInput, "voice input is a trial, off until turned on")
        let set = try decode(#"{"outputLanguage": "zh", "defaultInput": "en", "voiceInputOn": true}"#)
        #expect(set.outputLanguage == .chinese && set.defaultInput == .english)
        #expect(set.voiceInput)
        let old = try decode(#"{"voiceInput": true}"#)
        #expect(!old.voiceInput)
        let written = String(decoding: try JSONEncoder().encode(set), as: UTF8.self)
        #expect(written.contains(#""voiceInputOn":true"#) && !written.contains(#""voiceInput":"#))
        #expect(Language.of("我check一下") == .chinese && Language.of("check it") == .english)
    }

    @Test func aNewUserTranslatesIntoTheirSystemsOtherLanguage() {
        #expect(OutputLanguage.preferred(from: ["en-US", "zh-Hans-CN"]) == .chinese)
        #expect(OutputLanguage.preferred(from: ["zh-Hant-TW", "en"])?.code == "zh-Hant")
        #expect(OutputLanguage.preferred(from: ["zh-HK"])?.code == "zh-Hant" && OutputLanguage.preferred(from: ["zh_CN"]) == .chinese)
        #expect(OutputLanguage.preferred(from: ["en-GB", "ja-JP", "fr-FR"])?.code == "ja")
        #expect(OutputLanguage.preferred(from: ["en-US", "en-GB"]) == nil && OutputLanguage.preferred(from: []) == nil)
        #expect(OutputLanguage.preferred(from: ["eo", "de-DE"])?.code == "de")
        let chinese = Config.fresh(preferring: ["en-US", "zh-Hans-CN"])
        #expect(chinese.inputLanguages == [.english] && chinese.outputLanguages == [.chinese] && chinese.outputLanguage == .chinese)
        let english = Config.fresh(preferring: ["en-US"])
        #expect(english.outputLanguages == [.english])
    }

    @Test func aNewUsersLanguagesComeFromThePlatform() {
        struct Fixed: UserLanguages { var preferred: [String] }
        Platform.$override.withValue(Platform(userLanguages: Fixed(preferred: ["ja-JP", "en-US"]))) {
            #expect(Config.fresh.outputLanguages.map(\.code) == ["ja"])
        }
        Platform.$override.withValue(Platform(userLanguages: Fixed(preferred: ["en-US"]))) {
            #expect(Config.fresh.outputLanguages == [.english])
        }
        #expect(!Platform.current.userLanguages.preferred.isEmpty)
    }

    @Test func addedLanguages() throws {
        #expect(Config.default.inputLanguages == [.english] && Config.default.defaultInput == .english && Config.default.outputLanguages == [.english])
        let old = try decode(#"{"outputLanguage": "zh"}"#)
        #expect(old.inputLanguages == [.chinese, .english] && old.outputLanguages == [.chinese, .english] && old.outputLanguage == .chinese)
        let englishFirst = try decode(#"{"defaultInput": "en"}"#)
        #expect(englishFirst.inputLanguages == [.english, .chinese] && englishFirst.defaultInput == .english)
        let japanese = try decode(#"{"outputLanguage": "ja", "outputLanguages": ["en"], "inputLanguages": ["en"], "defaultInput": "zh"}"#)
        #expect(japanese.outputLanguages == [OutputLanguage("ja"), .english] && japanese.outputLanguage.code == "ja")
        #expect(japanese.inputLanguages == [.english] && japanese.defaultInput == .english)
        let none = try decode(#"{"inputLanguages": [], "outputLanguages": ["fr", "fr", "en"]}"#)
        #expect(none.inputLanguages == [.english] && none.outputLanguages.map(\.code) == ["fr", "en"] && none.outputLanguage.code == "fr")
        var dragged = none
        dragged.setOrder([OutputLanguage.english, OutputLanguage("fr")])
        dragged.setOrder([Language.english, .chinese])
        #expect(dragged.outputLanguage == .english && dragged.outputLanguages.map(\.code) == ["en", "fr"])
        #expect(dragged.defaultInput == .english && dragged.inputLanguages == [.english, .chinese])
        dragged.defaultInput = .chinese
        dragged.outputLanguage = OutputLanguage("fr")
        dragged.normalizeLanguages()
        #expect(dragged.inputLanguages == [.chinese, .english] && dragged.outputLanguages.map(\.code) == ["fr", "en"])
        let text = String(decoding: try JSONEncoder().encode(japanese), as: UTF8.self)
        #expect(text.contains(#""outputLanguages":["ja","en"]"#) && text.contains(#""inputLanguages":["en"]"#))
        #expect(OutputLanguage("ja").name(chinese: true) == "日语" && OutputLanguage("ja").name(chinese: false) == "Japanese")
        #expect(OutputLanguage("zh-Hant").promptName == "Traditional Chinese" && OutputLanguage("zh-Hant").tag == "ZHHANT")
        #expect(Language.chinese.matches(.chinese) && !Language.chinese.matches(OutputLanguage("zh-Hant")))
    }

    @Test func actionKey() throws {
        #expect(try decode("{}").actionKey == .enter)
        #expect(try decode(#"{"translateKey": "optionTap"}"#).actionKey == .enter)
        #expect(try decode(#"{"actionKey": "optionSpace"}"#).actionKey == .optionSpace)
        #expect(try decode(#"{"actionKey": "space"}"#).actionKey == .space)
        #expect(try decode(#"{"actionKey": "fn"}"#).actionKey == .enter)
    }

    @Test func uiLanguage() throws {
        #expect(try decode("{}").uiLanguage == nil)
        #expect(try decode(#"{"uiLanguage": null}"#).uiLanguage == nil)
        #expect(try decode(#"{"uiLanguage": "zh"}"#).uiLanguage == "zh")
        #expect(try decode(#"{"uiLanguage": "en"}"#).uiLanguage == "en")
    }

    @Test func menuBarIcon() throws {
        #expect(Config.default.menuBarIcon && Config.fresh.menuBarIcon)
        #expect(try decode("{}").menuBarIcon)
        #expect(try !decode(#"{"menuBarIcon": false}"#).menuBarIcon)
        #expect(throws: DecodingError.self) { try decode(#"{"menuBarIcon": "yes"}"#) }
        #expect(try decode(#"{"floatingPanel": true}"#) == decode("{}"))
        var c = Config.default
        c.menuBarIcon = false
        let text = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
        #expect(text.contains(#""menuBarIcon":false"#) && !text.contains("floatingPanel"))
    }

    @Test func fileRoundTripAndMissingFile() throws {
        let dir = TestScratch.temporary("allinoneime-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("config.json")
        #expect(try Config.load(from: url) == .fresh)
        #expect(Config.fresh.provider == (HostedService.isConfigured ? .hosted : .bedrock))

        var c = Config.default
        c.awsProfile = "work"
        c.temperature = nil
        c.setOrder([OutputLanguage.chinese, .english, OutputLanguage("ja")])
        c.setOrder([Language.english, .chinese])
        c.voiceInput = false
        c.actionKey = .optionSpace
        c.uiLanguage = "zh"
        try c.write(to: url)
        #expect(try Config.load(from: url) == c)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("\"outputLanguage\" : \"zh\""))
        #expect(text.contains("\"actionKey\" : \"optionSpace\""))

        try Data("{not json".utf8).write(to: url)
        #expect(throws: ConfigError.self) { try Config.load(from: url) }
    }

    @Test func removedKeysInAnOldFileAreIgnored() throws {
        let dir = TestScratch.temporary("allinoneime-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("config.json")
        let removed = "english" + "AI"
        try Data(#"{"awsProfile": "work", "\#(removed)": false, "voiceInputOn": false, "actionKey": "space"}"#.utf8).write(to: url)
        var c = try Config.load(from: url)
        #expect(c.awsProfile == "work" && !c.voiceInput && c.actionKey == .space)
        c.outputLanguage = .chinese
        c.normalizeLanguages()
        try c.write(to: url)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.contains(removed) && text.contains("\"outputLanguage\" : \"zh\""))
        #expect(try Config.load(from: url) == c)
    }
}
