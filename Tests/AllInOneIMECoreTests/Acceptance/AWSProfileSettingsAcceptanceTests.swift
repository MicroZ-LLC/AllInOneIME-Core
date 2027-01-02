import AllInOneIMETestSupport
import CryptoKit
import Foundation
import Testing
@testable import AllInOneIMECore

struct AWSProfileSettingsAcceptanceTests {
    private static let config = """
        [default]
        region = us-east-1

        [profile asks]
        credential_process = /usr/bin/true

        [profile demo]
        role_arn = arn:aws:iam::123456789012:role/demo
        source_profile = keys

        [profile work]
        sso_session = my-sso
        sso_account_id = 111122223333
        sso_role_name = ReadOnly
        region = us-west-2

        [sso-session my-sso]
        sso_start_url = https://my-sso-portal.awsapps.com/start
        sso_region = us-east-1

        """

    private static func field(
        chosen: String, signedInFor seconds: TimeInterval? = nil, language: String = "en", platform: SettingsPlatform = .windows
    ) throws -> SettingsDocument.Field {
        let home = try AWSAccHome(config: config, credentials: AWSAcc.keys("keys", AWSAccKeys.credentials("1", token: false)))
        defer { try? FileManager.default.removeItem(at: home.root) }
        setenv("HOME", home.path, 1)
        setenv("AWS_CONFIG_FILE", home.root.appendingPathComponent(".aws/config").path, 1)
        setenv("AWS_SHARED_CREDENTIALS_FILE", home.root.appendingPathComponent(".aws/credentials").path, 1)
        if let seconds {
            let name = Insecure.SHA1.hash(data: Data("my-sso".utf8)).map { String(format: "%02x", $0) }.joined()
            let token: [String: String] = [
                "startUrl": "https://my-sso-portal.awsapps.com/start", "region": "us-east-1", "accessToken": AWSAccKeys.ssoToken,
                "expiresAt": AWSAcc.iso(Date().addingTimeInterval(seconds)),
            ]
            try JSONEncoder().encode(token).write(to: home.root.appendingPathComponent(".aws/sso/cache/\(name).json"))
        }
        let url = home.root.appendingPathComponent("config.json")
        let settings = ["uiLanguage": language, "provider": "bedrock", "awsProfile": chosen]
        try JSONEncoder().encode(settings).write(to: url)
        let library = PluginLibrary(directory: home.root.appendingPathComponent("plugins", isDirectory: true))
        let service = SettingsService(
            store: SettingsStore(configURL: url), platform: platform, library: library, secrets: APIKeys.Keychain.inMemory())
        return try #require(service.document().field("bedrock.awsProfile"))
    }

    private static func commands(_ field: SettingsDocument.Field) -> Int {
        (field.status ?? "").components(separatedBy: "aws sso login --profile work").count - 1
    }

    @Test func eachProfileHasItsKindBesideIt() async {
        await #expect(processExitsWith: .success) {
            let choices = try #require(try Self.field(chosen: "keys").choices)
            let notes = Dictionary(uniqueKeysWithValues: choices.map { ($0.label, $0.note) })
            #expect(Set(notes.keys) == ["default", "asks", "demo", "work", "keys"])
            #expect(notes["keys"] == "Static keys" && notes["asks"] == "credential_process", "\(notes)")
            #expect(notes["demo"] == "Role via keys" && notes["work"] == "SSO" && notes["default"] == "No credentials", "\(notes)")
        }
    }

    @Test func anExpiredSignInIsToldWithTheCommandThatFixesIt() async {
        await #expect(processExitsWith: .success) {
            for seconds in [-60, nil] as [TimeInterval?] {
                let field = try Self.field(chosen: "work", signedInFor: seconds), status = field.status ?? ""
                #expect(status.hasPrefix("SSO: ") && Self.commands(field) >= 1, "\(status)")
                #expect(status.split(separator: "\n").last == "aws sso login --profile work", "on a line of its own: \(status)")
                #expect(AWSAccKeys.hidesSecrets(status))
            }
        }
    }

    @Test func aSignInThatHoldsNeedsNoCommand() async {
        await #expect(processExitsWith: .success) {
            let field = try Self.field(chosen: "work", signedInFor: 8 * 3600), status = field.status ?? ""
            #expect(status.contains("signed in until") && Self.commands(field) == 0, "\(status)")
        }
    }

    @Test func otherKindsSayTheirStateWithoutASignIn() async {
        await #expect(processExitsWith: .success) {
            for (profile, kind) in [("keys", "Static keys"), ("asks", "credential_process"), ("demo", "Role via keys")] {
                let status = try Self.field(chosen: profile).status ?? ""
                #expect(status.hasPrefix(kind + ": ") && !status.contains("aws sso login"), "\(profile): \(status)")
                #expect(AWSAccKeys.hidesSecrets(status))
            }
        }
    }

    @Test func aProfileThatIsNowhereIsStillTheChoiceAndSaysSo() async {
        await #expect(processExitsWith: .success) {
            let field = try Self.field(chosen: "gone")
            #expect(field.value == .string("gone") && field.choices?.contains { $0.label == "gone" } == true)
            #expect(field.status?.contains("'gone' not found") == true, "\(field.status ?? "-")")
        }
    }

    @Test func theStateIsInTheInterfacesLanguage() async {
        await #expect(processExitsWith: .success) {
            let field = try Self.field(chosen: "keys", language: "zh-Hans")
            #expect(field.status?.hasPrefix("静态密钥：") == true, "\(field.status ?? "-")")
            #expect(field.choices?.first { $0.label == "keys" }?.note == "静态密钥")
        }
    }
}
